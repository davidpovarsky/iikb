import urllib.request, hashlib, json, pathlib, sys, os
root=pathlib.Path(__file__).resolve().parent
name=sys.argv[1]
s=next(x for x in json.loads((root/'corpus-lock.json').read_text()) if x['id']==name)
url='https://huggingface.co/datasets/HeOCR/'+s['repo']+'/resolve/'+s['rev']+'/'+s['file']
dst=root/(name+'.txt')
if dst.exists():
 assert dst.stat().st_size==s['size']
else:
 h=hashlib.sha256(); n=0; last=0
 part=dst.with_suffix('.part')
 assert not part.exists()
 with urllib.request.urlopen(url,timeout=45) as f, part.open('xb') as out:
  while block:=f.read(4*1024*1024):
   n+=len(block);assert n<=s['size']
   out.write(block);h.update(block)
   if n-last>=100*1024*1024:print(name,n,flush=True);last=n
 assert n==s['size'] and h.hexdigest()==s['sha256'],(name,n,h.hexdigest())
 part.rename(dst)
 print(name,'VERIFIED',n,h.hexdigest(),flush=True)
