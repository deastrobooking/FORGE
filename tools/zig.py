#!/usr/bin/env python3
"""Run the pinned Mach Zig, reusing a sibling game's toolchain if available.

Forge must build on every compiler its games use. `FORGE_ZIG=0.17.0 python3 tools/zig.py build test`
runs the kit on the next compiler instead; that one is only looked up (in .tools/ here or beside a
sibling game), never downloaded."""
import hashlib
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parent.parent
PINNED = "0.16.0-dev.3142+5ccfeb926"
VERSION = os.environ.get("FORGE_ZIG", PINNED)
SIBLINGS = ("Heavy-Water-3", "NOVABOY")
HASHES = {
    "aarch64-macos": "0ab967ed551814e7450ce9b6dc11853c96697e9307b8f9bb4283669d3a9860a8",
    "x86_64-macos": "7ff94c3c5b70e6b90a9aa74308e05f36620a1c0f2b5c7b62635310eb1c93310b",
    "x86_64-linux": "ab4e7bf6358a63e50aeec2243547b63791c75523685ad458d0c339448d723a88",
    "aarch64-linux": "4801ddd0fe720e5b0c177230caa2301ed3ce2e3701beec6c18888b49244c1a5a",
    "x86_64-windows": "3d7adb49db5a80d0c5f29a5dc692dbdf765102d06bff456efc00e5d3a19a92f8",
}


def compiler():
    system = {"Darwin": "macos", "Linux": "linux", "Windows": "windows"}[platform.system()]
    arch = {"arm64": "aarch64", "amd64": "x86_64"}.get(platform.machine().lower(), platform.machine().lower())
    host = f"{arch}-{system}"
    name = f"zig-{host}-{VERSION}"
    executable = "zig.exe" if system == "windows" else "zig"
    local = ROOT / ".tools" / name / executable
    siblings = [ROOT.parent / game / ".tools" / name / executable for game in SIBLINGS]
    installed = shutil.which("zig")
    for path in (local, *siblings, Path(installed) if installed else None):
        if path and path.is_file() and subprocess.check_output([path, "version"], text=True).strip() == VERSION:
            return path
    if VERSION != PINNED:
        raise RuntimeError(f"no Zig {VERSION} found in .tools/ here or beside a sibling game")

    checksum = HASHES[host]
    suffix = ".zip" if system == "windows" else ".tar.xz"
    local.parent.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=local.parent.parent) as work:
        staging = Path(work)
        archive = staging / ("zig" + suffix)
        url = f"https://pkg.hexops.org/zig/{name}{suffix}"
        print(f"Downloading Zig {VERSION}", file=sys.stderr)
        with urllib.request.urlopen(url, timeout=120) as response, archive.open("wb") as output:
            shutil.copyfileobj(response, output)
        if hashlib.sha256(archive.read_bytes()).hexdigest() != checksum:
            raise RuntimeError("Downloaded Zig archive failed checksum verification")
        opener = zipfile.ZipFile if system == "windows" else tarfile.open
        with opener(archive) as package:
            if system != "windows" and hasattr(tarfile, "data_filter"):
                package.extractall(staging, filter="data")
            else:
                # The compiler archive has already passed the pinned SHA-256 check.
                package.extractall(staging)
        (staging / name).rename(local.parent)
    return local


if __name__ == "__main__":
    try:
        sys.exit(subprocess.call([compiler(), *sys.argv[1:]], cwd=ROOT))
    except (KeyError, OSError, RuntimeError, subprocess.CalledProcessError) as error:
        sys.exit(f"toolchain: {error}")
