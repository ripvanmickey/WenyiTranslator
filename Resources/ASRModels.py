"""Manage pinned ASR weights and the optional Transcribe wheel profile."""
import argparse,hashlib,json,os,shutil,sys,time,ctypes,threading
from contextlib import redirect_stdout
import fcntl
import signal
from tempfile import TemporaryDirectory
from pathlib import Path
CATALOG=json.loads(Path(__file__).with_name('ASRModelCatalog.json').read_text())
PUBLIC=('nemotron','nemotronTranscribe','qwen06','multitalker')
TRANSCRIBE = 'nemotronTranscribe'
TRANSCRIBE_FILES = ('mlx/lib/mlx.metallib', 'mlx_audio/stt/__init__.py')
OUTPUT_LOCK=threading.Lock()
def emit(**x):
 with OUTPUT_LOCK:print(json.dumps(x,ensure_ascii=False),flush=True)
def folder(root,key):
 if key not in (*PUBLIC,'vad'):raise ValueError('未知模型')
 dest=root/'models'/key
 if not dest.resolve().is_relative_to(root.resolve()):raise ValueError('模型目录不能指向外部路径')
 return dest

def state(root,key):
 dest=folder(root,key);mark=dest/'ready.json'
 try:
  manifest=json.loads(mark.read_text())
  if manifest['revision']!=CATALOG[key]['revision'] or not manifest['files']:return None
  expected=CATALOG[key].get('artifacts')
  if expected and {entry['path']:entry['size'] for entry in manifest['files']}!={path:info['size'] for path,info in expected.items()}:return None
  for entry in manifest['files']:
   file=(dest/'files'/entry['path']).resolve()
   if not file.is_relative_to((dest/'files').resolve()) or not file.is_file() or file.stat().st_size!=entry['size']:return None
  return manifest
 except (OSError,ValueError,KeyError,TypeError):return None

def checksum(file):
 h=hashlib.sha256()
 with file.open('rb') as f:
  for block in iter(lambda:f.read(4*1024*1024),b''):h.update(block)
 return h.hexdigest()

class ArtifactIntegrityError(ValueError):
    def __init__(self, name):
        self.name = name
        super().__init__('模型文件校验失败：' + name)

def artifact_paths(model_files, artifacts):
    root = model_files.resolve()
    paths = {}
    for name, info in artifacts.items():
        file = model_files / name
        if not file.resolve().is_relative_to(root) or not file.is_file() or file.stat().st_size != info['size']:
            raise ArtifactIntegrityError(name)
        paths[name] = file
    return paths

def verify_artifacts(model_files, artifacts):
    paths = artifact_paths(model_files, artifacts)
    for name, file in paths.items():
        emit(type='progress', message='正在校验 ' + name, completed=0, total=0)
        info = artifacts[name]
        if 'sha256' in info:
            digest = checksum(file)
            expected = info['sha256']
        else:
            # Hugging Face publishes Git blob IDs for small files stored directly in Git.
            content = file.read_bytes()
            digest = hashlib.sha1(f'blob {len(content)}\0'.encode() + content, usedforsecurity=False).hexdigest()
            expected = info['gitBlob']
        if digest != expected:
            raise ArtifactIntegrityError(name)

def complete(root,key,origin):
 dest=folder(root,key);files=dest/'files';entries=[]
 artifacts=CATALOG[key].get('artifacts')
 if key=='multitalker':
  weight=files/CATALOG[key]['filename']
  if not weight.is_file() or checksum(weight)!=CATALOG[key]['sha256']:raise ValueError('多人模型校验失败')
 else:
  if not (files/'config.json').is_file():raise ValueError('模型缺少配置文件')
  if not any(files.rglob('*.safetensors')):raise ValueError('模型缺少权重文件')
 candidates=artifact_paths(files,artifacts).values() if artifacts else sorted(files.rglob('*'))
 for file in candidates:
  if not file.is_file() or '.cache' in file.relative_to(files).parts:continue
  if not file.resolve().is_relative_to(files.resolve()):raise ValueError('模型包含外部文件链接')
  entries.append({'path':str(file.relative_to(files)),'size':file.stat().st_size})
 result=dict(CATALOG[key],files=entries,bytes=sum(x['size'] for x in entries),origin=origin)
 temporary=dest/'ready.tmp';temporary.write_text(json.dumps(result));temporary.replace(dest/'ready.json')
 return result

def download(root,key):
 from huggingface_hub import HfApi,snapshot_download
 from tqdm.auto import tqdm
 class Progress(tqdm):
  def update(self,n=1):
   value=super().update(n)
   emit(type='progress',message='正在下载模型文件',completed=self.n,total=self.total or 0)
   return value
 spec=CATALOG[key];dest=folder(root,key);dest.mkdir(parents=True,exist_ok=True)
 emit(type='progress',message='正在连接下载服务',completed=0,total=0)
 if artifacts:=spec.get('artifacts'):
  files=Path(snapshot_download(spec['repo'],revision=spec['revision'],local_dir=str(dest/'files'),tqdm_class=Progress,max_workers=3,allow_patterns=list(artifacts)))
  try:
   verify_artifacts(files,artifacts)
  except ArtifactIntegrityError as failure:
   snapshot_download(spec['repo'],revision=spec['revision'],local_dir=str(files),tqdm_class=Progress,allow_patterns=[failure.name],force_download=True)
   verify_artifacts(files,artifacts)
  return complete(root,key,'download')
 metadata=HfApi().model_info(spec['repo'],revision=spec['revision'],files_metadata=True)
 files=Path(snapshot_download(spec['repo'],revision=spec['revision'],local_dir=str(dest/'files'),tqdm_class=Progress,max_workers=3,allow_patterns=[spec['filename'],'README.md','LICENSE*'] if 'filename' in spec else None))
 # Verify large-file checksums against metadata for the pinned revision, not a mutable latest tag.
 for entry in metadata.siblings or []:
  lfs=getattr(entry,'lfs',None);sha=getattr(lfs,'sha256',None) if lfs else None
  if not sha and isinstance(lfs,dict):sha=lfs.get('sha256')
  if sha:
   if 'filename' in spec and entry.rfilename!=spec['filename']:continue
   path=files/entry.rfilename
   if not path.resolve().is_relative_to(files.resolve()):raise ValueError('下载文件路径无效')
   emit(type='progress',message='正在校验 '+path.name,completed=0,total=0)
   h=hashlib.sha256()
   with path.open('rb') as f:
    for block in iter(lambda:f.read(4*1024*1024),b''):h.update(block)
   if h.hexdigest()!=sha:raise ValueError('模型校验失败，请重新下载')
 return complete(root,key,'download')

def copy_model_file(source,target):
 # APFS copy-on-write avoids duplicating gigabytes during migration; no shared mutable hard links.
 if target.exists():target.unlink()
 try:
  clone=ctypes.CDLL('/usr/lib/libSystem.B.dylib',use_errno=True).clonefile
  clone.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_int]
  if clone(os.fsencode(source),os.fsencode(target),0)==0:return
 except (AttributeError,OSError):pass
 shutil.copy2(source,target)

def import_old(root,key,old):
 spec=CATALOG[key]
 if artifacts:=spec.get('artifacts'):
  source=artifact_paths(old,artifacts)
  dest=folder(root,key)/'files';dest.mkdir(parents=True,exist_ok=True)
  for name,file in source.items():
   target=dest/name
   if file.resolve()==target.resolve():continue
   target.parent.mkdir(parents=True,exist_ok=True)
   emit(type='progress',message='正在导入 '+name,completed=0,total=0)
   copy_model_file(file,target)
  verify_artifacts(dest,artifacts)
  return complete(root,key,'import')
 from huggingface_hub import snapshot_download
 if key=='multitalker':
  source=old.parent/'MultitalkerTrial/.runtime/models'/spec['filename'];dest=folder(root,key)/'files';dest.mkdir(parents=True,exist_ok=True);copy_model_file(source,dest/spec['filename']);return complete(root,key,'import')
 source=Path(snapshot_download(spec['repo'],revision=spec['revision'],cache_dir=str(old/'.runtime/models/hub'),local_files_only=True))
 dest=folder(root,key)/'files';dest.mkdir(parents=True,exist_ok=True)
 for file in source.rglob('*'):
  if not file.is_file():continue
  target=dest/file.relative_to(source)
  target.parent.mkdir(parents=True,exist_ok=True)
  copy_model_file(file,target)
 return complete(root,key,'import')

def manage_transcribe_runtime(root, *, delete=False, wheelhouse=None):
    runtime = Path(__file__).with_name('ASRRuntime')
    lockfile = runtime / 'requirements-transcribe.txt'
    requirements = lockfile.read_bytes()
    profiles = root / 'runtime' / 'transcribe'
    if not profiles.resolve().is_relative_to(root.resolve()):
        raise ValueError('运行组件目录不能指向外部路径')
    profiles.mkdir(parents=True, exist_ok=True)
    target = profiles / hashlib.sha256(requirements).hexdigest()
    cache = profiles / 'wheel-cache'

    def ready(profile):
        try:
            return (not profile.is_symlink()
                    and (profile / '.requirements').read_bytes() == requirements
                    and all((profile / name).is_file() for name in TRANSCRIBE_FILES))
        except OSError:
            return False

    with (profiles / '.install.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if delete:
            if target.is_symlink():
                target.unlink()
            elif target.exists():
                shutil.rmtree(target)
            shutil.rmtree(cache, ignore_errors=True)
            return
        if ready(target) or ready(runtime / 'packages' / 'transcribe'):
            return

        emit(type='runtime', completed=0, total=0)
        from pip._internal.cli.main import main as pip_main
        with TemporaryDirectory(prefix='.install-', dir=profiles) as temporary:
            staging = Path(temporary) / 'profile'
            source = (['--no-index', '--find-links', str(wheelhouse)] if wheelhouse else
                      ['--index-url', 'https://pypi.org/simple', '--cert', str(runtime / 'cacert.pem')])
            with redirect_stdout(sys.stderr):
                result = pip_main([
                    '--isolated', '--disable-pip-version-check', '--no-input',
                    '--cache-dir', str(cache), 'install', *source, '--ignore-installed',
                    '--only-binary=:all:', '--require-hashes', '--no-compile',
                    '--progress-bar', 'off', '--target', str(staging),
                    '--requirement', str(lockfile),
                ])
            if result != 0:
                raise ValueError('无法安装 Nemotron Transcribe 运行组件，请检查网络和可用磁盘空间后重试。')
            (staging / '.requirements').write_bytes(requirements)
            if not ready(staging):
                raise ValueError('Nemotron Transcribe 运行组件不完整，请重试。')
            if target.is_symlink():
                target.unlink()
            elif target.exists():
                target.rename(Path(temporary) / 'previous')
            staging.rename(target)
        shutil.rmtree(cache, ignore_errors=True)

def main():
 p=argparse.ArgumentParser();p.add_argument('action',choices=['list','download','delete','import','runtime']);p.add_argument('--root',required=True);p.add_argument('--model',choices=PUBLIC);p.add_argument('--old');a=p.parse_args()
 root=Path(a.root).resolve();root.mkdir(parents=True,exist_ok=True)
 if a.action=='list':
  emit(type='inventory',models={key:state(root,key) for key in PUBLIC});return
 if not a.model:raise ValueError('请选择模型')
 if a.action=='runtime':
  if a.model!=TRANSCRIBE or not (state(root,TRANSCRIBE) and state(root,'vad')):
   raise ValueError('请先安装完整模型。')
  manage_transcribe_runtime(root)
 elif a.action=='delete':
  dest=folder(root,a.model)
  if dest.is_symlink():raise ValueError('模型目录无效')
  if dest.exists():shutil.rmtree(dest)
  if a.model==TRANSCRIBE:manage_transcribe_runtime(root,delete=True)
 else:
  if a.model==TRANSCRIBE:manage_transcribe_runtime(root)
  for key in ([a.model,'vad'] if a.model != 'multitalker' else [a.model]):
   if state(root,key):
    if a.action=='download' and (artifacts:=CATALOG[key].get('artifacts')):
     dest=folder(root,key)
     try:
      verify_artifacts(dest/'files',artifacts)
     except ArtifactIntegrityError:
      (dest/'ready.json').unlink(missing_ok=True)
      raise
    continue
   if a.action=='import':
    if not a.old:raise ValueError('未选择旧版模型目录')
    if a.model=='nemotronTranscribe' and key=='vad':download(root,key)
    else:import_old(root,key,Path(a.old))
   else:download(root,key)
 emit(type='done',model=a.model)

if __name__=='__main__':
 def terminate(_signal,_frame):
  raise SystemExit(143)
 signal.signal(signal.SIGTERM,terminate)
 try:main()
 except Exception as e:emit(type='error',message=str(e)[:600]);sys.exit(1)
