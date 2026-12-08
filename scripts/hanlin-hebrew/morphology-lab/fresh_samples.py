from pathlib import Path
import bz2, hashlib,json,random,re,sys
root=Path(sys.argv[1]); out=Path(sys.argv[2])
sources={'modern':['tatoeba-heb-detailed.tsv.bz2'],'torah':['sefaria_cc0_lines_niqqud_he_v3.txt'],'aramaic':['sefaria_cc0_lines_plain_arc_v3.txt','sefaria_cc0_lines_niqqud_arc_v3.txt']}
remove=dict.fromkeys([*range(0x591,0x5BE),0x5BF,0x5C1,0x5C2,0x5C4,0x5C5,0x5C7])
excluded=set()
for path in (root/'niv-context-v3').glob('*.json'):
 if path.name not in ['dev.json','heldout.json','reserved-confirm.json']:continue
 for rs in json.loads(path.read_text()).values():
  excluded.update(tuple(a) for a in rs)
result={}
for domain,files in sources.items():
 rng=random.Random(91603);seen=set();sample=[];n=0
 for name in files:
  f=bz2.open(root/name,'rt',encoding='utf8') if name.endswith('.bz2') else open(root/name,encoding='utf8')
  with f:
   for line in f:
    if name.endswith('.bz2'):
     row=line.rstrip('\n').split('\t')
     if len(row)<3 or row[1]!='heb':continue
     line=row[2]
    line=line.translate(remove).replace('’','׳').replace('‘','׳')
    line=re.sub(r'(?<=[א-ת])"(?=[א-ת])','״',line)
    line=re.sub(r"(?<=[א-ת])'(?=[א-ת])",'׳',line)
    for part in re.split(r'[.!?׃;\n]+',line):
     words=re.findall(r"[א-ת]+(?:[׳״'][א-ת]+)*[׳']?",part)
     if not 2<=len(words)<=150 or max(map(len,words))>32:continue
     h=hashlib.blake2b(' '.join(words).encode(),digest_size=12,person=b'niv-context-v3').digest()
     if int.from_bytes(h[:4],'little')%20!=1 or h in seen:continue
     seen.add(h)
     pos=1+int.from_bytes(h[4:8],'little')%(len(words)-1)
     case=(' '.join(words[:pos])+' ',words[pos])
     if case in excluded:continue
     n+=1
     if len(sample)<1000:sample.append(case)
     else:
      j=rng.randrange(n)
      if j<1000:sample[j]=case
 result[domain]=sample
 print(domain,'eligible',n,'sample',len(sample),flush=True)
 assert len(sample)==1000,domain
 assert not set(sample)&excluded
out.write_text(json.dumps(result,ensure_ascii=False,separators=(',',':'))+'\n')
print('fresh SHA256',hashlib.sha256(out.read_bytes()).hexdigest())
