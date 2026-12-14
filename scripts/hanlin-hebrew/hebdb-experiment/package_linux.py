#!/usr/bin/env python3
"""Package the built Linux harness and its exact Swift runtime, without model/text inputs."""
import argparse
import datetime
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tarfile
import urllib.request

def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--package",type=Path,required=True)
    args=ap.parse_args()
    package=args.package.resolve()
    evidence=package/"evidence";evidence.mkdir(exist_ok=True)
    output=package/"linux-runtime";output.mkdir(exist_ok=False)
    bindir=Path(subprocess.check_output(["swift","build","-c","release","--show-bin-path"],cwd=package,text=True).strip())
    binary=bindir/"ContextDevelopment"
    shutil.copy2(binary,output/"ContextDevelopment")
    runtime=output/"runtime";runtime.mkdir()
    result=subprocess.run(["ldd",str(binary)],text=True,capture_output=True,check=True)
    (evidence/"ldd.txt").write_text(result.stdout+result.stderr)
    copied={};system={}
    for line in result.stdout.splitlines():
        if "=>" not in line:
            continue
        name,target=line.strip().split("=>",1)
        name=name.strip();target=target.strip().split()[0]
        if target=="not":
            raise RuntimeError("Missing runtime dependency: "+name)
        source=Path(target)
        if "/swift/" in str(source):
            assert "/" not in name and source.is_file()
            dest=runtime/name;shutil.copy2(source,dest)
            copied[name]={"source":str(source),"bytes":dest.stat().st_size,"sha256":digest(dest)}
        else:
            system[name]=str(source)
    assert "libswiftCore.so" in copied
    licenses=output/"licenses";licenses.mkdir()
    urls={
        "Swift-LICENSE.txt":"https://raw.githubusercontent.com/swiftlang/swift/main/LICENSE.txt",
        "Foundation-LICENSE.txt":"https://raw.githubusercontent.com/swiftlang/swift-corelibs-foundation/main/LICENSE",
        "Swift-Foundation-LICENSE.txt":"https://raw.githubusercontent.com/swiftlang/swift-foundation/main/LICENSE.txt",
        "Unicode-ICU-LICENSE.txt":"https://raw.githubusercontent.com/unicode-org/icu/main/LICENSE",
    }
    license_sources={}
    for name,url in urls.items():
        request=urllib.request.Request(url,headers={"User-Agent":"Niv-HebDB-CI-runtime/1"})
        with urllib.request.urlopen(request,timeout=30) as response:
            content=response.read(128*1024+1)
        assert len(content)<=128*1024
        p=licenses/name;p.write_bytes(content)
        license_sources[name]={"url":url,"sha256":digest(p),"bytes":len(content)}
    shutil.copy2(package/"source-manifest.json",output/"source-manifest.json")
    manifest={
        "schema":"niv-hebdb-linux-runtime/1","utc":datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "source":json.loads((package/"source-manifest.json").read_text())["source_commit"],
        "binary":{"bytes":binary.stat().st_size,"sha256":digest(binary)},
        "swift":subprocess.check_output(["swift","--version"],text=True),
        "distribution":Path("/etc/os-release").read_text(),
        "libc":subprocess.check_output(["ldd","--version"],text=True).splitlines()[0],
        "runtime":copied,"system_dependencies":system,"license_sources":license_sources,
        "model_or_sample_data_included":False,
    }
    (output/"manifest.json").write_text(json.dumps(manifest,indent=2)+"\n")
    archive=evidence/"linux-runtime.tar.gz"
    with tarfile.open(archive,"w:gz") as tar:
        for path in sorted(output.rglob("*")):
            if path.is_file():
                tar.add(path,arcname=str(path.relative_to(output)),recursive=False)
    (evidence/"runtime-artifact.json").write_text(json.dumps({
        "bytes":archive.stat().st_size,"sha256":digest(archive),"runtime":manifest},indent=2)+"\n")
    print(json.dumps({"binary":manifest["binary"],"runtime_libraries":len(copied),
                      "archive_bytes":archive.stat().st_size,"archive_sha256":digest(archive)}))
if __name__=="__main__":
    main()
