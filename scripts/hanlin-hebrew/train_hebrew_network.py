"""Small word-level Hebrew/Aramaic next-word LSTM, compatible with upstream iikb HXN1.
No online inference, no private typing data. Fixed hash-based line split; held-out text does not enter training vocab.
"""
import bz2, collections, hashlib, json, math, pathlib, re, struct, time
import numpy as np
import torch
from torch import nn
ROOT=pathlib.Path(__file__).resolve().parents[1]
OUT=pathlib.Path(__file__).resolve().parent
torch.manual_seed(1729); torch.set_num_threads(3); torch.set_num_interop_threads(1)
rng=np.random.default_rng(1729)
START,UNK,NUM,COMMA=0,1,2,3
specials=['<s>','<unk>','<n>',',']
remove=dict.fromkeys([*range(0x591,0x5BE),0x5BF,0x5C1,0x5C2,0x5C4,0x5C5,0x5C7])
token=re.compile(r"[א-ת]+(?:[׳״'][א-ת]+)*[׳']?|[0-9]+|[,.!?׃]")
sources={
 'modern':['tatoeba-heb-detailed.tsv.bz2'],
 'torah':['sefaria_cc0_lines_niqqud_he_v3.txt'],
 'aramaic':['sefaria_cc0_lines_plain_arc_v3.txt','sefaria_cc0_lines_niqqud_arc_v3.txt']}
weights=[.45,.38,.17]
def lines(path):
 p=ROOT/path
 opener=bz2.open if path.endswith('.bz2') else open
 with opener(p,'rt',encoding='utf8') as f:
  for line in f:
   if path.endswith('.bz2'):
    v=line.rstrip('\n').split('\t')
    if len(v)<3 or v[1]!='heb':continue
    line=v[2]
   line=line.translate(remove).replace('’',"'").replace('‘',"'")
   line=re.sub(r'(?<=[א-ת])"(?=[א-ת])','״',line)
   ws=token.findall(line)
   if len(ws)<3 or len(ws)>100:continue
   ws=['<n>' if w.isdigit() else '<s>' if w in '.!?׃' else w for w in ws]
   if sum(w not in specials for w in ws)<3:continue
   yield tuple(['<s>']+ws)
# Deterministically limit training corpus to manageable balanced samples; use one digest per exact normalized line.
train={}; valid={}; test={}; seen=set(); counts=collections.Counter(); stats={}
for domain,paths in sources.items():
 rows=[]; val=[]; held=[]; n=0; take={'modern':180000,'torah':260000,'aramaic':65000}[domain]
 for path in paths:
  for row in lines(path):
   digest=hashlib.blake2b(' '.join(row).encode(),digest_size=12).digest()
   if digest in seen:continue
   seen.add(digest)
   k=int.from_bytes(digest[:4],'little')
   if k%20==0:
    if len(val)<6000:val.append(row)
   elif k%20==1:
    if len(held)<6000:held.append(row)
   elif len(rows)<take:
    # evenly sample Torah instead of just the first book
    if domain=='torah' and k%3:continue
    rows.append(row);counts.update(w for w in row if w not in specials)
 train[domain]=rows;valid[domain]=val;test[domain]=held;stats[domain]={'trainLines':len(rows),'devLines':len(val),'heldOutLines':len(held)}
 print(domain,stats[domain],flush=True)
vocab=specials+[w for w,_ in counts.most_common(8000-len(specials))]
ids={w:i for i,w in enumerate(vocab)}
V=len(vocab);WIDTH=48;HIDDEN=112;WINDOW=16;BATCH=24;STEPS=5400
def encode(rows):
 return np.array([ids.get(w,UNK) for row in rows for w in row],dtype=np.int32)
training=[encode(train[d]) for d in sources];validation=[encode(valid[d]) for d in sources]
testing=[encode(test[d]) for d in sources]
del train,valid,test,seen
def batch(arrs,n,weighted=True):
 d=rng.choice(3,n,p=weights if weighted else None)
 rows=[]
 for x in d:
  a=arrs[x];s=rng.integers(0,len(a)-WINDOW-1);rows.append(a[s:s+WINDOW+1])
 v=torch.from_numpy(np.stack(rows).astype(np.int64))
 return v[:,:-1],v[:,1:]
class Model(nn.Module):
 def __init__(self):
  super().__init__();self.emb=nn.Embedding(V,WIDTH);self.lstm=nn.LSTM(WIDTH,HIDDEN,batch_first=True);self.proj=nn.Linear(HIDDEN,WIDTH);self.bias=nn.Parameter(torch.zeros(V))
 def forward(self,x):return self.proj(self.lstm(self.emb(x))[0]) @ self.emb.weight.T + self.bias
model=Model();opt=torch.optim.AdamW(model.parameters(),lr=.003);loss=nn.CrossEntropyLoss()
# Fixed evaluation set independent of training sampling and vocabulary construction.
eval_rng=np.random.default_rng(963)
ev=[]
for domain,a in zip(sources,validation):
 starts=eval_rng.integers(0,len(a)-WINDOW-1,192)
 v=torch.from_numpy(np.stack([a[s:s+WINDOW+1] for s in starts]).astype(np.int64));ev.append((domain,v[:,:-1],v[:,1:]))
# Unigram baseline on exactly the same known-word targets; excludes special tokens from predictions.
freq=torch.tensor([max(1,counts.get(w,1)) for w in vocab],dtype=torch.float32);freq[:4]=0
base3=freq.topk(3).indices
def evaluate(dataset):
 model.eval();result={}
 with torch.no_grad():
  for domain,x,y in dataset:
   matches=0;total=0;um=0;ce=0.;alln=0
   for i in range(0,len(x),24):
    yy=y[i:i+24];scores=model(x[i:i+24]);ce+=loss(scores.reshape(-1,V),yy.reshape(-1)).item()*yy.numel();alln+=yy.numel()
    scores[:,:,:4]=-torch.inf;top=scores.topk(3).indices;mask=yy>=4
    total+=int(mask.sum());matches+=int(((top==yy.unsqueeze(-1)).any(-1)&mask).sum());um+=int(((yy.unsqueeze(-1)==base3).any(-1)&mask).sum())
   result[domain]={'knownTargets':total,'knownTop3':matches/max(total,1),'unigramTop3':um/max(total,1),'perplexityIncludingUnknown':math.exp(ce/max(alln,1))}
 model.train();return result
t0=time.time()
best=-1; saved=None
print('Initial dev',evaluate(ev),flush=True)
for step in range(1,STEPS+1):
 x,y=batch(training,BATCH);z=model(x);err=loss(z.reshape(-1,V),y.reshape(-1))
 opt.zero_grad();err.backward();nn.utils.clip_grad_norm_(model.parameters(),1.0);opt.step()
 if step%200==0 or step==STEPS:print('step',step,'loss',round(err.item(),3),'sec',round(time.time()-t0,1),flush=True)
 if step%900==0 or step==STEPS:
  dev=evaluate(ev); score=sum(dev[d]['knownTop3'] for d in sources)/3
  print('Dev',step,round(score,4),json.dumps(dev),flush=True)
  if score>best:best=score;saved={k:v.detach().clone() for k,v in model.state_dict().items()}
model.load_state_dict(saved)
final=[]
for domain,a in zip(sources,testing):
 starts=eval_rng.integers(0,len(a)-WINDOW-1,256)
 v=torch.from_numpy(np.stack([a[s:s+WINDOW+1] for s in starts]).astype(np.int64));final.append((domain,v[:,:-1],v[:,1:]))
result=evaluate(final)
print('Held-out',json.dumps(result),flush=True)
weighted=sum(result[d]['knownTop3']*w for d,w in zip(sources,weights));baseline=sum(result[d]['unigramTop3']*w for d,w in zip(sources,weights))
gate=weighted>baseline+.015 and all(result[d]['knownTop3']>result[d]['unigramTop3'] for d in sources)
receipt={'schema':'hanlin-hebrew-neural-2','training':stats,'architecture':{'vocab':V,'width':WIDTH,'hidden':HIDDEN,'steps':STEPS},'heldOut':result,'weightedTop3':weighted,'weightedUnigramTop3':baseline,'gateVsUnigram':gate,'limitation':'Comparison to unigram only; no claim of superiority to Apple or full corpus model. Held-out exact normalized line split, not document-disjoint.'}
(OUT/'he-neural-metrics.json').write_text(json.dumps(receipt,indent=2)+'\n')
if not gate:raise SystemExit('REJECTED_NEURAL_QUALITY_GATE')
state=model.state_dict()
parts=[np.array([WIDTH,HIDDEN],dtype=np.float32),state['emb.weight'],state['lstm.weight_ih_l0'],state['lstm.weight_hh_l0'],state['lstm.bias_ih_l0']+state['lstm.bias_hh_l0'],state['proj.weight'],state['proj.bias'],state['bias']]
(OUT/'vocab.txt').write_text('\n'.join(vocab)+'\n')
with (OUT/'weights.f32').open('wb') as f:
 for part in parts:f.write(np.asarray(part,dtype='<f4').tobytes())
print('NEURAL_EXPORT_PASS',receipt,flush=True)
