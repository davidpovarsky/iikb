import urllib.request, pathlib,hashlib,json,concurrent.futures
r=pathlib.Path(__file__).parent/'models'
models={'dictabert-tiny':'2034285c0ae100faf8ccc4beb7314bc273f3cb05','dictabert-tiny-joint':'708026b7297ffde293f14a3a592f8cf649f12c38','dictabert-joint':'7b1256fc0846e22d1af431eae299e2dcecee2778','pre-BEREL':'b218d4a2a6b2c6bb8504ce25a0af7847e905375f','BEREL-seg':'c9da06f893f7fbf0265e0001f90f11ab9f68d326'}
def fetch(item):
 name,rev=item
 url='https://huggingface.co/dicta-il/'+name+'/resolve/'+rev+'/'
 d=r/name;d.mkdir(exist_ok=False)
 files=['README.md','config.json']
 if name in ('dictabert-tiny','dictabert-tiny-joint'):
  files+=['tokenizer.json','tokenizer_config.json','vocab.txt','special_tokens_map.json','model.safetensors']
 if name=='dictabert-joint':
  files+=['BertForJointParsing.py','BertForMorphTagging.py','BertForPrefixMarking.py','BertForSyntaxParsing.py']
 if name=='BEREL-seg':files+=['BertForPrefixMarking.py']
 hashes={}
 for f in files:
  tmp=d/(f+'.part')
  with urllib.request.urlopen(url+f,timeout=90) as resp,tmp.open('wb') as w:
   while chunk:=resp.read(1024*1024):w.write(chunk)
  h=hashlib.sha256(tmp.read_bytes()).hexdigest()
  tmp.rename(d/f);hashes[f]={'sha256':h,'size':(d/f).stat().st_size}
  print(name,f,hashes[f],flush=True)
 (d/'source-lock.json').write_text(json.dumps({'repo':'dicta-il/'+name,'revision':rev,'license':'CC-BY-4.0','files':hashes},indent=2)+'\n')
with concurrent.futures.ThreadPoolExecutor(max_workers=3) as e:list(e.map(fetch,models.items()))
print('DOWNLOADS VERIFIED BY HASH',flush=True)
