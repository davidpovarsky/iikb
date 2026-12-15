#!/usr/bin/env python3
"""Read-only byte/hash check of the four public development streams.

The manifest is parsed as JSON, so formatting it is harmless. Confirmation entries
are counted as metadata only; their paths and contents are never accessed.
"""

import argparse
import hashlib
import json
from pathlib import Path
import re
import sys

DOMAINS = ("modern", "mixed", "torah", "english")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate manifest key: " + key)
        result[key] = value
    return result


def verify(manifest_path):
    manifest = json.loads(manifest_path.read_bytes(), object_pairs_hook=unique_object)
    if not isinstance(manifest, dict) or manifest.get("schema") != "niv-installed-ab-freeze/1":
        raise ValueError("Unsupported freeze manifest schema")
    entries = manifest.get("fixtures")
    if not isinstance(entries, list) or any(not isinstance(entry, dict) for entry in entries):
        raise ValueError("Manifest fixtures must be an array of objects")
    if any(entry.get("split") not in ("development", "confirmation") for entry in entries):
        raise ValueError("Unknown fixture split")
    development = [entry for entry in entries if entry["split"] == "development"]
    if len(development) != 4:
        raise ValueError("Expected exactly four development entries")
    by_domain = {}
    for entry in development:
        domain = entry.get("domain")
        if domain not in DOMAINS or domain in by_domain:
            raise ValueError("Development domains must be modern, mixed, torah and english exactly once")
        by_domain[domain] = entry

    verified = []
    root = manifest_path.parent
    for domain in DOMAINS:
        entry = by_domain[domain]
        fixture_id = "continuous-development-" + domain + "-v1"
        relative = Path("fixtures") / "development" / (fixture_id + ".json")
        if entry.get("fixtureID") != fixture_id or entry.get("path") != relative.as_posix():
            raise ValueError("Unexpected development identity/path: " + domain)
        expected_size = entry.get("bytes")
        expected_hash = entry.get("sha256")
        if type(expected_size) is not int or expected_size <= 0:
            raise ValueError("Invalid byte count: " + fixture_id)
        if not isinstance(expected_hash, str) or re.fullmatch(r"[0-9a-f]{64}", expected_hash) is None:
            raise ValueError("Invalid SHA256: " + fixture_id)
        # No symlink may redirect a public path to private confirmation or another file.
        path = root
        for part in relative.parts:
            path = path / part
            if path.is_symlink():
                raise ValueError("Symlink is not a frozen public fixture path: " + relative.as_posix())
        if not path.is_file():
            raise ValueError("Missing public development fixture: " + relative.as_posix())
        actual_size = path.stat().st_size
        if actual_size != expected_size:
            raise ValueError("Byte count mismatch: " + relative.as_posix())
        digest = hashlib.sha256()
        bytes_read = 0
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(65536), b""):
                bytes_read += len(chunk)
                digest.update(chunk)
        if bytes_read != expected_size or digest.hexdigest() != expected_hash:
            raise ValueError("SHA256/read-size mismatch: " + relative.as_posix())
        verified.append({"fixtureID": fixture_id, "bytes": bytes_read, "sha256": expected_hash})
    return {
        "status": "ok",
        "verifiedDevelopmentFiles": len(verified),
        "development": verified,
        "confirmationMetadataEntries": sum(entry["split"] == "confirmation" for entry in entries),
        "confirmationContentRead": False,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=Path(__file__).with_name("fixture-freeze.json"))
    args = parser.parse_args()
    try:
        result = verify(args.manifest)
    except (OSError, ValueError, TypeError) as error:
        print(json.dumps({"status": "failed", "error": str(error)}, sort_keys=True), file=sys.stderr)
        return 1
    print(json.dumps(result, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
