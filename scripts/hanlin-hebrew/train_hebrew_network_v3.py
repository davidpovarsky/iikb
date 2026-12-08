"""Expanded 16000-word Hebrew/Aramaic LSTM, warm started from the accepted V2 model, iikb HXN1.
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
old_vocab=(ROOT/'neural-v2/vocab.txt').read_text().splitlines()
assert len(old_vocab)==8000 and old_vocab[:4]==specials
old_set=set(old_vocab)
vocab=old_vocab+[w for w,_ in counts.most_common() if w not in old_set][:8000]
assert len(vocab)==16000
ids={w:i for i,w in enumerate(vocab)}
V=len(vocab);WIDTH=48;HIDDEN=112;WINDOW=16;BATCH=24;STEPS=3600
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
 def __init__(self,v):
  super().__init__();self.emb=nn.Embedding(v,WIDTH);self.lstm=nn.LSTM(WIDTH,HIDDEN,batch_first=True);self.proj=nn.Linear(HIDDEN,WIDTH);self.bias=nn.Parameter(torch.zeros(v))
 def forward(self,x):return self.proj(self.lstm(self.emb(x))[0]) @ self.emb.weight.T + self.bias
old=Model(len(old_vocab));model=Model(V)
raw=np.fromfile(ROOT/'neural-v2/weights.f32',dtype='<f4')
assert tuple(raw[:2])==(WIDTH,HIDDEN)
at=2
def take(shape):
 global at
 n=math.prod(shape);x=torch.from_numpy(raw[at:at+n].copy().reshape(shape));at+=n
 return x
with torch.no_grad():
 old.emb.weight.copy_(take((len(old_vocab),WIDTH)))
 old.lstm.weight_ih_l0.copy_(take((4*HIDDEN,WIDTH)))
 old.lstm.weight_hh_l0.copy_(take((4*HIDDEN,HIDDEN)))
 old.lstm.bias_ih_l0.copy_(take((4*HIDDEN,)))
 old.lstm.bias_hh_l0.zero_()
 old.proj.weight.copy_(take((WIDTH,HIDDEN)))
 old.proj.bias.copy_(take((WIDTH,)))
 old.bias.copy_(take((len(old_vocab),)))
 assert at==len(raw)
 model.lstm.load_state_dict(old.lstm.state_dict())
 model.proj.load_state_dict(old.proj.state_dict())
 model.emb.weight[:len(old_vocab)].copy_(old.emb.weight)
 model.bias[:len(old_vocab)].copy_(old.bias)
 model.emb.weight[len(old_vocab):].normal_(0,0.2)
 model.bias[len(old_vocab):].fill_(float(old.bias.min())-1.0)
opt=torch.optim.AdamW(model.parameters(),lr=.0015);loss=nn.CrossEntropyLoss()
# Fixed evaluation set independent of training sampling and vocabulary construction.
eval_rng=np.random.default_rng(963)
ev=[]
for domain,a in zip(sources,validation):
 starts=eval_rng.integers(0,len(a)-WINDOW-1,192)
 v=torch.from_numpy(np.stack([a[s:s+WINDOW+1] for s in starts]).astype(np.int64));ev.append((domain,v[:,:-1],v[:,1:]))
# Unigram baseline on exactly the same known-word targets; excludes special tokens from predictions.
freq=torch.tensor([max(1,counts.get(w,1)) for w in vocab],dtype=torch.float32);freq[:4]=0
base3=freq.topk(3).indices
def evaluate(dataset,net=model):
 net.eval();result={}
 with torch.no_grad():
  for domain,x,y in dataset:
   hits=0;total=0;known=0
   for i in range(0,len(x),24):
    yy=y[i:i+24];xx=x[i:i+24]
    if net is old:xx=torch.where(xx<len(old_vocab),xx,UNK)
    scores=net(xx);scores[:,:,:4]=-torch.inf;top=scores.topk(3).indices;mask=yy>=4
    total+=int(mask.sum())
    known+=int((mask & (yy<net.emb.num_embeddings)).sum())
    hits+=int(((top==yy.unsqueeze(-1)).any(-1)&mask).sum())
   result[domain]={'targets':total,'coveredTargets':known,'top3Hits':hits,'top3':hits/max(total,1)}
 net.train();return result
def weighted(result):return sum(result[d]['top3']*w for d,w in zip(sources,weights))
t0=time.time()
best=-1; saved=None
baselineDev=evaluate(ev,old)
print('Baseline dev',baselineDev,flush=True)
print('Initial dev',evaluate(ev),flush=True)
for step in range(1,STEPS+1):
 x,y=batch(training,BATCH);z=model(x);err=loss(z.reshape(-1,V),y.reshape(-1))
 opt.zero_grad();err.backward();nn.utils.clip_grad_norm_(model.parameters(),1.0);opt.step()
 if step%200==0 or step==STEPS:print('step',step,'loss',round(err.item(),3),'sec',round(time.time()-t0,1),flush=True)
 if step%900==0 or step==STEPS:
  dev=evaluate(ev); score=weighted(dev)
  print('Dev',step,round(score,4),json.dumps(dev),flush=True)
  if score>best:best=score;saved={k:v.detach().clone() for k,v in model.state_dict().items()}
model.load_state_dict(saved)
final=[]
for domain,a in zip(sources,testing):
 starts=eval_rng.integers(0,len(a)-WINDOW-1,256)
 v=torch.from_numpy(np.stack([a[s:s+WINDOW+1] for s in starts]).astype(np.int64));final.append((domain,v[:,:-1],v[:,1:]))
chosenDev=evaluate(ev);baseline=evaluate(final,old);result=evaluate(final)
gate=weighted(chosenDev)>weighted(baselineDev)+0.003 and weighted(result)>weighted(baseline) and all(result[d]['top3']>=baseline[d]['top3']-0.02 for d in sources)
receipt={'schema':'hanlin-hebrew-neural-3','training':stats,'architecture':{'vocab':V,'width':WIDTH,'hidden':HIDDEN,'steps':STEPS},'baselineDev':baselineDev,'chosenDev':chosenDev,'baselineHeldOut':baseline,'heldOut':result,'baselineWeightedTop3':weighted(baseline),'weightedTop3':weighted(result),'gate':gate,'limitation':'Warm start from V2; same exact normalized line hash split, not document-disjoint. Target denominator is the same for both models, excluding specials and targets outside V3 vocabulary.'}
print('Candidate comparison',json.dumps(receipt),flush=True)
(OUT/'he-neural-metrics.json').write_text(json.dumps(receipt,indent=2)+'\n')
if not gate:raise SystemExit('REJECTED_NEURAL_QUALITY_GATE')
state=model.state_dict()
parts=[np.array([WIDTH,HIDDEN],dtype=np.float32),state['emb.weight'],state['lstm.weight_ih_l0'],state['lstm.weight_hh_l0'],state['lstm.bias_ih_l0']+state['lstm.bias_hh_l0'],state['proj.weight'],state['proj.bias'],state['bias']]
(OUT/'vocab.txt').write_text('\n'.join(vocab)+'\n')
with (OUT/'weights.f32').open('wb') as f:
 for part in parts:f.write(np.asarray(part,dtype='<f4').tobytes())
print('NEURAL_EXPORT_PASS',receipt,flush=True)
