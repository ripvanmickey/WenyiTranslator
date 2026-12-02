"""Keep 30B workers exclusive and detect other active local model runtimes."""
import argparse
import contextlib
import ctypes
import fcntl
import json
import os
from pathlib import Path
import sys
import threading


LOCK_NAME = ".nemotron-30b.lock"
LARGE_RUNTIME_BYTES = 4 * 1024**3
POLL_SECONDS = 0.5


class LocalModelConflict(RuntimeError):
    code = "local_model_conflict"


class LocalModelCheckFailed(RuntimeError):
    code = "local_model_check_failed"


def error_reply(error):
    return {"type": "error", "code": error.code, "message": str(error)}


class _DarwinProcessUsage(ctypes.Structure):
    # rusage_info_v0 in Darwin's sys/resource.h.
    _fields_ = [
        ("uuid", ctypes.c_ubyte * 16),
        ("user_time", ctypes.c_uint64),
        ("system_time", ctypes.c_uint64),
        ("pkg_idle_wakeups", ctypes.c_uint64),
        ("interrupt_wakeups", ctypes.c_uint64),
        ("pageins", ctypes.c_uint64),
        ("wired_size", ctypes.c_uint64),
        ("resident_size", ctypes.c_uint64),
        ("physical_footprint", ctypes.c_uint64),
        ("start_abstime", ctypes.c_uint64),
        ("exit_abstime", ctypes.c_uint64),
    ]


class DarwinProcesses:
    def __init__(self):
        if sys.platform != "darwin":
            raise LocalModelCheckFailed("Local model detection requires macOS.")
        try:
            self._lib = ctypes.CDLL("/usr/lib/libproc.dylib", use_errno=True)
            self._lib.proc_listallpids.argtypes = [ctypes.c_void_p, ctypes.c_int]
            self._lib.proc_listchildpids.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.c_int]
            self._lib.proc_pidpath.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.c_uint32]
            self._lib.proc_name.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.c_uint32]
            self._lib.proc_pid_rusage.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_void_p]
        except (AttributeError, OSError):
            raise LocalModelCheckFailed("Could not access the macOS process inventory.") from None

    @staticmethod
    def _list_ids(read):
        # libproc reports a PID count, while the input buffer length is in bytes.
        count = read(None, 0)
        if count < 0:
            raise LocalModelCheckFailed("Could not read the macOS process inventory.")
        capacity = count + 32
        for _ in range(3):
            buffer = (ctypes.c_int * capacity)()
            reported = read(buffer, ctypes.sizeof(buffer))
            if reported < 0:
                raise LocalModelCheckFailed("Could not read the macOS process inventory.")
            if reported < capacity:
                return [pid for pid in buffer[:reported] if pid > 0]
            capacity *= 2
        raise LocalModelCheckFailed("Could not read a complete macOS process inventory.")

    def identifiers(self):
        identifiers = self._list_ids(self._lib.proc_listallpids)
        if os.getpid() not in identifiers:
            raise LocalModelCheckFailed("The macOS process inventory is unavailable.")
        return identifiers

    def path(self, pid):
        # PROC_PIDPATHINFO_MAXSIZE, with a fallback for an executable path
        # that disappears during the scan or is inaccessible to this worker.
        buffer = ctypes.create_string_buffer(4096)
        if self._lib.proc_pidpath(pid, buffer, len(buffer)) > 0:
            return os.fsdecode(buffer.value).lower()
        if self._lib.proc_name(pid, buffer, len(buffer)) > 0:
            return os.fsdecode(buffer.value).lower()
        return ""

    def children(self, pid):
        return self._list_ids(lambda buffer, size: self._lib.proc_listchildpids(pid, buffer, size))

    def memory_bytes(self, pid):
        usage = _DarwinProcessUsage()
        if self._lib.proc_pid_rusage(pid, 0, ctypes.byref(usage)) == 0:
            return max(usage.resident_size, usage.physical_footprint)
        return 0


def find_conflict(processes, own_pid):
    studio_parents = []
    large_node_pids = set()
    for pid in processes.identifiers():
        if pid == own_pid:
            continue
        path = processes.path(pid)
        name = os.path.basename(path)
        studio_bundle = any(f"/{bundle}/contents/" in path for bundle in ("bionic.app", "lm studio.app", "lmstudio.app"))
        if studio_bundle:
            studio_parents.append(pid)
        if name == "node" and processes.memory_bytes(pid) >= LARGE_RUNTIME_BYTES:
            # Some MLX backends run within a Node worker. Require corroboration
            # from its installed runtime path or parent app bundle.
            if studio_bundle or path.endswith(("/.lmstudio/.internal/utils/node", "/.lmstudio/apps/bionic/.internal/utils/node")):
                return "Bionic / LM Studio model runner"
            large_node_pids.add(pid)
        if name in {"llama-server", "llama-cli"} or name.startswith(("llama-server-", "llama-cli-")):
            return "llama-server / Bionic / LM Studio"
        if name.startswith(("lmstudio-llama", "lmstudio_llama", "lmstudio-mlx", "lmstudio_mlx")):
            return "LM Studio model runner"
        if name in {"ollama-runner", "ollama_llama_server"} or name.startswith("ollama_llama_server-"):
            return "Ollama model runner"
        if name in {"mlx_lm.server", "mlx-lm-server", "mlx-server", "vllm-server", "sglang-server"}:
            return "Local model server"
        if name == "ollama":
            # Recent Ollama uses the same executable for its idle service and
            # its child inference runner. A child of that kind is active even
            # while model weights are still being loaded.
            if any(os.path.basename(processes.path(child)) == "ollama" for child in processes.children(pid)):
                return "Ollama model runner"
            if processes.memory_bytes(pid) >= LARGE_RUNTIME_BYTES:
                return "Ollama"
        if name.startswith("python") or name in {"uvicorn", "gunicorn", "vllm", "sglang", "torchrun"}:
            # MLX-LM can run through a generic interpreter. Process footprint
            # is a conservative signal without reading anyone's command line.
            if processes.memory_bytes(pid) >= LARGE_RUNTIME_BYTES:
                return "Python / local model runtime"
    if large_node_pids and any(large_node_pids.intersection(processes.children(pid)) for pid in studio_parents):
        return "Bionic / LM Studio model runner"
    return None


@contextlib.contextmanager
def exclusive_30b(root, on_failure=None):
    try:
        descriptor = os.open(root / LOCK_NAME, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600)
    except OSError:
        raise LocalModelCheckFailed("Could not open the Nemotron 30B exclusivity lock.") from None
    try:
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise LocalModelConflict("Wenyi local model") from None
        except OSError:
            raise LocalModelCheckFailed("Could not acquire the Nemotron 30B exclusivity lock.") from None

        processes = DarwinProcesses()
        own_pid = os.getpid()

        def check():
            conflict = find_conflict(processes, own_pid)
            if conflict:
                raise LocalModelConflict(conflict)

        check()
        stop = threading.Event()

        def watch():
            while not stop.wait(POLL_SECONDS):
                try:
                    check()
                except (LocalModelConflict, LocalModelCheckFailed) as error:
                    on_failure(error)
                    return

        monitor = None
        if on_failure is not None:
            monitor = threading.Thread(target=watch, name="nemotron-30b-guard", daemon=True)
            monitor.start()
        try:
            yield check
        finally:
            stop.set()
            if monitor is not None:
                monitor.join()
    finally:
        # The lock file stays in place so all workers lock the same inode.
        os.close(descriptor)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", required=True)
    parser.add_argument("--runtime", type=Path, required=True)
    args = parser.parse_args()
    try:
        with exclusive_30b(args.runtime.resolve()):
            print(json.dumps({"type": "ready"}))
    except (LocalModelConflict, LocalModelCheckFailed) as error:
        print(json.dumps(error_reply(error)))
        sys.exit(1)
