"""Install pinned Tencent Hy-MT3-7B data and the llama.cpp arm64 runtime on demand."""

import argparse
import fcntl
import json
import os
import shutil
import sys
import tarfile
import tempfile
import urllib.request
from pathlib import Path

from ASRModels import checksum, emit

REPO = "tencent/Hy-MT3-7B-GGUF"
REVISION = "4447cb3fa166b0a9b7219fe942a7fa979ac46423"
WEIGHT = "Hy-MT3-7B-Q4_K_M.gguf"
WEIGHT_BYTES = 5145531232
WEIGHT_SHA = "e08a5098918c6615e1a84fbe714637237bfdc832e17761bdde4bb65878eb17c9"
RUNTIME = "llama-b12870"
RUNTIME_URL = f"https://github.com/ggml-org/llama.cpp/releases/download/b12870/{RUNTIME}-bin-macos-arm64.tar.gz"
RUNTIME_SHA = "1851d7467a18c632bf720b7c99b2d32f181c51be6210e33e03ed6db8e8063660"


def download(root):
    from huggingface_hub import hf_hub_download
    from tqdm.auto import tqdm

    class Progress(tqdm):
        def update(self, n=1):
            result = super().update(n)
            emit(type="progress", message="正在下载 Hy-MT3-7B", completed=self.n, total=self.total or 0)
            return result

    weight = root / WEIGHT
    if not weight.is_file() or weight.stat().st_size != WEIGHT_BYTES:
        emit(type="progress", message="正在连接模型下载服务")
        hf_hub_download(REPO, WEIGHT, revision=REVISION, local_dir=root, token=False, tqdm_class=Progress)
    emit(type="progress", message="正在校验 Hy-MT3-7B")
    if weight.stat().st_size != WEIGHT_BYTES or checksum(weight) != WEIGHT_SHA:
        weight.unlink(missing_ok=True)
        raise ValueError("Hy-MT3-7B 文件校验失败，请重新下载")

    runtime = root / RUNTIME
    if not (runtime / "llama-server").is_file():
        emit(type="progress", message="正在下载本地推理组件")
        with tempfile.TemporaryDirectory(prefix=".runtime-", dir=root) as install:
            install = Path(install)
            archive = install / "runtime.tar.gz"
            with urllib.request.urlopen(RUNTIME_URL, timeout=60) as response, archive.open("wb") as output:
                if not response.url.startswith("https://"):
                    raise ValueError("本地推理组件下载链接无效")
                shutil.copyfileobj(response, output)
            if checksum(archive) != RUNTIME_SHA:
                raise ValueError("本地推理组件校验失败")
            with tarfile.open(archive) as bundle:
                bundle.extractall(install, filter="data")
            if not (install / RUNTIME / "llama-server").is_file():
                raise ValueError("本地推理组件缺少可执行文件")
            if runtime.exists():
                shutil.rmtree(runtime)
            os.replace(install / RUNTIME, runtime)
    mark = root / "ready.tmp"
    mark.write_text(json.dumps({"revision": REVISION, "sha256": WEIGHT_SHA, "bytes": WEIGHT_BYTES,
                                "runtime": RUNTIME, "runtimeSHA256": RUNTIME_SHA}))
    os.replace(mark, root / "ready.json")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    args = parser.parse_args()
    args.root.mkdir(parents=True, exist_ok=True)
    with (args.root / ".install.lock").open("wb") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        download(args.root)
    emit(type="done")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        emit(type="error", message=str(error)[:400])
        sys.exit(1)
