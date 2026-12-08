"""Compile existing corpus counts into domain HXL2 tries; no neural training.
Same normalized sentence split as pinned HXC2 v3, excluding dev/heldout.
"""
from pathlib import Path
import collections,struct,math,bz2,hashlib,re,json,sys,heapq
ROOT=Path(sys.argv[1]);OUT=Path(sys.argv[2])
sources={"modern":["tatoeba-heb-detailed.tsv.bz2"],"torah":["sefaria_cc0_lines_niqqud_he_v3.txt"],"aramaic":["sefaria_cc0_lines_plain_arc_v3.txt","sefaria_cc0_lines_niqqud_arc_v3.txt"]}
REMOVE=dict.fromkeys([*range(0x591,0x5BE),0x5BF,0x5C1,0x5C2,0x5C4,0x5C5,0x5C7])
WORD=re.compile(r"[א-ת]+(?:[׳״'][א-ת]+)*[׳']?")
BOUNDARY=re.compile(r"[.!?׃;\n]+")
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
counts={};stats={};extra={}
for domain,names in sources.items():
 c=collections.Counter();ng=collections.Counter();seen=set();lines=0
 for name in names:
  for words in rows(name):
   h=hashlib.blake2b(' '.join(words).encode(),digest_size=12,person=b'niv-context-v3').digest()
   if h in seen:continue
   seen.add(h)
   if int.from_bytes(h[:4],'little')%20 in (0,1):continue
   c.update(words);lines+=1
   w=('<s>',)+words
   ng.update(zip(*(w[i:] for i in range(5))))
 counts[domain]=c;stats[domain]={'trainLines':lines,'tokens':sum(c.values()),'types':len(c),'sourceSHA256':{n:hashlib.sha256((ROOT/n).read_bytes()).hexdigest() for n in names}}
 grouped=collections.defaultdict(collections.Counter)
 for gram,count in ng.items():
  grouped[' '.join(gram[:-1])][gram[-1]]=count
 chosen=heapq.nlargest(25000,((k,v) for k,v in grouped.items() if sum(v.values())>=3),key=lambda z:(sum(z[1].values()),z[0]))
 for k,v in chosen:
  fields=[domain+'|'+k,str(sum(v.values())),str(len(v))]
  for word,n in sorted(v.items(),key=lambda z:(-z[1],z[0]))[:24]:fields.extend([word,str(n)])
  extra[fields[0]]='\t'.join(fields).encode()
 stats[domain]['fourWordContexts']=len(chosen)
 print(domain,stats[domain],flush=True)
 del ng,grouped,chosen,seen
def pack(name,weights):
 # Full observed word frequencies, normalized per source domain.
 freq=collections.Counter()
 for domain,weight in weights.items():
  total=sum(counts[domain].values())
  for word,count in counts[domain].items():freq[word]+=weight*count/total
 # Swift HXL2 byte format, no unsupported marks or casing.
 letters=sorted(set(''.join(freq)))
 assert len(letters)<255
 ids={c:i for i,c in enumerate(letters)}
 # nodes [children, probability, mass]
 nodes=[[{},0.,0.]]
 for word,prob in sorted(freq.items()):
  at=0;nodes[at][2]+=prob
  for ch in word:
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
  _,prob,mass=nodes[ni]
  b+=struct.pack('<BBBBI',letter,q(prob),q(mass),int(last),children[i])
 dst=OUT/name;dst.write_bytes(b)
 return {'words':len(freq),'nodes':len(nodes),'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'weights':weights}
result={'schema':'Niv domain HXL2 and optional 5-gram HXC2 supplement','sources':stats,'packs':{}}
result['packs']['he-modern.lexicon']=pack('he-modern.lexicon',{'modern':1})
result['packs']['he-sacred.lexicon']=pack('he-sacred.lexicon',{'torah':.75,'aramaic':.25})
# Keep original HXC2 verbatim records, append distinct four-word contexts as experimental pack.
src=ROOT/'niv-context-v3/he-context-v3.contexts';raw=src.read_bytes();assert raw[:4]==b'HXC2'
n=struct.unpack_from('<I',raw,4)[0];offs=struct.unpack_from('<'+'I'*(n+1),raw,8);base=8+4*(n+1)
records={raw[base+offs[i]:base+offs[i+1]].split(b'\t',1)[0].decode():raw[base+offs[i]:base+offs[i+1]] for i in range(n)}
assert not records.keys()&extra.keys()
records.update(extra)
b=bytearray();offsets=[0]
for _,row in sorted(records.items(),key=lambda kv:kv[0].encode()):b+=row;offsets.append(len(b))
full=b'HXC2'+struct.pack('<I',len(records))+struct.pack('<'+'I'*len(offsets),*offsets)+b
(OUT/'he-context-v4.contexts').write_bytes(full)
result['packs']['he-context-v4.contexts']={'rows':len(records),'newContexts':len(extra),'bytes':len(full),'sha256':hashlib.sha256(full).hexdigest(),'baselineSHA256':hashlib.sha256(raw).hexdigest()}
(OUT/'domain-pack-receipt.json').write_text(json.dumps(result,ensure_ascii=False,indent=2))
print(json.dumps(result,ensure_ascii=False,indent=2),flush=True)
