import json,pathlib,sys,numpy as np
root=pathlib.Path(__file__).parent
results=root/(sys.argv[1] if len(sys.argv)>1 else 'results-stable')
summary={}
for kind in ['mlm','joint']:
 p=root/'converted-stable'/kind
 fixtures=json.loads((p/'fixtures.json').read_text());ref=json.loads((p/'reference.json').read_text())
 schema=json.loads((p/'schema.json').read_text())
 summary[kind]={}
 for fmt in ['fp16','int8','int4']:
  for compute in ['cpu','all']:
   path=results/f'{kind}-{fmt}-{compute}.jsonl';met=results/f'{kind}-{fmt}-{compute}-metrics.json'
   if not path.exists() or not met.exists():continue
   rows=[json.loads(line) for line in path.read_text().splitlines()]
   assert len(rows)==len(ref)==120 and [x['index'] for x in rows]==list(range(120))
   out={'bytes':json.loads((p/'convert-success.json').read_text())['formats'][fmt],**json.loads(met.read_text())}
   if kind=='mlm':
    out.update({'top1_agreement':sum(a['top10'][0]==b['top10'][0] for a,b in zip(rows,ref))/len(rows),
      'top10_overlap':sum(len(set(a['top10'])&set(b['top10']))/10 for a,b in zip(rows,ref))/len(rows),
      'ref_top1_hits':sum(a['target_rank']==1 for a in ref),'ref_top3_hits':sum(a['target_rank']<=3 for a in ref),
      'target_top1_hits':sum(a['target_rank']==1 for a in rows),'target_top3_hits':sum(a['target_rank']<=3 for a in rows),
      'target_score_mae':float(np.mean([abs(a['target_score']-b['target_score']) for a,b in zip(rows,ref)]))})
    domains={}
    for domain in ['modern','torah','aramaic']:
     i=[i for i,f in enumerate(fixtures) if f['domain']==domain]
     domains[domain]={'n':len(i),'ref_top3':sum(ref[j]['target_rank']<=3 for j in i),'model_top3':sum(rows[j]['target_rank']<=3 for j in i),'top1_agreement':sum(rows[j]['top10'][0]==ref[j]['top10'][0] for j in i)/len(i)}
    out['domains']=domains
   else:
    ma=[];mr=[];pa=[];pr=[]
    for a,b,f in zip(rows,ref,fixtures):
     mask=(np.array(f['attention_mask'])[0]==1)&~np.isin(np.array(f['input_ids'])[0],[1,2,3])
     ma.append(np.array(a['morph']).reshape(32,65)[mask]);mr.append(np.array(b['morph']).reshape(32,65)[mask])
     pa.append(np.array(a['prefix']).reshape(32,8,2)[mask]);pr.append(np.array(b['prefix']).reshape(32,8,2)[mask])
    ma,mr,pa,pr=map(np.concatenate,[ma,mr,pa,pr])
    out['token_count']=len(ma)
    off=0;accs={}
    for n,labels in zip(schema['morph_names'],schema['morph_labels']):
     end=off+len(labels);a,b=ma[:,off:end],mr[:,off:end]
     accs[n]=float(np.mean((a>0)==(b>0))) if n=='prefix_pos' else float(np.mean(a.argmax(axis=-1)==b.argmax(axis=-1)))
     off=end
    out.update({'morph_agreement':accs,'morph_mean_agreement':float(np.mean(list(accs.values()))),'prefix_agreement':float(np.mean(pa.argmax(axis=-1)==pr.argmax(axis=-1))),
                'morph_logit_mae':float(np.mean(abs(ma-mr))),'prefix_logit_mae':float(np.mean(abs(pa-pr)))})
   summary[kind][fmt+'-'+compute]=out
(results/'summary.json').write_text(json.dumps(summary,indent=2)+'\n')
for k,d in summary.items():
 for fmt,x in d.items():
  keep=['bytes','cases','p50_ms','p95_ms','first_ms','load_ms','sampled_peak_footprint_bytes','peak_rss_bytes','top1_agreement','top10_overlap','ref_top3_hits','target_top3_hits','morph_mean_agreement','prefix_agreement','token_count']
  print(k,fmt,{a:round(x[a],4) if isinstance(x[a],float) else x[a] for a in keep if a in x})
