"""Verify generated language asset integrity against its recorded manifest."""
import argparse
import hashlib
import json
import pathlib

p = argparse.ArgumentParser()
p.add_argument("--resources", type=pathlib.Path, required=True)
a = p.parse_args()
manifest = a.resources / "he-vendor-runtime-manifest.json"
m = json.loads(manifest.read_text())
for name, expected in m["files"].items():
    assert hashlib.sha256((a.resources / name).read_bytes()).hexdigest() == expected, name
print("Generated file integrity: PASS")
