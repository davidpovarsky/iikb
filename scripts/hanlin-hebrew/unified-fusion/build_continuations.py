"""Extract bounded continuation proposals from the exact trained KenLM ARPA.
No new training. Rank by model conditional log probability. Retain every
available context of 1-4 words; cap each row to 12 eligible continuations.
HXC1 format, sorted UTF-8 keys, mmap-friendly.
"""
import sys,struct,pathlib,collections,json,hashlib,math,re
src,dst=map(pathlib.Path,sys.argv[1:3])
assert not dst.exists()
n=0; groups=collections.defaultdict(list); counts=collections.Counter()
isword=lambda w: bool(re.fullmatch(r"[א-ת׳״]{1,48}",w))
for l in src.open(encoding='utf8'):
    l=l.rstrip('\n')
    if l.startswith('\\'):
        m=re.fullmatch(r'\\([1-5])-grams:',l)
        n=int(m.group(1)) if m else 0
        continue
    if n<2 or not l:continue
    parts=l.split('\t')
    if len(parts)<2: continue
    p=float(parts[0]); words=parts[1].split()
    if len(words)!=n or not math.isfinite(p):continue
    if not isword(words[-1]) or not all(w=='<s>' or isword(w) for w in words[:-1]):continue
    key=' '.join(words[:-1])
    groups[key].append((p,words[-1]))
    counts[n]+=1
assert 0<len(groups)<=1_000_000
blob=bytearray(); offsets=[0]
for k,values in sorted(groups.items(),key=lambda x:x[0].encode()):
    tops=sorted(values,key=lambda x:(-x[0],x[1]))[:12]
    blob+=('\t'.join([k]+[w for p,w in tops])).encode()
    offsets.append(len(blob))
with dst.open('xb') as f:
    f.write(b'HXC1'+struct.pack('<I',len(groups)))
    f.write(struct.pack('<'+'I'*len(offsets),*offsets))
    f.write(blob)
print(json.dumps({'source':src.name,'source_sha256':hashlib.sha256(src.read_bytes()).hexdigest(),'contexts':len(groups),'eligible_ngrams':dict(counts),'bytes':dst.stat().st_size,'sha256':hashlib.sha256(dst.read_bytes()).hexdigest(),'top_per_context':12},ensure_ascii=False))
