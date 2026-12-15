#!/usr/bin/env python3
"""Verify the byte-exact native receipts instead of reformatting them."""

import argparse
import gzip
import hashlib
import json
import re
import subprocess
from pathlib import Path


def archived_receipt(directory: Path, name: str, commit: str) -> bytes:
    if not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise ValueError(f"invalid archive commit for receipt: {name}")
    repository = Path(__file__).resolve().parents[3]
    path = (directory.resolve().relative_to(repository) / name).as_posix()
    result = subprocess.run(
        ["git", "cat-file", "blob", f"{commit}:{path}"], cwd=repository, capture_output=True, check=False,
    )
    if result.returncode != 0:
        raise ValueError(f"archived receipt unavailable: {commit}:{path}")
    return result.stdout


def verify(directory: Path) -> int:
    index = json.loads((directory / "INDEX.json").read_text(encoding="utf-8"))
    files = index["files"]
    if not isinstance(files, dict) or not files:
        raise ValueError("INDEX.json must declare receipt files")
    local = {name for name, expected in files.items() if "archive_commit" not in expected}
    actual = {path.name for path in directory.iterdir() if path.is_file() and path.name != "INDEX.json"}
    if actual != local:
        raise ValueError(f"receipt inventory differs: missing={sorted(local - actual)}, extra={sorted(actual - local)}")
    for name, expected in files.items():
        if Path(name).name != name or name in {".", "..", "INDEX.json"}:
            raise ValueError(f"invalid receipt name: {name}")
        path = directory / name
        if path.is_symlink():
            raise ValueError(f"receipt must not be a symlink: {name}")
        if "archive_commit" in expected:
            data = archived_receipt(directory, name, expected["archive_commit"])
        else:
            data = path.read_bytes()
        if len(data) != expected["bytes"] or hashlib.sha256(data).hexdigest() != expected["sha256"]:
            raise ValueError(f"receipt bytes or SHA-256 differ: {name}")
        original_fields = {"original_bytes", "original_sha256"}
        if original_fields & expected.keys():
            if not original_fields <= expected.keys() or not name.endswith(".gz"):
                raise ValueError(f"incomplete original-content provenance: {name}")
            original = gzip.decompress(data)
            if len(original) != expected["original_bytes"] or hashlib.sha256(original).hexdigest() != expected["original_sha256"]:
                raise ValueError(f"original content bytes or SHA-256 differ: {name}")
    return len(files)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directories", nargs="*", type=Path, default=[Path(__file__).resolve().parent / "receipts"])
    args = parser.parse_args()
    try:
        for directory in args.directories:
            print(f"Verified {verify(directory)} byte-exact receipts: {directory}")
    except (OSError, KeyError, TypeError, ValueError, gzip.BadGzipFile) as error:
        raise SystemExit(f"Receipt integrity failure: {error}") from error
