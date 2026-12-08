"""Compile a reviewed wordlist data pack with iikb's original HXL2 builder.

Creates a NEW staging directory. No changes to the app's source or existing artifacts.
"""
import argparse, hashlib, json, pathlib, shutil, subprocess
p=argparse.ArgumentParser()
p.add_argument("--pack",type=pathlib.Path,required=True)
p.add_argument("--builder",type=pathlib.Path,required=True)
p.add_argument("--out",type=pathlib.Path,required=True)
p.add_argument("--profile",choices=("noncommercial","permissive"),required=True)
a=p.parse_args()
if a.out.exists():raise SystemExit("Output must be a new staging directory")
stats=json.loads((a.pack/"he-vendor-provenance.json").read_text())
a.out.mkdir(parents=True)
def build(source,target):
 subprocess.run([str(a.builder.resolve()),str(a.pack/source),str(a.out/target)],check=True)
def copy(name):shutil.copyfile(a.pack/name,a.out/name)
build("he-latinime-rank.tsv","he.lexicon")
copy("he-latinime-NOTICE.txt")
if a.profile=="noncommercial":
 assert stats["dicta"]["license"]=="CC-BY-NC-4.0"
 build("he-dicta-noncommercial-rank.tsv","he-dicta-noncommercial.lexicon")
 for name in ("he-dicta-valid.words","he-dicta-LICENSE.txt","he-dicta-README.md"):copy(name)
else:
 stats={k:v for k,v in stats.items() if not k.lower().startswith("dicta") and k not in ("rankedNoncommercialWords","validityBytes","sourceRules","profile")}
 stats["ranking"]="AOSP score priors and existing corpus counts, no Dicta data"
stats["profile"]=a.profile
(a.out/"he-vendor-provenance.json").write_text(json.dumps(stats,ensure_ascii=False,indent=2)+"\n")
files={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in a.out.iterdir() if f.is_file()}
(a.out/"runtime-manifest.json").write_text(json.dumps({"profile":a.profile,"files":files},indent=2)+"\n")
print(json.dumps(files,indent=2))
