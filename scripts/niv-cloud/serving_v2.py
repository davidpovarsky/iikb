"""Opt-in Niv pilot. Inference is private behind authenticated HTTPS proxy."""
import hashlib,hmac,json,os,re,time,threading,pathlib
from enrollment import Enrollment,Verifier
from http.server import ThreadingHTTPServer,BaseHTTPRequestHandler
from prototype import Predictor

class LimitedServer(ThreadingHTTPServer):
    daemon_threads=True
    request_queue_size=8
    def __init__(self,addr,predictor,enrollment):
        super().__init__(addr,Handler)
        self.predictor=predictor
        self.enrollment=enrollment
        self.reg_tokens=4.
        self.reg_last=time.monotonic()
        self.reg_lock=threading.Lock()
        self.slots=threading.BoundedSemaphore(4)
        self.model_lock=threading.Lock()
        self.rate_lock=threading.Lock()
        self.tokens=8.
        self.last=time.monotonic()
    def process_request(self,request,address):
        if not self.slots.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try: super().process_request(request,address)
        except BaseException:
            self.slots.release();raise
    def process_request_thread(self,request,address):
        try: super().process_request_thread(request,address)
        finally:self.slots.release()
    def handle_error(self,request,client_address):
        pass
    def permit(self):
        with self.rate_lock:
            now=time.monotonic()
            self.tokens=min(8.,self.tokens+6.*(now-self.last))
            self.last=now
            if self.tokens<1:return False
            self.tokens-=1.
            return True

    def permit_registration(self):
        with self.reg_lock:
            now=time.monotonic()
            self.reg_tokens=min(4.,self.reg_tokens+(now-self.reg_last)*0.5)
            self.reg_last=now
            if self.reg_tokens<1:return False
            self.reg_tokens-=1.
            return True

class Handler(BaseHTTPRequestHandler):
    protocol_version="HTTP/1.1"
    server_version="Niv"
    sys_version=""
    def setup(self):
        super().setup()
        self.connection.settimeout(1.5)
    def log_message(self,*args):pass
    def reply(self,status,body):
        payload=json.dumps(body,ensure_ascii=False,separators=(",",":"),allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type","application/json; charset=utf-8")
        self.send_header("Content-Length",str(len(payload)))
        self.send_header("Cache-Control","no-store, private, max-age=0")
        self.send_header("X-Content-Type-Options","nosniff")
        self.send_header("Connection","close")
        self.end_headers();self.close_connection=True
        try:self.wfile.write(payload)
        except (BrokenPipeError,ConnectionResetError,TimeoutError):pass
    def send_error(self,code,message=None,explain=None):
        self.reply(code,{"error":"request_rejected"})
    def do_GET(self):
        if self.path!="/health":return self.reply(404,{"error":"not_found"})
        return self.reply(200,{"ready":True,"service":"niv-prediction","protocol":2})
    def do_POST(self):
        if self.path in ("/v2/challenge","/v2/register","/v2/renew","/v2/revoke"):
            return self.registration()
        if self.path!="/v1/predict":return self.reply(404,{"error":"not_found"})
        # Auth is checked before any body is read or model work is scheduled.
        auth=self.headers.get_all("Authorization",[])
        if len(auth)!=1 or not re.fullmatch(r"Bearer [A-Za-z0-9_-]{43}",auth[0]):
            return self.reply(401,{"error":"unauthorized"})
        if not self.server.enrollment.authorized(auth[0][7:]):
            return self.reply(401,{"error":"unauthorized"})
        if not self.server.permit():return self.reply(429,{"error":"busy"})
        if self.headers.get_all("Transfer-Encoding"):return self.reply(400,{"error":"invalid_request"})
        if self.headers.get("Content-Type","").split(";")[0].strip().lower()!="application/json":
            return self.reply(415,{"error":"invalid_content_type"})
        try:
            lengths=self.headers.get_all("Content-Length",[])
            if len(lengths)!=1 or not lengths[0].isdigit():return self.reply(400,{"error":"invalid_size"})
            n=int(lengths[0])
            if not 0<n<=2048:return self.reply(413,{"error":"invalid_size"})
            body=self.rfile.read(n)
            if len(body)!=n:return self.reply(400,{"error":"invalid_request"})
            req=json.loads(body)
            if not isinstance(req,dict) or set(req)!={"context","prefix","mode"}:
                return self.reply(400,{"error":"invalid_fields"})
            ctx=req["context"];prefix=req["prefix"];mode=req["mode"]
            # Reject rather than silently transmitting arbitrary identifiers, URLs or digits.
            if not isinstance(ctx,str) or len(ctx)>160 or len(ctx.split())>8 or not re.fullmatch(r"[א-ת \u05f3\u05f4.,!?־'\"]*",ctx):
                return self.reply(400,{"error":"invalid_context"})
            if not isinstance(prefix,str) or len(prefix)>16 or not re.fullmatch("[א-ת]*",prefix):
                return self.reply(400,{"error":"invalid_prefix"})
            if mode not in ("modern","sacred","mixed"):return self.reply(400,{"error":"invalid_mode"})
            if mode!="modern":return self.reply(200,{"model":"dictabert","eligible":False,"suggestions":[]})
            # No queue of expensive inference; one active inference, busy => local fallback.
            if not self.server.model_lock.acquire(timeout=0.08):
                return self.reply(503,{"error":"busy"})
            try:
                result=self.server.predictor.predict(req)
                limit=2 if prefix else 3
                result["suggestions"]=result["suggestions"][:limit]
                return self.reply(200,result)
            finally:self.server.model_lock.release()
        except (ValueError,TypeError,UnicodeError,TimeoutError,RecursionError):
            return self.reply(400,{"error":"invalid_request"})
        except Exception:
            return self.reply(503,{"error":"unavailable"})

    def registration(self):
        if not self.server.permit_registration():return self.reply(429,{"error":"busy"})
        if self.headers.get_all("Transfer-Encoding"):return self.reply(400,{"error":"invalid_request"})
        if self.headers.get("Content-Type","").split(";")[0].strip().lower()!="application/json":
            return self.reply(415,{"error":"invalid_content_type"})
        try:
            lengths=self.headers.get_all("Content-Length",[])
            if len(lengths)!=1 or not lengths[0].isdigit():return self.reply(400,{"error":"invalid_size"})
            n=int(lengths[0])
            limit=28000 if self.path in ("/v2/register","/v2/renew") else 1024
            if not 0<n<=limit:return self.reply(413,{"error":"invalid_size"})
            body=self.rfile.read(n)
            if len(body)!=n:return self.reply(400,{"error":"invalid_request"})
            request=json.loads(body)
            if self.path=="/v2/challenge":
                result=self.server.enrollment.challenge(request)
            elif self.path=="/v2/revoke":
                auth=self.headers.get_all("Authorization",[])
                if len(auth)!=1 or not re.fullmatch(r"Bearer [A-Za-z0-9_-]{43}",auth[0]) or request!={}:
                    return self.reply(401,{"error":"unauthorized"})
                self.server.enrollment.revoke(auth[0][7:])
                result={"revoked":True}
            else:
                result=self.server.enrollment.finish(self.path.rsplit("/",1)[1],request)
            return self.reply(200,result)
        except LookupError:return self.reply(409,{"error":"registration_state"})
        except RuntimeError:return self.reply(429,{"error":"busy"})
        except Exception:return self.reply(403,{"error":"registration_rejected"})

if __name__=="__main__":
    path=pathlib.Path(__file__).parent
    registration=Enrollment(pathlib.Path(os.environ["STATE_DIRECTORY"])/"installations.sqlite3",Verifier(path/"apple-app-attest-root.pem"))
    predictor=Predictor(pathlib.Path(__file__).parent/"models"/"dictabert")
    predictor.logits("בדיקת מערכת")
    server=LimitedServer(("127.0.0.1",18774),predictor,registration)
    server.serve_forever(poll_interval=0.25)
