"""Compile a reviewed wordlist data pack with iikb's original HXL2 builder.

Creates a NEW staging directory. No changes to the app's source or existing artifacts.
"""
import argparse, hashlib, json, pathlib, shutil, subprocess
p=argparse.ArgumentParser()
p.add_argument("--pack",type=pathlib.Path,required=True)
p.add_argument("--builder",type=pathlib.Path,required=True)
p.add_argument("--out",type=pathlib.Path,required=True)
a=p.parse_args()
if a.out.exists():raise SystemExit("Output must be a new staging directory")
stats=json.loads((a.pack/"he-vendor-provenance.json").read_text())
a.out.mkdir(parents=True)
def build(source,target):
 subprocess.run([str(a.builder.resolve()),str(a.pack/source),str(a.out/target)],check=True)
def copy(name):shutil.copyfile(a.pack/name,a.out/name)
build("he-latinime-rank.tsv","he.lexicon")
copy("he-latinime-NOTICE.txt")
# Include both original-source projections, as requested. Preserve attribution and provenance.
build("he-dicta-noncommercial-rank.tsv","he-dicta-noncommercial.lexicon")
for name in ("he-dicta-valid.words","he-dicta-LICENSE.txt","he-dicta-README.md"):copy(name)
(a.out/"he-vendor-provenance.json").write_text(json.dumps(stats,ensure_ascii=False,indent=2)+"\n")
files={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in a.out.iterdir() if f.is_file()}
(a.out/"runtime-manifest.json").write_text(json.dumps({"files":files},indent=2)+"\n")
print(json.dumps(files,indent=2))
