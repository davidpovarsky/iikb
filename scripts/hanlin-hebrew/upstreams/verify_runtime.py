"""Verify profile, reviewed manifest and generated files. Commercial release must not bundle NC data."""
import argparse,hashlib,json,pathlib
p=argparse.ArgumentParser()
p.add_argument("--resources",type=pathlib.Path,required=True)
p.add_argument("--profile",choices=("noncommercial","commercial"),required=True)
a=p.parse_args()
stats=json.loads((a.resources/"he-vendor-provenance.json").read_text())
nc=list(a.resources.glob("he-dicta-*"))
if a.profile=="commercial":
 assert not nc and stats["profile"]=="permissive" and "dicta" not in stats,"NC data must be excluded; rebuild permissive stage"
else:
 assert stats["profile"]=="noncommercial" and len(nc)==4 and stats["dicta"]["license"]=="CC-BY-NC-4.0"
manifest=a.resources/"he-vendor-runtime-manifest.json"
if manifest.exists():
 m=json.loads(manifest.read_text())
 for name,expected in m["files"].items():
  assert hashlib.sha256((a.resources/name).read_bytes()).hexdigest()==expected,name
print("Profile and generated file checks: PASS",a.profile)
