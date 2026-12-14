import pathlib,json,hashlib,collections,sys
assert len(sys.argv)==2,"usage: aggregate.py <owned-work-directory>"
base=pathlib.Path(sys.argv[1]);raw=base/"native-results/evidence"
features=["full","without_kenlm","primary_corpus","combined_corpus","additional_corpus","lexical","neural","prior","kenlm_lift"]
positive={"primary_corpus","combined_corpus","additional_corpus","kenlm_lift"}
out={"schema":"niv-cold-signal-summary/1","source":"3036aa74483adf737616af798447888725c531c3","binary_sha256":"f4b61476988821a78ad920bd0a190ee51b5430d95fc6dad7866f60a82821227e","original_models_only":True,"pure_signal_policy":"For corpus masses and KenLM lift, zero/nonpositive signal entries do not count as predictions; no empty signal alphabetic ties.","rows":{}}
for dataset in ["legacy117","public500","hebdb500"]:
 p=raw/(dataset+"-original.json");assert hashlib.sha256(p.read_bytes()).hexdigest()=={'legacy117': '31649af11a48c0430f0c4cc81ce5d26c2f3b58902dc9095bd24f3457b08c7cd4', 'public500': '6d506a43f24c3802b664901bdff3443d6dd25f250253bb8f275ac7005ed7776d', 'hebdb500': '1e5761261fe2b537cb0af82c9fb7996e6c35c3d8453bf6749ce5991618a8094f'}[dataset],dataset
 data=json.loads(p.read_text());cols=data["candidate_columns"]
 groups=collections.defaultdict(list)
 for r in data["rows"]:groups[r["domain"]+"/"+r["mode"]].append(r)
 for name,rows in groups.items():
  stats={"cases":len(rows),"pool":0,"actual_cold3":0,"max_reconstruction_error":0,"signals":{f:{"cold3":0,"wins_vs_actual":0,"losses_vs_actual":0,"cases_with_positive_signal":0,"target_positive":0} for f in features},"fusion":{"helps_vs_full":0,"harms_vs_full":0},"pooled_below3":0,"pooled_below3_sources":{},"pooled_below3_signals":{},"pooled_below3_rank_bins":{},"candidate_lift_saturated":0,"candidate_lift_positive":0,"candidate_count":0,"target_lift_positive":0,"target_lift_saturated":0,"target_corpus_layer_orders":{}}
  for r in rows:
   candidates=[dict(zip(cols,x)) for x in r["candidate_feature_rows"]];target=r["target"];actual=target in r["actual"][:3];pool=bool(r["target_in_pool"]);ts=next((x for x in candidates if x["word"]==target),None)
   stats["actual_cold3"]+=actual;stats["pool"]+=pool;stats["candidate_count"]+=len(candidates)
   stats["max_reconstruction_error"]=max(stats["max_reconstruction_error"],r["maximum_score_reconstruction_error"])
   stats["candidate_lift_saturated"]+=sum(x["kenlm_lift"]==6 for x in candidates)
   stats["candidate_lift_positive"]+=sum(x["kenlm_lift"]>0 for x in candidates)
   if ts:
    stats["target_lift_positive"]+=ts["kenlm_lift"]>0;stats["target_lift_saturated"]+=ts["kenlm_lift"]==6
   full=0<r["target_ranks"]["full"]<=3
   stats["fusion"]["helps_vs_full"]+=actual and not full;stats["fusion"]["harms_vs_full"]+=full and not actual
   for f in features:
    ordered=sorted((x for x in candidates if f not in positive or x[f]>0),key=lambda x:(-x[f],x["word"]))
    hit=any(x["word"]==target for x in ordered[:3]);s=stats["signals"][f];s["cold3"]+=hit;s["wins_vs_actual"]+=hit and not actual;s["losses_vs_actual"]+=actual and not hit;s["cases_with_positive_signal"]+=any(x[f]>0 for x in candidates);s["target_positive"]+=bool(ts and ts[f]>0)
   if pool and not actual:
    stats["pooled_below3"]+=1
    for s in r["target_sources"]:stats["pooled_below3_sources"][s]=stats["pooled_below3_sources"].get(s,0)+1
    for f in features[2:]:
     if ts[f]>0:stats["pooled_below3_signals"][f]=stats["pooled_below3_signals"].get(f,0)+1
    rank=r["target_ranks"]["full"];bin="1-3" if rank<=3 else "4-6" if rank<=6 else "7-12" if rank<=12 else "13+"
    stats["pooled_below3_rank_bins"][bin]=stats["pooled_below3_rank_bins"].get(bin,0)+1
    for l in r["layers"]:
     for key in ["primary_target","additional_target"]:
      if l[key]>0:
       label=key+":"+str(l["order"]);stats["target_corpus_layer_orders"][label]=stats["target_corpus_layer_orders"].get(label,0)+1
  out["rows"][dataset+"/"+name]=stats
 out.setdefault("inputs",{})[dataset]={"raw_sha256":hashlib.sha256(p.read_bytes()).hexdigest(),"raw_bytes":p.stat().st_size,"rows":len(data["rows"])}
(base/"signal-summary.json").write_text(json.dumps(out,indent=2,sort_keys=True)+"\n")
print(json.dumps(out))
