#!/usr/bin/env python3
"""Keep the modification times of unchanged source files across checkouts."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def tracked(root: Path) -> list[str]:
    listed = subprocess.run(["git", "ls-files", "-z"], cwd=root, check=True, capture_output=True, text=True)
    return [name for name in listed.stdout.split("\0") if name and (root / name).is_file()]


def save(root: Path, manifest: Path) -> int:
    times = {name: [digest(root / name), (root / name).stat().st_mtime_ns] for name in tracked(root)}
    manifest.write_text(json.dumps(times))
    return len(times)


def restore(root: Path, manifest: Path) -> int:
    restored = 0
    for name, (known, time) in json.loads(manifest.read_text()).items():
        path = root / name
        if path.is_file() and digest(path) == known:
            os.utime(path, ns=(time, time))
            restored += 1
    return restored


if __name__ == "__main__":
    command, manifest = sys.argv[1], Path(sys.argv[2])
    count = {"save": save, "restore": restore}[command](Path.cwd(), manifest)
    print(f"{command}d the times of {count} files")
