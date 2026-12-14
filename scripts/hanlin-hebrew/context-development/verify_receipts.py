#!/usr/bin/env python3
"""Verify the byte-exact native receipts instead of reformatting them."""

import argparse
import gzip
import hashlib
import json
from pathlib import Path


def verify(directory: Path) -> int:
    index = json.loads((directory / "INDEX.json").read_text(encoding="utf-8"))
    files = index["files"]
    if not isinstance(files, dict) or not files:
        raise ValueError("INDEX.json must declare receipt files")
    actual = {path.name for path in directory.iterdir() if path.is_file() and path.name != "INDEX.json"}
    if actual != set(files):
        raise ValueError(f"receipt inventory differs: missing={sorted(set(files) - actual)}, extra={sorted(actual - set(files))}")
    for name, expected in files.items():
        if Path(name).name != name or name in {".", "..", "INDEX.json"}:
            raise ValueError(f"invalid receipt name: {name}")
        path = directory / name
        if path.is_symlink():
            raise ValueError(f"receipt must not be a symlink: {name}")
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
