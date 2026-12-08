"""Deterministic, domain-separated, frequency-based context pack, HXC2.
Input corpora are the pinned, attributed public language sources of the existing pack.
No private text. Hash split before all counting, fixed train/dev/test.
"""
import argparse,bz2,collections,hashlib,heapq,json,pathlib,re,struct,random
p=argparse.ArgumentParser()
p.add_argument('--source',type=pathlib.Path,required=True)
p.add_argument('--out',type=pathlib.Path,required=True)
a=p.parse_args();ROOT=a.source;OUT=a.out
OUT.mkdir(parents=True,exist_ok=True)
REMOVE=dict.fromkeys([*range(0x591,0x5BE),0x5BF,0x5C1,0x5C2,0x5C4,0x5C5,0x5C7])
WORD=re.compile(r"[א-ת]+(?:[׳״'][א-ת]+)*[׳']?")
BOUNDARY=re.compile(r"[.!?׃;\n]+")
SOURCES={
 "modern":["tatoeba-heb-detailed.tsv.bz2"],
 "torah":["sefaria_cc0_lines_niqqud_he_v3.txt"],
 "aramaic":["sefaria_cc0_lines_plain_arc_v3.txt","sefaria_cc0_lines_niqqud_arc_v3.txt"]
}
LIMITS={1:24000,2:55000,3:30000}
def sequences(line):
 line=line.translate(REMOVE).replace("’","׳").replace("‘","׳")
 line=re.sub(r'(?<=[א-ת])"(?=[א-ת])','״',line)
 line=re.sub(r"(?<=[א-ת])'(?=[א-ת])",'׳',line)
 for part in BOUNDARY.split(line):
  words=WORD.findall(part)
  if 2<=len(words)<=150 and max(map(len,words))<=32:yield tuple(words)
def rows(name):
 f=bz2.open(ROOT/name,'rt',encoding='utf8') if name.endswith('.bz2') else open(ROOT/name,encoding='utf8')
 with f:
  for line in f:
   if name.endswith('.bz2'):
    v=line.rstrip('\n').split('\t')
    if len(v)<3 or v[1]!='heb':continue
    line=v[2]
   yield from sequences(line)
def digest(words):return hashlib.blake2b(' '.join(words).encode(),digest_size=12,person=b'niv-context-v3').digest()
def add_sample(res,row,rng,seen):
 seen+=1
 if len(res)<500:res.append(row)
 else:
  k=rng.randrange(seen)
  if k<len(res):res[k]=row
 return seen
records={};stats={};held={};dev={};hashes={}
for domain,names in SOURCES.items():
 counts={n:collections.Counter() for n in LIMITS}
 seen=set();trainlines=0;tokens=0;val=[];test=[];nv=nt=0
 rng=random.Random(1701)
 for name in names:
  hashes[name]=hashlib.sha256((ROOT/name).read_bytes()).hexdigest()
  for words in rows(name):
   h=digest(words)
   if h in seen:continue
   seen.add(h)
   k=int.from_bytes(h[:4],'little')%20
   if k in (0,1):
    # fixed one target per line (not final-word-only and no cherry picking)
    pos=1+int.from_bytes(h[4:8],'little')%(len(words)-1)
    case=[' '.join(words[:pos])+' ',words[pos]]
    if k==0:nv=add_sample(val,case,rng,nv)
    else:nt=add_sample(test,case,rng,nt)
    continue
   trainlines+=1;tokens+=len(words)
   w=('<s>',)+words
   for n in LIMITS:
    counts[n].update(zip(*(w[i:] for i in range(n+1))))
  print(domain,name,'train',trainlines,'tokens',tokens,flush=True)
 nrows={}
 for n,ng in counts.items():
  grouped=collections.defaultdict(collections.Counter)
  for gram,c in ng.items():
   # retain real singleton words in high-support rows, but not singleton-only contexts
   grouped[' '.join(gram[:-1])][gram[-1]]=c
  selected=heapq.nlargest(LIMITS[n],((k,c) for k,c in grouped.items() if sum(c.values())>=3),key=lambda x:(sum(x[1].values()),x[0]))
  for key,c in selected:
   top=sorted(c.items(),key=lambda z:(-z[1],z[0]))[:24]
   support=sum(c.values())
   fields=[domain+'|'+key,str(support),str(len(c))]
   for word,count in top:fields.extend([word,str(count)])
   records[fields[0]]='\t'.join(fields).encode()
  nrows[str(n)]=len(selected)
  del grouped,selected
 stats[domain]={'trainLines':trainlines,'tokens':tokens,'contextCounts':nrows,'devAvailable':nv,'testAvailable':nt}
 held[domain]=test;dev[domain]=val
 del counts,seen
 print(domain,stats[domain],flush=True)
# Store each domain's number of observed target words for normalized domain evidence.
for domain,stat in stats.items():
 key='@'+domain
 records[key]=(key+'\t'+str(stat['tokens'])+'\t1').encode()
offsets=[0];buf=bytearray()
for key,row in sorted(records.items(),key=lambda x:x[0].encode()):
 buf.extend(row);offsets.append(len(buf))
pack=b'HXC2'+struct.pack('<I',len(records))+struct.pack('<'+'I'*len(offsets),*offsets)+buf
(OUT/'he-context-v3.contexts').write_bytes(pack)
for name,data in [('dev',dev),('heldout',held)]:
 (OUT/(name+'.json')).write_text(json.dumps(data,ensure_ascii=False,separators=(',',':'))+'\n')
receipt={'schema':'HXC2','split':'blake2b normalized sentence, person niv-context-v3, mod20 0 dev/1 heldout, exact duplicates excluded per domain','domains':stats,'sources':hashes,'contexts':len(records)-3,'bytes':len(pack),'sha256':hashlib.sha256(pack).hexdigest(),'retainedPerContext':24,'limits':LIMITS,'limitation':'Old B9 resources and LSTM were trained with different splits; paired comparison is not a fully independent generalization estimate for B9 or LSTM.'}
(OUT/'he-context-v3-provenance.json').write_text(json.dumps(receipt,indent=2)+'\n')
print('PACK',json.dumps(receipt),flush=True)
