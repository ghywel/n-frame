#!/usr/bin/env python3
"""Apply the audited MCI patch only to the recorded FFmpeg release files.

Already-patched files are accepted as a complete set. Unknown or partially
patched sources fail before any mutation. Build directories remain disposable.
"""
import hashlib
import json
from pathlib import Path
import subprocess
import sys


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    here = Path(__file__).resolve().parent
    source = Path(sys.argv[1]).resolve()
    manifest = json.loads((here / "mci-provenance.json").read_text())
    patch = here / "mci-9.0.2.patch"
    if digest(patch) != manifest["patch_sha256"]:
        raise SystemExit("MCI patch does not match its provenance")
    current = {name: digest(source / name) for name in manifest["files"]}
    matches = lambda state: all(current[n] == h[state] for n, h in manifest["files"].items())
    if matches("after"):
        print("MCI: verified already-patched FFmpeg source")
        return
    if not matches("before"):
        raise SystemExit("MCI: unknown or partially patched source; use the recorded pristine FFmpeg 9.0.2 release")
    subprocess.run(["patch", "--batch", "--forward", "--dry-run", "-p1", "-i", str(patch)], cwd=source, check=True)
    subprocess.run(["patch", "--batch", "--forward", "-p1", "-i", str(patch)], cwd=source, check=True)
    if any(digest(source / n) != h["after"] for n, h in manifest["files"].items()):
        raise SystemExit("MCI: patched source verification failed")
    print("MCI: applied and verified acceleration + separate-stride + alpha-fallback patch")


if __name__ == "__main__":
    main()
