"""Build separate iikb ranked and validation data from pinned, unmodified upstream dictionaries.
The Dicta projection is explicitly noncommercial (CC BY-NC 4.0). No upstream files are edited.
"""
import argparse, pathlib, gzip, json, hashlib, math, struct, re, importlib.util, sys
import pyarrow.parquet as pq
from collections import Counter
sys.dont_write_bytecode = True
P=argparse.ArgumentParser()
P.add_argument('--latinime',type=pathlib.Path,required=True)
P.add_argument('--dicta',type=pathlib.Path,required=True)
P.add_argument('--base',type=pathlib.Path,required=True)
P.add_argument('--extra',type=pathlib.Path)
P.add_argument('--out',type=pathlib.Path,required=True)
a=P.parse_args();a.out.mkdir(parents=True,exist_ok=True)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def verify(root):
 lock=json.loads((root/'source-lock.json').read_text())
 for name,v in lock['files'].items():
  p=root/name
  assert p.stat().st_size==v['size'] and sha(p)==v['sha256'],p
 return lock
al=verify(a.latinime);dl=verify(a.dicta)
assert dl['license']=='CC-BY-NC-4.0'
remove=dict.fromkeys([*range(0x591,0x5BE),0x5BF,0x5C1,0x5C2,0x5C4,0x5C5,0x5C7])
pattern=re.compile(r"[א-ת׳״']{1,48}\Z")
def norm(w):
 if not w:return ''
 w=w.translate(remove).replace('’','׳').replace('‘','׳').replace('"','״')
 return w if pattern.fullmatch(w) else ''
def read_rank(path):
 return {w:float(n) for w,n in (l.split('\t') for l in path.read_text().splitlines())}
base=read_rank(a.base)
if a.extra:
 for w,n in read_rank(a.extra).items():base.setdefault(w,n)
rank=dict(base); android={}; raw_count=0
with gzip.open(a.latinime/'dictionaries/iw_wordlist.combined.gz','rt',encoding='utf-8-sig') as f:
 header=next(f).strip()
 for line in f:
  line=line.strip()
  if not line.startswith('word='):continue
  raw_count+=1
  fields=dict(x.split('=',1) for x in line.split(',') if '=' in x)
  w=norm(fields.get('word'));freq=int(fields['f'])
  if not w or fields.get('flags',''):continue
  android[w]=max(freq,android.get(w,0))
# AOSP frequency is a ranking score, not a token count; map monotonically to a heuristic prior.
for w,f in android.items():rank[w]=max(rank.get(w,0),3*2**((f-85)/13))
def write_rank(path,r):
 with path.open('w',encoding='utf8') as f:
  for w,n in sorted(r.items()):f.write(f'{w}\t{n:.6g}\n')
write_rank(a.out/'he-latinime-rank.tsv',rank)
nc=dict(rank)
# Read upstream versions from source manifest rather than hard-coding a single future filename.
names=dl['files'];default=[n for n in names if n.startswith('wordlist-') and n.endswith('.parquet')]
attested=[n for n in names if n.startswith('attested-wordlist-') and n.endswith('.parquet')]
assert len(default)==len(attested)==1
dp=pq.ParquetFile(a.dicta/default[0]);ap=pq.ParquetFile(a.dicta/attested[0])
# Read categorical names from the official Parquet metadata, never assume enum integer order.
features=json.loads(dp.schema_arrow.metadata[b'huggingface'])['info']['features']
af=json.loads(ap.schema_arrow.metadata[b'huggingface'])['info']['features']
genres=af['genres']['feature']['names']
assert set(['Modern','Rabbinic','Talmud'])<=set(genres)
# Preserve every observed surface form, including the actual attached prefix.
seen_genres={};att_count=0
for batch in ap.iter_batches(batch_size=65536,columns=['wordform','prefix','genres']):
 for row in batch.to_pylist():
  att_count+=1
  w=norm((row['prefix'] or '')+(row['wordform'] or ''))
  if not w:continue
  mask=sum(1<<i for i in set(row['genres'] or []))
  seen_genres[w]=seen_genres.get(w,0)|mask
for w,mask in seen_genres.items():
 modern=bool(mask&(1<<genres.index('Modern')))
 rabbinic=bool(mask&(1<<genres.index('Rabbinic')))
 talmud=bool(mask&(1<<genres.index('Talmud')))
 # Attestation signals presence, not raw frequency. Do not let rare poetry outrank observed common words.
 nc[w]=max(nc.get(w,0), 3.0 if modern else 1.5 if rabbinic or talmud else .5)
print('Attested',att_count,'surface forms',len(seen_genres),flush=True)
# Use the exact upstream prefix-attachment implementation (not a reimplementation).
spec=importlib.util.spec_from_file_location('dicta_original_wordlist_query',a.dicta/'wordlist_query.py')
q=importlib.util.module_from_spec(spec);sys.modules[spec.name]=q;spec.loader.exec_module(q)
table=json.loads((a.dicta/'prefix-table.json').read_text())
# Bounded productive expansion of common bases; all original theoretical bare spellings are indexed separately.
prefixes=('ו','ה','ב','כ','ל','מ','ש','וה','וב','ול','ומ','וש','שה','שב','של','כש','כשה','ד','וד','מד','בד')
prefixes=tuple(p for p in prefixes if p in table)
common={w for w,_ in sorted(rank.items(),key=lambda x:(-x[1],x[0]))[:30000]}
labels={c:features[c]['names'] for c in q.MORPH_COLS}
required=list(dict.fromkeys(['word','haser','maleh_forms','lex','inversive_vav','aramaic','rabbinic','pre_modern_form','poetry','artificial','tanakh',*q.MORPH_COLS]))
all_valid=set(seen_genres);gen={};bare=set();rows=0;eligible_rows=0
for batch in dp.iter_batches(batch_size=32768,columns=required):
 for row in batch.to_pylist():
  rows+=1
  spellings={norm(row['word']),norm(row['haser']),*(norm(w) for w in (row['maleh_forms'] or []))}
  spellings.discard('');bare.update(spellings)
  word=norm(row['word'])
  if word not in common or not word or row['artificial'] or row['poetry']:continue
  # Preserve original morphology codes/labels and call upstream rule function.
  row['morph']=q.Morph(*(None if row[c] is None or row[c]<0 else labels[c][row[c]] for c in q.MORPH_COLS))
  eligible_rows+=1
  domain='Rabbinic' if row['aramaic'] or row['rabbinic'] or row['pre_modern_form'] else 'Modern'
  allow_aramaic,medieval,rabbinic=q._genre_flags(domain)
  for pre in prefixes:
   if not allow_aramaic and any(c in 'דאק' for c in pre):continue
   if not rabbinic and q._def_after_prep(pre):continue
   if 'ק' in pre and not row['aramaic']:continue
   if not any(q._combines(fn,row,pre,word[0],medieval,rabbinic) for fn in table[pre]['fns'] if not fn['interrog']):continue
   surface=norm(pre+word)
   if not surface:continue
   # Smaller priors for generated rather than attested forms; do not overrule actual frequency.
   prior=max(.4,min(120.0,rank[word]*(.12 if len(pre)==1 else .035)))
   gen[surface]=max(gen.get(surface,0),prior)
 if rows%327680==0:print('Default rows',rows,'bare forms',len(bare),'generated',len(gen),flush=True)
assert rows==dp.metadata.num_rows and att_count==ap.metadata.num_rows
for w,n in gen.items():nc[w]=max(nc.get(w,0),n)
all_valid.update(bare);all_valid.update(gen)
write_rank(a.out/'he-dicta-noncommercial-rank.tsv',nc)
# The validity-only index includes every supported distinct source spelling, but never competes in the ranked trie.
# HEV1: version, word count, block count, 32-word front-coded blocks, UInt32 block offsets.
def pack_valid(path,words):
 blob=bytearray();offsets=[0]
 values=sorted(w.encode('utf8') for w in words)
 for i in range(0,len(values),32):
  previous=b''
  for w in values[i:i+32]:
   n=0
   while n<min(len(w),len(previous)) and w[n]==previous[n]:n+=1
   suffix=w[n:];assert n<256 and len(suffix)<256
   blob.extend(bytes([n,len(suffix)]));blob.extend(suffix);previous=w
  offsets.append(len(blob))
 path.write_bytes(b'HEV1'+struct.pack('<II',len(values),len(offsets)-1)+struct.pack('<'+'I'*len(offsets),*offsets)+blob)
pack_valid(a.out/'he-dicta-valid.words',all_valid)
stats={'latinime':al,'dicta':dl,'profile':'noncommercial','baselineWords':len(base),'latinimeRawRows':raw_count,'latinimeSupportedWords':len(android),'latinimeNewWords':len(android.keys()-base.keys()),'rankedPermissiveWords':len(rank),'dictaDefaultRows':rows,'dictaAttestedRows':att_count,'dictaAttestedSurfaceForms':len(seen_genres),'dictaBareSpellings':len(bare),'dictaPrefixEligibleRows':eligible_rows,'dictaGeneratedSurfaces':len(gen),'dictaValidityWords':len(all_valid),'rankedNoncommercialWords':len(nc),'validityBytes':(a.out/'he-dicta-valid.words').stat().st_size,'sourceRules':'original wordlist_query._combines, prefix-table.json; bounded common-prefix projection','ranking':'AOSP scores mapped to heuristic priors; Dicta attestation not frequency; existing corpus counts retained'}
(a.out/'he-vendor-provenance.json').write_text(json.dumps(stats,ensure_ascii=False,indent=2)+'\n')
for w in ('ההרחבות','באפליקציה','באפליקציות','ההשלמות','שההשלמות','להטמיע','אמר','דלא','רמב״ם'):
 print(w,'old',base.get(w),'latinime',rank.get(w),'combined',nc.get(w),'dictaAttested',w in seen_genres,'dictaGenerated',w in gen,'dictaValidity',w in all_valid,flush=True)
print(json.dumps({k:v for k,v in stats.items() if k not in ('latinime','dicta')},ensure_ascii=False),flush=True)
