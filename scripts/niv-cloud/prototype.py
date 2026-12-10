"""Niv isolated inference prototype. No production exposure. Only loopback."""
import json, math, os, pathlib, re, threading, time, unicodedata
from http.server import BaseHTTPRequestHandler, HTTPServer
from tokenizers import Tokenizer
import numpy as np
import onnxruntime as ort

class Predictor:
    def __init__(self,model):
        self.model=pathlib.Path(model)
        self.tokenizer=Tokenizer.from_file(str(self.model/"tokenizer.json"))
        self.mask_id=self.tokenizer.token_to_id("[MASK]")
        assert self.mask_id is not None
        opt=ort.SessionOptions()
        opt.intra_op_num_threads=1
        opt.inter_op_num_threads=1
        opt.execution_mode=ort.ExecutionMode.ORT_SEQUENTIAL
        self.session=ort.InferenceSession(str(self.model/"mask-decoder-separated-int8.onnx"),sess_options=opt,providers=["CPUExecutionProvider"])
        self.words={}
        for t,i in self.tokenizer.get_vocab().items():
            w=normalize(t)
            if re.fullmatch("[א-ת]+",w) and not t.startswith("##"): self.words.setdefault(w,[]).append(i)
        self.word_list=list(sorted(self.words))
        self.ids=np.array([i for w in self.word_list for i in self.words[w]],dtype=np.int64)
        self.word_by_id=[w for w in self.word_list for i in self.words[w]]
        self.all=np.arange(len(self.ids))
        p={}
        for i,w in enumerate(self.word_by_id):
            for k in range(1,min(3,len(w))+1):p.setdefault(w[:k],[]).append(i)
        self.prefixes={k:np.array(v,dtype=np.int64) for k,v in p.items()}
    def logits(self,ctx):
        ids=self.tokenizer.encode(ctx.strip()+" [MASK]").ids
        if len(ids)>64:ids=ids[:1]+ids[-63:]
        if ids.count(self.mask_id)!=1:raise ValueError("invalid mask count")
        a=np.array([ids],dtype=np.int64)
        out=self.session.run(None,{"input_ids":a,"attention_mask":np.ones_like(a),"position":np.array([ids.index(self.mask_id)],dtype=np.int64)})[0][0]
        if not np.isfinite(out).all():raise RuntimeError("nonfinite")
        return out
    def predict(self,request):
        if not isinstance(request,dict) or set(request)-{"context","prefix","mode","candidates"}:raise ValueError("invalid fields")
        ctx=request.get("context","")
        prefix=request.get("prefix","")
        mode=request.get("mode","modern")
        if not isinstance(ctx,str) or len(ctx)>512 or "[" in ctx or "]" in ctx:raise ValueError("invalid context")
        if not isinstance(prefix,str) or len(prefix)>32 or not re.fullmatch("[א-ת]*",prefix):raise ValueError("invalid prefix")
        if mode not in ("modern","mixed","sacred"):raise ValueError("invalid mode")
        cand=request.get("candidates")
        if cand is not None and (not isinstance(cand,list) or len(cand)>32 or any(not isinstance(w,str) or len(w)>32 or not re.fullmatch("[א-ת]+",w) for w in cand)):raise ValueError("invalid candidates")
        # The modern model must not affect sacred or mixed mode until a separate quality gate passes.
        if mode!="modern":return {"model":self.model.name,"eligible":False,"suggestions":[]}
        scores=self.logits(ctx)
        if cand is not None:
            # Rank ONLY local, validated candidates. OOV words receive no score, not a penalty.
            values={w:float(max(scores[i] for i in self.words[w])) for w in dict.fromkeys(cand) if w in self.words and w.startswith(prefix) and w!=prefix}
            ranked=sorted(values,key=lambda w:(-values[w],w))
        else:
            ix=self.prefixes.get(prefix[:3],np.array([],dtype=np.int64)) if prefix else self.all
            if len(prefix)>3:ix=np.array([i for i in ix if self.word_by_id[i].startswith(prefix)],dtype=np.int64)
            if not len(ix):ranked=[]
            else:
                vals=scores[self.ids[ix]]
                if len(ix)>48:ix=ix[np.argpartition(-vals,47)[:48]]
                order=ix[np.lexsort((ix,-scores[self.ids[ix]]))]
                ranked=list(dict.fromkeys(self.word_by_id[i] for i in order if self.word_by_id[i]!=prefix))
            ranked=ranked[:8]
        return {"model":self.model.name,"eligible":True,"suggestions":[{"word":w,"rank":i+1} for i,w in enumerate(ranked)]}

def normalize(s):
    return "".join(c for c in unicodedata.normalize("NFC",s) if unicodedata.category(c)!="Mn")

class Handler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(2)
    def log_message(self,*args):
        pass  # No context, keystrokes, or request bodies in logs.
    def response(self,status,data):
        payload=json.dumps(data,ensure_ascii=False,allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type","application/json; charset=utf-8")
        self.send_header("Cache-Control","no-store")
        self.send_header("Content-Length",str(len(payload)))
        self.end_headers();self.wfile.write(payload)
    def do_GET(self):
        if self.path!="/health":return self.response(404,{"error":"not_found"})
        return self.response(200,{"ready":True,"model":self.server.predictor.model.name})
    def do_POST(self):
        if self.path!="/v1/predict":return self.response(404,{"error":"not_found"})
        try:
            if self.headers.get("Content-Type","").split(";")[0]!="application/json":return self.response(415,{"error":"invalid_content_type"})
            n=int(self.headers.get("Content-Length","0"))
            if not 0<n<=8192:return self.response(413,{"error":"invalid_size"})
            req=json.loads(self.rfile.read(n))
            result=self.server.predictor.predict(req)
            return self.response(200,result)
        except (ValueError,TypeError,UnicodeError,TimeoutError):return self.response(400,{"error":"invalid_request"})
        except Exception:return self.response(503,{"error":"unavailable"})

def create_server(model):
    server=HTTPServer(("127.0.0.1",0),Handler)
    server.predictor=Predictor(model)
    return server
