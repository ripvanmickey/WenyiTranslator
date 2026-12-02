# coding: utf-8
"""Wenyi PCM/JSON bridge. Imports the user's verified, separately installed livecaption."""
import argparse, base64, contextlib, hashlib, json, os, sys, time
from collections import deque
from pathlib import Path
from threading import Lock

OUTPUT=sys.stdout
OUTPUT_LOCK = Lock()

def emit(value):
    with OUTPUT_LOCK:
        OUTPUT.write(json.dumps(value,ensure_ascii=False)+'\n');OUTPUT.flush()

def transcribe_live(args, root):
    from ASRModels import state
    from NemotronFileBridge import recognize_transcribe
    from NemotronModelGuard import LocalModelCheckFailed, LocalModelConflict, error_reply, exclusive_30b

    if not state(root, 'nemotronTranscribe') or not state(root, 'vad'):
        raise RuntimeError('模型文件不完整，请在设置中检查与补齐。')
    os.environ['HF_HUB_OFFLINE'] = '1'
    os.environ['TRANSFORMERS_OFFLINE'] = '1'

    def stop_for_conflict(error):
        try:
            emit(error_reply(error))
        finally:
            os._exit(1)

    try:
        with exclusive_30b(root, stop_for_conflict) as check:
            with contextlib.redirect_stdout(sys.stderr):
                import numpy as np
                import mlx.core as mx
                from mlx_audio.stt import load as load_stt
                from mlx_audio.vad import load as load_vad
                vad = load_vad(str(root / 'models/vad/files'))
                model = load_stt(root / 'models/nemotronTranscribe/files', strict=True)
            language = args.language.replace('_', '-').split('-', 1)[0].lower()

            def recognize(samples):
                check()
                text, _ = recognize_transcribe(model, mx.array(samples), language, False)
                check()
                return text

            check()
            emit({'type': 'ready'})
            transcribe_live_audio(sys.stdin, recognize, vad, np,
                                  args.vad_threshold if args.vad_threshold is not None else 0.5,
                                  args.vad_pause_ms if args.vad_pause_ms is not None else 1200)
    except (LocalModelConflict, LocalModelCheckFailed) as error:
        emit(error_reply(error))
        sys.exit(1)

def transcribe_live_audio(packets, recognize, vad, np, threshold, pause_ms):
    sample_rate = 16000
    frame_size = 512
    preroll = deque(maxlen=8)
    silence_limit = (pause_ms * sample_rate + 1000 * frame_size - 1) // (1000 * frame_size)
    segment_limit = 12 * sample_rate // frame_size
    epoch = None
    utterance = 0
    audio = []
    remainder = np.empty(0, dtype=np.float32)
    silence_frames = 0
    compute_seconds = 0.0
    last_stats = time.monotonic()
    for line in packets:
        if len(line) > 262144:
            raise RuntimeError('Audio packet too large')
        packet = json.loads(line)
        if packet.get('type') != 'audio':
            raise RuntimeError('Invalid audio packet')
        if epoch != packet['epoch']:
            epoch = packet['epoch']
            vad_state = vad.initial_state(sample_rate=sample_rate)
            remainder = np.empty(0, dtype=np.float32)
            preroll.clear()
            audio.clear()
            silence_frames = 0
            utterance = 0
        raw = base64.b64decode(packet['pcm'], validate=True)
        if len(raw) % 2:
            raise RuntimeError('Invalid PCM alignment')
        samples = np.frombuffer(raw, dtype='<i2').astype(np.float32) / 32768.0
        buffer = np.concatenate([remainder, samples])
        frame_count = len(buffer) // frame_size
        remainder = buffer[frame_count * frame_size:]
        frame_start = packet['end_frame'] - len(buffer)
        started = time.perf_counter()
        with contextlib.redirect_stdout(sys.stderr):
            for index in range(frame_count):
                frame = buffer[index * frame_size:(index + 1) * frame_size]
                probability, vad_state = vad.feed(frame, vad_state, sample_rate=sample_rate)
                speech = float(probability.reshape(-1)[0]) >= threshold
                if not audio:
                    preroll.append(frame)
                    if speech:
                        audio = list(preroll)
                        preroll.clear()
                    continue
                audio.append(frame)
                silence_frames = 0 if speech else silence_frames + 1
                if silence_frames < silence_limit and len(audio) < segment_limit:
                    continue
                end = frame_start + (index + 1 - silence_frames) * frame_size
                start = frame_start + (index + 1 - len(audio)) * frame_size
                clean_audio = audio[:-silence_frames] if silence_frames else audio
                text = recognize(np.concatenate(clean_audio))
                if text:
                    emit({'type': 'text', 'epoch': epoch, 'utterance': utterance, 'revision': 1,
                          'final': True, 'text': text, 'start_frame': max(0, start), 'end_frame': end,
                          'end_uptime': packet['end_uptime'] - (packet['end_frame'] - end) / sample_rate})
                utterance += 1
                audio.clear()
                silence_frames = 0
        compute_seconds += time.perf_counter() - started
        if time.monotonic() - last_stats >= 2:
            emit({'type': 'stats', 'epoch': epoch, 'end_frame': packet['end_frame'],
                  'compute_seconds': compute_seconds})
            last_stats = time.monotonic()

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--runtime',required=True)
    parser.add_argument('--language', required=True)
    parser.add_argument('--engine', choices=('nemotron', 'nemotronTranscribe'), default='nemotron')
    parser.add_argument('--qwen-model', default='', choices=('', 'Qwen/Qwen3-ASR-0.6B'))
    parser.add_argument('--vad-threshold', type=float)
    parser.add_argument('--vad-pause-ms', type=int)
    args = parser.parse_args()
    if args.vad_threshold is not None and not 0.2 <= args.vad_threshold <= 0.8:
        parser.error('--vad-threshold must be between 0.2 and 0.8')
    if args.vad_pause_ms is not None and not 400 <= args.vad_pause_ms <= 1600:
        parser.error('--vad-pause-ms must be between 400 and 1600')
    root=Path(args.runtime);managed=os.environ.get('WENYI_MANAGED_ASR')=='1'
    if args.engine == 'nemotronTranscribe':
        transcribe_live(args, root)
        return
    project=Path(__file__).parent/'ASRProject' if managed else root/'.runtime/project'
    if not managed:
        manifest=json.loads((Path(__file__).with_name('NemotronSourceManifest.json')).read_text())
        for name,digest in manifest['files'].items():
            file=project/name
            if not file.is_file() or hashlib.sha256(file.read_bytes()).hexdigest()!=digest:
                raise RuntimeError('Nemotron运行环境源码与已验证版本不一致：'+name)
    sys.path.insert(0,str(project))
    if managed:
        from ASRModels import state
        key='qwen06' if args.qwen_model else 'nemotron'
        if not state(root,key) or not state(root,'vad'):raise RuntimeError('模型文件不完整，请在设置中检查与补齐。')
    # Never let upstream progress messages corrupt the JSON stdout protocol.
    with contextlib.redirect_stdout(sys.stderr):
        import numpy as np
        from livecaption import config
        if args.vad_threshold is not None:
            config.VAD_THRESHOLD = args.vad_threshold
        if args.vad_pause_ms is not None:
            config.RULE2_MIN_TRAILING_SILENCE = args.vad_pause_ms / 1000
            config.RULE2_PUNCT_SILENCE = args.vad_pause_ms / 2000
        if managed:
            config.VAD_MODEL=str(root/'models/vad/files')
        if args.qwen_model:
            config.QWEN_CHUNK_SIZE_SEC=1.0
            config.QWEN_MAX_CONTEXT_SEC=12.0
            config.QWEN_FINALIZATION_MODE='latency'
            config.QWEN_TWO_PASS=False
            config.RULE3_MIN_UTTERANCE_LENGTH=12.0
            from livecaption.asr_qwen import QwenRecognizer
            rec=QwenRecognizer(str(root/'models/qwen06/files') if managed else args.qwen_model,args.language,diarize=False,word_diarize=False,log=lambda _:None)
        else:
            from livecaption.asr import Recognizer
            rec=Recognizer(str(root/'models/nemotron/files') if managed else 'mlx-community/nemotron-3.5-asr-streaming-0.6b',args.language,diarize=False,log=lambda _:None)
        stream=rec.create_stream()
    emit({'type':'ready'})
    epoch=None;utterance=0;revision=0;start=None;last_text='';last_stats=time.monotonic()
    processed=0;compute=0.0
    for line in sys.stdin:
        if len(line)>262144:raise RuntimeError('Audio packet too large')
        packet=json.loads(line)
        if packet.get('type')!='audio':raise RuntimeError('Invalid audio packet')
        if packet['epoch']!=epoch:
            with contextlib.redirect_stdout(sys.stderr):stream=rec.create_stream()
            epoch=packet['epoch'];utterance=0;revision=0;start=None;last_text=''
        raw=base64.b64decode(packet['pcm'],validate=True)
        if len(raw)%2:raise RuntimeError('Invalid PCM alignment')
        samples=np.frombuffer(raw,dtype='<i2').astype(np.float32)/32768.0
        before=time.perf_counter()
        with contextlib.redirect_stdout(sys.stderr):events=stream.accept_waveform(samples)
        compute+=time.perf_counter()-before;processed+=len(samples)
        for event in events:
            final=event[0]=='final'
            if final:
                text=' '.join(seg[1] for seg in event[1]).strip();span=event[2] if len(event)>2 else len(samples)
            else:
                text=event[1].strip();span=event[3] if len(event)>3 else len(samples)
            if start is None:start=max(0,packet['end_frame']-max(1,int(span)))
            if text and (text!=last_text or final):
                revision+=1
                emit({'type':'text','epoch':epoch,'utterance':utterance,'revision':revision,'final':final,'text':text,
                      'start_frame':start,'end_frame':packet['end_frame'],'end_uptime':packet['end_uptime']})
                last_text=text
            if final:utterance+=1;revision=0;start=None;last_text=''
        if time.monotonic()-last_stats>=2:
            emit({'type':'stats','epoch':epoch,'processed_frames':processed,'end_frame':packet['end_frame'],'compute_seconds':compute})
            last_stats=time.monotonic()
    # Stop/pause is controlled by the app. Do not emit stale final results on shutdown.

if __name__=='__main__':
    try:main()
    except BrokenPipeError:pass
    except Exception as error:
        emit({'type':'error','message':str(error)[:600]});sys.exit(1)
