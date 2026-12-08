"""Discover new upstream revisions, or fetch explicitly reviewed pinned revisions.

Original files are immutable and kept in revision-specific directories. Nothing changes
in the app until compile_wordlists.py is run and its generated data passes review/tests.
"""
import argparse, base64, hashlib, json, os, pathlib, re, urllib.request
AOSP="https://android.googlesource.com/platform/packages/inputmethods/LatinIME"
DICTA="https://huggingface.co/datasets/dicta-il/wordlist"
HF="https://huggingface.co/api/datasets/dicta-il/wordlist"
def get(url):
    with urllib.request.urlopen(urllib.request.Request(url,headers={"User-Agent":"HanlinKeyboardLab/1.0"}),timeout=60) as r:
        return r.read()
def sha(b):return hashlib.sha256(b).hexdigest()
def json_aosp(url):return json.loads(get(url).decode().split("\n",1)[1])
def revision(s):
    if not re.fullmatch("[a-f0-9]{40}",s):raise ValueError("Specify a full upstream commit SHA")
    return s
def save(root, name, data, expected=None):
    dst=root/name
    if expected and sha(data)!=expected:raise ValueError("Upstream checksum mismatch: "+name)
    if dst.exists():
        if sha(dst.read_bytes())!=sha(data):raise ValueError("Existing pinned file differs: "+str(dst))
    else:
        dst.parent.mkdir(parents=True,exist_ok=True)
        tmp=dst.with_name(dst.name+".part")
        tmp.write_bytes(data);os.replace(tmp,dst)
    return {"sha256":sha(data),"size":len(data)}
def write_lock(root,lock):
    path=root/"source-lock.json"
    if path.exists() and json.loads(path.read_text())!=lock:raise ValueError("Existing source lock differs")
    if not path.exists():path.write_text(json.dumps(lock,indent=2)+"\n")
def main():
    p=argparse.ArgumentParser()
    p.add_argument("--root",type=pathlib.Path,required=True)
    p.add_argument("--latinime");p.add_argument("--dicta");p.add_argument("--discover",action="store_true")
    a=p.parse_args()
    if a.discover:
        upstream=json_aosp(AOSP+"/+/refs/heads/main?format=JSON")
        hf=json.loads(get(HF+"?blobs=true"))
        print(json.dumps({"latinime":upstream["commit"],"dicta":hf["sha"],"dictaLicense":hf.get("cardData",{}).get("license"),"dictaFiles":[x["rfilename"] for x in hf["siblings"]]},indent=2))
        return
    if not a.latinime or not a.dicta:p.error("Use --discover, then pass both reviewed full SHAs")
    ar=revision(a.latinime);dr=revision(a.dicta)
    aroot=a.root/"LatinIME"/ar;droot=a.root/"DictaWordlist"/dr
    af={}
    for name in ("NOTICE","dictionaries/iw_wordlist.combined.gz"):
        af[name]=save(aroot,name,base64.b64decode(get(AOSP+"/+/"+ar+"/"+name+"?format=TEXT")))
    write_lock(aroot,{"upstream":AOSP,"revision":ar,"license":"Apache-2.0 (repository NOTICE)","files":af})
    hf=json.loads(get(HF+"/revision/"+dr+"?blobs=true"))
    if hf["sha"]!=dr or hf.get("cardData",{}).get("license")!="cc-by-nc-4.0":raise ValueError("Review updated Dicta revision/license")
    available={x["rfilename"]:x for x in hf["siblings"]}
    defaults=[n for n in available if n.startswith("wordlist-") and n.endswith(".parquet")]
    attested=[n for n in available if n.startswith("attested-wordlist-") and n.endswith(".parquet")]
    if len(defaults)!=1 or len(attested)!=1:raise ValueError("Review updated schema/configs")
    files=[".gitattributes","README.md","CHANGELOG.MD","prefix-table.json","wordlist_query.py",*defaults,*attested]
    df={}
    for name in files:
        expected=available[name].get("lfs",{}).get("sha256")
        df[name]=save(droot,name,get(DICTA+"/resolve/"+dr+"/"+name),expected)
    write_lock(droot,{"upstream":DICTA,"revision":dr,"license":"CC-BY-NC-4.0","files":df})
    print(aroot,droot)
if __name__=="__main__":main()
