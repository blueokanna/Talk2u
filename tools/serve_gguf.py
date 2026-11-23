"""Start a loopback llama.cpp server for Talk2U using a local GGUF and device."""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", type=Path)
    parser.add_argument("--server", default="llama-server")
    parser.add_argument("--device", help="Exact device from llama-server --list-devices, or cpu")
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    server = shutil.which(args.server)
    if not server or not args.model.is_file() or not 1 <= args.port <= 65535:
        parser.error("A llama-server executable, model file and valid TCP port are required")
    with args.model.open("rb") as model:
        if model.read(4) != b"GGUF":
            parser.error("Expected a GGUF model")
    devices = subprocess.run([server, "--list-devices"], stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, errors="replace", check=True).stdout
    names = re.findall(r"^\s+([\w.-]+):\s+.+", devices, re.MULTILINE)
    device = args.device or (names[0] if names else "cpu")
    if device != "cpu" and device not in names:
        parser.error(f"Device {device!r} is unavailable. {devices.strip()}")
    argv = [server, "--model", str(args.model.resolve()), "--alias", "talk2u-local", "--host", "127.0.0.1",
            "--port", str(args.port), "--ctx-size", "4096", "--parallel", "1", "--no-webui",
            "--device", "none" if device == "cpu" else device, "--n-gpu-layers", "0" if device == "cpu" else "auto"]
    print(f"Talk2U endpoint http://127.0.0.1:{args.port}/v1/chat/completions ({device})", flush=True)
    if os.name == "nt":
        return subprocess.call(argv)
    os.execv(server, argv)


if __name__ == "__main__":
    raise SystemExit(main())
