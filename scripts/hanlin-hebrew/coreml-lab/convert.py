"""Native model export. No downloaded Python modules are imported or executed.
The joint model's selected morphology and prefix heads use the equations from the pinned, inspected
source files, with each original tensor loaded by explicit name and exact shape.
"""
import argparse, json, hashlib, pathlib, time, os
import numpy as np
import torch
from torch import nn
from transformers import BertConfig, BertModel, BertForMaskedLM, BertTokenizerFast
from safetensors.torch import load_file
import coremltools as ct
from coremltools.optimize.coreml import OpLinearQuantizerConfig, OptimizationConfig, linear_quantize_weights
ROOT=pathlib.Path(__file__).parent
S=32
torch.set_num_threads(3)
torch.set_num_interop_threads(1)
p=argparse.ArgumentParser()
p.add_argument('kind',choices=['mlm','joint'])
a=p.parse_args();kind=a.kind
folder=ROOT/'models'/('dictabert-tiny' if kind=='mlm' else 'dictabert-tiny-joint')
out=ROOT/'converted-stable'/kind;out.mkdir(parents=True,exist_ok=False)
tok=BertTokenizerFast.from_pretrained(folder,local_files_only=True)
tok.truncation_side='left'
def stable_encoder(bert,input_ids,attention_mask):
 # Finite additive attention mask: -10000 is representable as FP16, and masked logits
 # still have zero softmax mass. Avoid casting the FP32 finfo.min constant to -infinity.
 embedding=bert.embeddings(input_ids=input_ids)
 extended=(1.0-attention_mask[:,None,None,:].to(embedding.dtype))*(-10000.0)
 return bert.encoder(embedding,attention_mask=extended,return_dict=False)[0]
class Masked(nn.Module):
 def __init__(self,model):super().__init__();self.bert=model.bert;self.cls=model.cls
 def forward(self,input_ids,attention_mask,mask_index):
  hidden=stable_encoder(self.bert,input_ids,attention_mask)
  return self.cls(hidden[0].index_select(0,mask_index))
MORPH_NAMES=['prefix_pos','pos','gender','number','person','tense','suffix_pos','suffix_gender','suffix_number','suffix_person','suffix_tense']
MORPH_WEIGHTS=['prefix_cls','pos_cls']+[f'features_cls.{i}' for i in range(4)]+['suffix_cls']+[f'suffix_features_cls.{i}' for i in range(4)]
MORPH_LABELS=[['SCONJ','DET','ADV','CCONJ','ADP','NUM'],['DET','NOUN','VERB','CCONJ','ADP','PRON','PUNCT','ADJ','ADV','SCONJ','NUM','PROPN','AUX','X','INTJ','SYM'],['none','Masc','Fem','Fem,Masc'],['none','Sing','Plur','Plur,Sing','Dual','Dual,Plur'],['none','1','2','3','1,2,3'],['none','Past','Fut','Pres','Imp'],['none','ADP_PRON','PRON'],['none','Masc','Fem','Fem,Masc'],['none','Sing','Plur','Plur,Sing','Dual','Dual,Plur'],['none','1','2','3','1,2,3'],['none','Past','Fut','Pres','Imp']]
PREFIX_CLASSES=[['לכש','כש','מש','בש','לש'],['מ'],['ש'],['ה'],['ו'],['כ'],['ל'],['ב']]
class Joint(nn.Module):
 def __init__(self,folder):
  super().__init__()
  cfg=BertConfig.from_json_file(str(folder/'config.json'));cfg._attn_implementation='eager'
  self.bert=BertModel(cfg,add_pooling_layer=False)
  w=load_file(str(folder/'model.safetensors'),device='cpu')
  used=set()
  bw={k[5:]:v for k,v in w.items() if k.startswith('bert.')};used.update('bert.'+k for k in bw)
  self.bert.load_state_dict(bw,strict=True)
  def linear(name):
   weight=w[name+'.weight'];bias=w[name+'.bias'];used.update([name+'.weight',name+'.bias'])
   module=nn.Linear(weight.shape[1],weight.shape[0]);module.load_state_dict({'weight':weight,'bias':bias},strict=True);return module
  self.morph=nn.ModuleList([linear('morph.'+n) for n in MORPH_WEIGHTS])
  assert [h.out_features for h in self.morph]==list(map(len,MORPH_LABELS))
  weights=w['prefix.prefix_class_embeddings.weight'];used.add('prefix.prefix_class_embeddings.weight')
  assert list(weights.shape)==[9,39]
  self.prefix_embed=nn.Embedding.from_pretrained(weights,freeze=True)
  self.prefix_transform=linear('prefix.transform')
  self.prefix_classifiers=nn.ModuleList([linear('prefix.classifiers.'+str(i)) for i in range(8)])
  assert all(k.startswith(('cls.','syntax.','classifier.')) for k in w if k not in used)
  (out/'tensor-receipt.json').write_text(json.dumps({'exactly_loaded':sorted(used),'intentionally_excluded':sorted(set(w)-used),'limitation':'Selected heads reproduced from reviewed equations; upstream Python prediction wrapper was not executed.'},indent=2))
 def forward(self,input_ids,attention_mask,prefix_options):
  hidden=stable_encoder(self.bert,input_ids,attention_mask)
  return self.heads(hidden,prefix_options)
 def heads(self,hidden,prefix_options):
  morph=torch.cat([h(hidden) for h in self.morph],dim=-1)
  emb=self.prefix_embed(prefix_options).reshape(1,S,312)
  h=torch.tanh(self.prefix_transform(torch.cat([hidden,emb],dim=-1)))
  prefix=torch.stack([f(h) for f in self.prefix_classifiers],dim=-2)
  return morph,prefix

def prefix_options(ids):
 # Upstream prefix candidate construction, as documented by BertForPrefixMarking.py.
 ts=tok.convert_ids_to_tokens(ids.tolist());m={w:i for i,g in enumerate(PREFIX_CLASSES) for w in g}
 seq=sorted(m,key=len,reverse=True);v=np.full((1,S,8),8,np.int32)
 for i,t in enumerate(ts):
  if len(t)<2 or t[0] not in m:continue
  j=i+1
  while j<len(ts) and ts[j].startswith('##'):t+=ts[j][2:];j+=1
  while t and t[0] in m:
   pre=next((p for p in seq if t.startswith(p)),None)
   if pre is None:break
   v[0,i,m[pre]]=m[pre]
   if len(pre)>1:v[0,i,m[pre[0]]]=m[pre[0]]
   t=t[len(pre):]
 return torch.from_numpy(v).long()

if kind=='mlm':
 source,info=BertForMaskedLM.from_pretrained(folder,local_files_only=True,use_safetensors=True,attn_implementation='eager',output_loading_info=True)
 assert not any(info[k] for k in ('missing_keys','unexpected_keys','mismatched_keys','error_msgs')),info
 model=Masked(source).eval()
else:model=Joint(folder).eval()
# Reproducible cases from the existing fixed held-out context pack. The source-model training membership is unknown.
cases_path=ROOT.parent/'evidence/niv-context-v3/reserved-confirm.json'
raw=json.loads(cases_path.read_text())
fixtures=[];outputs=[]
for domain,rows in sorted(raw.items()):
 selected=0
 for context,target in rows:
  text=context+'[MASK]' if kind=='mlm' else context+target
  inputs=tok(text,return_tensors='pt',padding='max_length',truncation=True,max_length=S)
  ids=inputs.input_ids;mask=inputs.attention_mask
  if kind=='mlm':
   positions=(ids[0]==tok.mask_token_id).nonzero().flatten()
   if len(positions)!=1:continue
   extra=positions.long()
   target_ids=tok(target,add_special_tokens=False).input_ids
   if len(target_ids)!=1 or target_ids[0] in tok.all_special_ids:continue
  else:extra=prefix_options(ids[0]);target_ids=[]
  fixtures.append({'domain':domain,'context':context,'target':target,'target_ids':target_ids,'input_ids':ids.numpy().astype(np.int32).tolist(),'attention_mask':mask.numpy().astype(np.int32).tolist(),'extra':extra.numpy().astype(np.int32).tolist()})
  with torch.inference_mode():
   y=model(ids,mask,extra)
   if kind=='mlm':
    # Confirm the wrapper returns the original full-model logits at the selected mask index.
    reference=source(input_ids=ids,attention_mask=mask).logits[0,extra[0]]
    torch.testing.assert_close(y[0],reference,atol=1e-4,rtol=1e-4)
    logits=y.detach().numpy().astype(np.float32)
    top=np.argsort(logits[0])[-10:][::-1]
    outputs.append({'top10':top.tolist(),'target_rank':int((logits[0]>logits[0,target_ids[0]]).sum()+1),'target_score':float(logits[0,target_ids[0]])})
   else:
    morph,prefix=y
    original_hidden=model.bert(input_ids=ids,attention_mask=mask,return_dict=False)[0]
    original_morph,original_prefix=model.heads(original_hidden,extra)
    torch.testing.assert_close(morph,original_morph,atol=1e-4,rtol=1e-4)
    torch.testing.assert_close(prefix,original_prefix,atol=1e-4,rtol=1e-4)
    outputs.append({'morph':morph.numpy().astype(np.float32).tolist(),'prefix':prefix.numpy().astype(np.float32).tolist()})
  selected+=1
  if selected==40:break
 assert selected==40,domain
print(kind,'REFERENCE',len(fixtures),flush=True)
(out/'fixtures.json').write_text(json.dumps(fixtures,ensure_ascii=False,separators=(',',':')))
(out/'reference.json').write_text(json.dumps(outputs,separators=(',',':')))
(out/'schema.json').write_text(json.dumps({'sequence':S,'kind':kind,'morph_names':MORPH_NAMES,'morph_labels':MORPH_LABELS,'prefix_classes':PREFIX_CLASSES,'special_tokens':{'cls':tok.cls_token_id,'sep':tok.sep_token_id,'mask':tok.mask_token_id,'pad':tok.pad_token_id,'unk':tok.unk_token_id}},ensure_ascii=False,indent=2))
f=fixtures[0];args=(torch.tensor(f['input_ids']).long(),torch.tensor(f['attention_mask']).long(),torch.tensor(f['extra']).long())
with torch.no_grad():
 traced=torch.jit.trace(model,args,strict=True,check_trace=True)
print('TRACE PASS',kind,flush=True)
extra_shape=(1,) if kind=='mlm' else (1,S,8)
extra_name='mask_index' if kind=='mlm' else 'prefix_options'
names=['logits'] if kind=='mlm' else ['morph_logits','prefix_logits']
converted=ct.convert(traced,convert_to='mlprogram',minimum_deployment_target=ct.target.iOS18,
 inputs=[ct.TensorType(name='input_ids',shape=(1,S),dtype=np.int32),ct.TensorType(name='attention_mask',shape=(1,S),dtype=np.int32),ct.TensorType(name=extra_name,shape=extra_shape,dtype=np.int32)],
 outputs=[ct.TensorType(name=n,dtype=np.float32) for n in names],
 compute_precision=ct.precision.FLOAT16,skip_model_load=True)
converted.author='DICTA: The Israel Center for Text Analysis; Core ML adaptation: Niv'
converted.license='CC BY 4.0; source model and revision recorded alongside package'
converted.short_description='DictaBERT Tiny '+('masked word scoring' if kind=='mlm' else 'selected original morphology and prefix weights')
converted.save(str(out/'fp16.mlpackage'))
def size(path):return sum(p.stat().st_size for p in path.rglob('*') if p.is_file())
print('FP16',kind,size(out/'fp16.mlpackage'),flush=True)
for bits in [8,4]:
 t=time.perf_counter()
 cfg=OptimizationConfig(global_config=OpLinearQuantizerConfig(mode='linear_symmetric',dtype='int'+str(bits),granularity='per_channel',weight_threshold=512))
 candidate=linear_quantize_weights(converted,config=cfg)
 candidate.save(str(out/('int'+str(bits)+'.mlpackage')))
 print('QUANTIZED',kind,bits,size(out/('int'+str(bits)+'.mlpackage')),round(time.perf_counter()-t,3),flush=True)
 del candidate
(out/'convert-success.json').write_text(json.dumps({'kind':kind,'formats':{n:size(out/(n+'.mlpackage')) for n in ['fp16','int8','int4']},'torch':torch.__version__,'coremltools':ct.__version__},indent=2))
