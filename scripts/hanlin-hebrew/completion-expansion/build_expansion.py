
"""Niv noncommercial data expansion: complete original attested rows plus counted CC0 source text.
Independent components, versioned outputs. No model training or personal data.
"""
import collections, gzip, hashlib, json, math, pathlib, re, struct, sys, tarfile
import pyarrow.parquet as pq
ROOT=pathlib.Path(__file__).resolve().parent
OLD=ROOT.parent
OUT=ROOT/'compiled';OUT.mkdir(exist_ok=False)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def read_counts(p):
 return {w:float(n) for w,n in (l.rstrip('\n').split('\t') for l in p.open(encoding='utf8'))}
def normalize(w):
 if not w:return ''
 w=w.translate(dict.fromkeys([*range(0x591,0x5be),0x5bf,0x5c1,0x5c2,0x5c4,0x5c5,0x5c7])).replace('’','׳').replace('‘','׳').replace('"','״').replace("'",'׳')
 return w if re.fullmatch(r"[א-ת]+(?:[׳״][א-ת]+)*[׳]?",w) and len(w)<=48 else ''
def hxl_read(p):
 b=p.read_bytes();assert b[:4]==b'HXL2'
 n,sz=struct.unpack_from('<II',b,4)
 chars=b[12:12+sz].decode().split('\n');base=(12+sz+7)//8*8
 assert base+n*8==len(b)
 words={}
 stack=[(0,'')]
 while stack:
  i,w=stack.pop()
  letter,prob,mass,last,child=struct.unpack_from('<BBBBI',b,base+i*8)
  if i:w+=chars[letter]
  if prob:words[w]=math.exp(-prob/10.)
  if child:
   j=child
   while True:
    stack.append((j,w))
    if b[base+j*8+3]:break
    j+=1
 return words
def hev_words(p):
 b=p.read_bytes();assert b[:4]==b'HEV1'
 count,n=struct.unpack_from('<II',b,4);base=12+4*(n+1)
 off=struct.unpack_from('<'+'I'*(n+1),b,12)
 for i in range(n):
  pos=base+off[i];end=base+off[i+1];prev=b''
  while pos<end:
   prefix,length=b[pos],b[pos+1];pos+=2
   prev=prev[:prefix]+b[pos:pos+length];pos+=length
   yield prev.decode()
def blend(parts):
 out=collections.Counter()
 for data,weight in parts:
  total=sum(data.values())
  if total:
   for w,n in data.items():out[w]+=weight*n/total
 return out
def hxl_pack(name,freq):
 letters=sorted(set(''.join(freq)));assert len(letters)<255
 ids={c:i for i,c in enumerate(letters)}
 # same native HXL2 format as existing domain-packs/build_domain_packs.py
 nodes=[[{},0.,0.]]
 for w,prob in sorted(freq.items()):
  at=0;nodes[at][2]+=prob
  for ch in w:
   d=nodes[at][0]
   if ch not in d:d[ch]=len(nodes);nodes.append([{},0.,0.])
   at=d[ch];nodes[at][2]+=prob
  nodes[at][1]+=prob
 order=[(0,0,True)];children=[]
 for ni,letter,last in order:
  d=nodes[ni][0];children.append(len(order) if d else 0)
  keys=sorted(d)
  order.extend((d[k],ids[k],i==len(keys)-1) for i,k in enumerate(keys))
 alphabet='\n'.join(letters).encode()
 b=bytearray(b'HXL2'+struct.pack('<II',len(order),len(alphabet))+alphabet);b+=b'\0'*((-len(b))%8)
 q=lambda p:0 if p<=0 else max(1,min(255,round(-math.log(min(p,1))*10)))
 for i,(ni,letter,last) in enumerate(order):
  _,prob,mass=nodes[ni];b+=struct.pack('<BBBBI',letter,q(prob),q(mass),int(last),children[i])
 dst=OUT/name;dst.write_bytes(b)
 result={'words':len(freq),'nodes':len(nodes),'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest()}
 print(name,result,flush=True);return result
base_m=hxl_read(OLD/'niv-domain-packs-20261208/he-modern.lexicon')
base_s=hxl_read(OLD/'niv-domain-packs-20261208/he-sacred.lexicon')
base_mix=read_counts(OLD/'wordlists-v1/he-dicta-noncommercial-rank.tsv')
print('BASE',len(base_m),len(base_s),len(base_mix),flush=True)
assert (len(base_m),len(base_s),len(base_mix))==(64146,209363,732206)
valid=set(hev_words(OLD/'wordlists-v1/he-dicta-valid.words'))
assert len(valid)==2899079
valid.update(base_mix)
dicta=next((OLD/'vendor-original/DictaWordlist').glob('*/attested-*.parquet'))
par=pq.ParquetFile(dicta)
genres=json.loads(par.schema_arrow.metadata[b'huggingface'])['info']['features']['genres']['feature']['names']
modern_att=set();sacred_att=set();all_att=set();rows=0
for batch in par.iter_batches(batch_size=65536,columns=['wordform','prefix','genres']):
 for row in batch.to_pylist():
  rows+=1
  w=normalize((row['prefix'] or '')+(row['wordform'] or ''))
  if not w:continue
  gs={genres[i] for i in row['genres'] or []}
  all_att.add(w)
  if gs&{'Modern','ModernPoetry'}:modern_att.add(w)
  if gs&{'Rabbinic','Talmud','MedievalPoetry'}:sacred_att.add(w)
assert rows==par.metadata.num_rows==695870
valid.update(all_att)
android={}
p=next((OLD/'vendor-original/LatinIME').glob('*/dictionaries/iw_wordlist.combined.gz'))
with gzip.open(p,'rt',encoding='utf-8-sig') as f:
 for line in f:
  if not line.strip().startswith('word='):continue
  fields=dict(x.split('=',1) for x in line.strip().split(',') if '=' in x)
  w=normalize(fields.get('word'))
  if w and not fields.get('flags',''):android[w]=max(android.get(w,0),3*2**((int(fields['f'])-85)/13))
cc0={w:1. for w in OLD.joinpath('words.txt').read_text().splitlines() if normalize(w)==w}
valid.update(cc0);valid.update(android)
def filter_new(name):
 counts=read_counts(ROOT/(name+'.words.tsv'))
 known={w:n for w,n in counts.items() if w in valid and normalize(w)==w}
 # Novel strings are retained in original corpus and count evidence, not silently marked valid.
 return known,{'observed_types':len(counts),'known_types':len(known),'excluded_unverified':len(counts)-len(known),'observed_tokens':int(sum(counts.values())),'known_tokens':int(sum(known.values()))}
new_m,stats_m=filter_new('modern')
new_s,stats_s=filter_new('sacred')
pby,stats_pby=filter_new('pby')
am={w:1. for w in modern_att};ass={w:1. for w in sacred_att}
modern=blend([(base_m,.50),(new_m,.30),(android,.12),(am,.05),(pby,.02),(cc0,.01)])
sacred=blend([(base_s,.42),(new_s,.53),(ass,.05)])
mixed=blend([(base_mix,.68),(modern,.23),(sacred,.09)])
# Original lexicon membership must survive; no mode loses a previous word.
assert set(base_m)<=modern.keys() and set(base_s)<=sacred.keys() and set(base_mix)<=mixed.keys()
# Any normalized attested form previously unrecognized in mixed must be included even if no assigned domain.
for w in all_att-mixed.keys():mixed[w]=1e-9
# Normalize mixed after adding a minimal floor.
mixed=blend([(mixed,1.)])
print('FULL ATTESTED',rows,len(all_att),len(modern_att),len(sacred_att),'AOSP',len(android),'CC0',len(cc0),flush=True)
packs={}
for name,data in [('he-modern-expanded.lexicon',modern),('he-sacred-expanded.lexicon',sacred),('he-mixed-expanded.lexicon',mixed)]:
 packs[name]=hxl_pack(name,data)
 # Drop the expanded trie from memory immediately between packs.
# Independent bounded corpus pack; no replacement of previous HXC2 resources.
# Keep at most 60k one-word and 90k two-word context rows per domain, top 24 retained continuations.
records={}
def add_contexts(domain,name,data):
 total=int(json.loads((ROOT/(name+'-counts.json')).read_text())['tokens']/4)
 rows_added=0
 records['@'+domain]=f'@{domain}\t{max(total,1)}\t1'.encode()
 for kind,cap in [('bigrams',60000),('trigrams',90000)]:
  rows=[]
  for line in (ROOT/(name+'.'+kind+'.tsv')).open(encoding='utf8'):
   v=line.rstrip('\n').split('\t')
   key=v[0];support=int(v[1]);types=int(v[2])
   if not all(w in data for w in key.split()):continue
   pairs=[(v[i],int(v[i+1])) for i in range(3,len(v),2) if v[i] in data]
   if not pairs:continue
   rows.append((support,key,types,pairs))
  for support,key,types,pairs in sorted(rows,key=lambda r:(-r[0],r[1]))[:cap]:
   k=domain+'|'+key
   fields=[k,str(support),str(types)]
   for w,n in pairs:fields.extend([w,str(n)])
   records[k]='\t'.join(fields).encode()
   rows_added+=1
 print('CONTEXT',domain,rows_added,flush=True)
add_contexts('modern','modern',modern)
add_contexts('torah','sacred',sacred)
blob=bytearray();offs=[0]
for _,v in sorted(records.items(),key=lambda kv:kv[0].encode()):blob+=v;offs.append(len(blob))
b=b'HXC2'+struct.pack('<I',len(records))+struct.pack('<'+'I'*len(offs),*offs)+blob
p=OUT/'he-context-expanded.contexts';p.write_bytes(b)
packs[p.name]={'rows':len(records),'bytes':len(b),'sha256':sha(p)}
# Full source audit with actual bytes and counts; no raw source text in runtime bundles.
receipt={'schema':'Niv completion expansion 1','base':{'modern':len(base_m),'sacred':len(base_s),'mixed':len(base_mix),'validity':2899079},'dicta':{'revision':dicta.parent.name,'attested_rows':rows,'normalized_all':len(all_att),'modern':len(modern_att),'sacred':len(sacred_att)},'latinime':len(android),'cc0_list':len(cc0),'corpora':{'modern':stats_m,'sacred':stats_s,'literary':stats_pby},'corpus_lock':json.loads((ROOT/'corpus-lock.json').read_text()),'statistics':{n:json.loads((ROOT/(n+'-counts.json')).read_text()) for n in ['modern','sacred','pby']},'packs':packs,'weights':{'modern':{'baseline':.50,'knesset':.30,'AOSP':.12,'Dicta-attestation':.05,'PBY':.02,'CC0':.01},'sacred':{'baseline':.42,'Sefaria':.53,'Dicta-attestation':.05},'mixed':{'baseline':.68,'expanded-modern':.23,'expanded-sacred':.09}},'scope':'Complete eligible unigram counting; deterministic 10% line holdout, quarter-sampled bounded context counts, never infer ngrams across line boundaries. Unverified strings excluded. No model training. Noncommercial Dicta data remains CC BY-NC 4.0; other source terms preserved.'}
(OUT/'he-completion-expansion-provenance.json').write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+'\n')
# Freeze independent reserved rows, do not inspect while calibrating.
for split in ['dev','test']:
 data={}
 for domain,n in [('modern','modern'),('torah','sacred')]:
  data[domain]=[l.rstrip('\n').split('\t') for l in (ROOT/(n+'.'+split+'.tsv')).open(encoding='utf8')]
  # Deduplicate exact case pairs.
  data[domain]=list(dict.fromkeys(tuple(x) for x in data[domain]))
 (OUT/(split+'.json')).write_text(json.dumps(data,ensure_ascii=False))
# Package new immutable source data and reproducible builder only, not all original books.
for name in ['corpus-lock.json','count_corpus.cpp','download.py','build_expansion.py']:
 (OUT/name).write_bytes((ROOT/name).read_bytes())
with tarfile.open(ROOT/'niv-completion-expansion-v1.tar.gz','w:gz',compresslevel=5) as t:
 for p in sorted(OUT.iterdir()):
  t.add(p,arcname=p.name,recursive=False)
print('PACK COMPLETE',json.dumps(packs,ensure_ascii=False),flush=True)
print('BUNDLE', (ROOT/'niv-completion-expansion-v1.tar.gz').stat().st_size, sha(ROOT/'niv-completion-expansion-v1.tar.gz'),flush=True)
