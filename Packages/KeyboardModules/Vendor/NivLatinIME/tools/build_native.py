from pathlib import Path
import concurrent.futures,subprocess,sys,os
root=Path(__file__).resolve().parents[1]
out=root/'build-host';out.mkdir(exist_ok=True)
sources=(root/'sources.txt').read_text().splitlines()+['NivLatinIME.cpp']
def compile_one(name):
    src=root/name; obj=out/(name.replace('/','_')+'.o')
    cmd=['g++','-std=c++17','-O2','-DHOST_TOOL','-fPIC','-I'+str(root/'src'),'-I'+str(root/'compat'),'-I'+str(root/'include'),'-c',str(src),'-o',str(obj)]
    p=subprocess.run(cmd,capture_output=True,text=True)
    if p.returncode: raise RuntimeError(name+'\n'+p.stderr)
    return obj
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
    objs=list(ex.map(compile_one,sources))
subprocess.run(['ar','rcs',str(out/'libNivLatinIME.a'),*map(str,objs)],check=True)
print('NATIVE BUILD PASS',len(objs),'translation units')
