"""Isolated test certificates and fake predictor are never part of the production service."""
import base64,cbor2,datetime,hashlib,io,json,pathlib,secrets,sqlite3,tempfile,time,threading,unittest
import urllib.request,urllib.error
from cryptography import x509
from cryptography.hazmat.primitives import hashes,serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID
from enrollment import Enrollment,Verifier,APP_ID,digest,point,SESSION_SECONDS
from serving_v2 import LimitedServer

def b64(b):return base64.b64encode(b).decode()
def ca(name,key,issuer,signer,level):
    now=datetime.datetime.now(datetime.timezone.utc)
    subject=x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,name)])
    return (x509.CertificateBuilder().subject_name(subject).issuer_name(issuer or subject)
        .public_key(key.public_key()).serial_number(x509.random_serial_number())
        .not_valid_before(now-datetime.timedelta(days=1)).not_valid_after(now+datetime.timedelta(days=1))
        .add_extension(x509.BasicConstraints(ca=True,path_length=level),critical=True)
        .add_extension(x509.KeyUsage(False,False,False,False,False,True,True,False,False),critical=True)
        .sign(signer or key,hashes.SHA256()))
class Synthetic:
    def __init__(self,root_path):
        root_key=ec.generate_private_key(ec.SECP384R1())
        self.root=ca("Isolated Niv TEST ROOT",root_key,None,None,1)
        root_path.write_bytes(self.root.public_bytes(serialization.Encoding.PEM))
        self.ca_key=ec.generate_private_key(ec.SECP384R1())
        self.ca=ca("Isolated Niv TEST intermediate",self.ca_key,self.root.subject,root_key,0)
        self.key=ec.generate_private_key(ec.SECP256R1())
        self.pub=point(self.key.public_key())
        self.kid=digest(self.pub)
    def proof(self,challenge,*,app=APP_ID,aaguid=b"appattest"+bytes(7),category=2,counter=0):
        a=digest(app.encode())+b"\x40"+counter.to_bytes(4,"big")+aaguid+b"\x00\x20"+self.kid
        a+=cbor2.dumps({1:2,3:-7,-1:1,-2:self.pub[1:33],-3:self.pub[33:65]})
        a+=cbor2.dumps({"apple_validation_category_01":category.to_bytes(4,"little"),"apple_bundle_version_01":"23"})
        now=datetime.datetime.now(datetime.timezone.utc)
        leaf=(x509.CertificateBuilder().subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,"TEST credential")]))
            .issuer_name(self.ca.subject).public_key(self.key.public_key()).serial_number(x509.random_serial_number())
            .not_valid_before(now-datetime.timedelta(minutes=1)).not_valid_after(now+datetime.timedelta(minutes=5))
            .add_extension(x509.BasicConstraints(ca=False,path_length=None),critical=True)
            .add_extension(x509.KeyUsage(True,False,False,False,False,False,False,False,False),critical=True)
            .add_extension(x509.UnrecognizedExtension(x509.ObjectIdentifier("1.2.840.113635.100.8.2"),b"\x30\x24\xa1\x22\x04\x20"+digest(a+digest(challenge))),critical=False)
            .sign(self.ca_key,hashes.SHA256()))
        return cbor2.dumps({"fmt":"apple-appattest","attStmt":{"x5c":[leaf.public_bytes(serialization.Encoding.DER),self.ca.public_bytes(serialization.Encoding.DER)],"receipt":b"ISOLATED-TEST-ONLY"},"authData":a})
    def assertion(self,challenge,count,*,app=APP_ID,category=2):
        a=digest(app.encode())+b"\x00"+count.to_bytes(4,"big")+cbor2.dumps({"validationCategory":category,"bundleVersion":"23"})
        sig=self.key.sign(digest(a+digest(challenge)),ec.ECDSA(hashes.SHA256()))
        return cbor2.dumps({"signature":sig,"authenticatorData":a})

class Tests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.p=pathlib.Path(self.temp.name)
        self.device=Synthetic(self.p/"test-root.pem")
        self.v=Verifier(self.p/"test-root.pem",test_root=True)
        self.e=Enrollment(self.p/"test.sqlite",self.v)
    def tearDown(self):self.temp.cleanup()
    def challenge(self,action="register"):
        return self.e.challenge({"keyID":b64(self.device.kid),"action":action})["challenge"]
    def request(self,c,proof):return {"keyID":b64(self.device.kid),"challenge":c,"proof":b64(proof)}
    def register(self):
        c=self.challenge()
        req=self.request(c,self.device.proof(base64.b64decode(c)))
        return self.e.finish("register",req),req
    def test_root_pinned(self):
        Verifier(pathlib.Path(__file__).with_name("apple-app-attest-root.pem"))
        with self.assertRaises(ValueError):Verifier(self.p/"test-root.pem")
    def test_register_and_replay(self):
        result,request=self.register()
        self.assertEqual(result["expiresIn"],SESSION_SECONDS)
        self.assertTrue(self.e.authorized(result["token"]))
        with self.assertRaises(ValueError):self.e.finish("register",request)
        with self.assertRaises(LookupError):self.challenge()
        self.assertFalse(self.e.authorized("A"*43))
    def test_renew_rotate_and_counter(self):
        old,_=self.register()
        c=self.challenge("renew")
        renewed=self.e.finish("renew",self.request(c,self.device.assertion(base64.b64decode(c),1)))
        self.assertFalse(self.e.authorized(old["token"]));self.assertTrue(self.e.authorized(renewed["token"]))
        c=self.challenge("renew")
        with self.assertRaises(ValueError):self.e.finish("renew",self.request(c,self.device.assertion(base64.b64decode(c),1)))
        self.e.revoke(renewed["token"]);self.assertFalse(self.e.authorized(renewed["token"]))
    def test_wrong_app_environment_category_counter_nonce(self):
        for kw in [{"app":"1234567890.com.example.other"},{"aaguid":b"appattestdevelop"},{"category":3},{"counter":1}]:
            c=self.challenge()
            with self.assertRaises(ValueError):self.e.finish("register",self.request(c,self.device.proof(base64.b64decode(c),**kw)))
        c=self.challenge()
        with self.assertRaises(ValueError):self.e.finish("register",self.request(c,self.device.proof(secrets.token_bytes(32))))
    def test_expiry(self):
        result,_=self.register()
        with sqlite3.connect(self.e.db) as c:c.execute("UPDATE installations SET expires=0")
        self.assertFalse(self.e.authorized(result["token"]))
        c=self.challenge("renew")
        with sqlite3.connect(self.e.db) as con:con.execute("UPDATE challenges SET expires=0")
        with self.assertRaises(ValueError):self.e.finish("renew",self.request(c,self.device.assertion(base64.b64decode(c),1)))
    def test_production_rejects_test_root(self):
        real=Verifier(pathlib.Path(__file__).with_name("apple-app-attest-root.pem"))
        c=secrets.token_bytes(32)
        with self.assertRaises(Exception):real.attest(self.device.kid,c,self.device.proof(c))
    def test_apple_sample_certificate_chain(self):
        # Apple published example only: check actual Apple chain at historical validity time,
        # not issue a session for the documented example app.
        guide=pathlib.Path(__file__).with_name("apple-validation-guide.json")
        if not guide.exists():self.skipTest("optional official Apple fixture not downloaded")
        data=json.loads(guide.read_text())
        def walk(x):
            if isinstance(x,dict):
                if x.get("type")=="codeListing":
                    s="".join(x.get("code",[])).strip('" \n')
                    if len(s)>7000:yield s
                for v in x.values():yield from walk(v)
            elif isinstance(x,list):
                for v in x:yield from walk(v)
        obj=cbor2.loads(base64.b64decode(next(walk(data["primaryContentSections"]))))
        at=datetime.datetime(2026,4,21,0,0,tzinfo=datetime.timezone.utc)
        v=Verifier(pathlib.Path(__file__).with_name("apple-app-attest-root.pem"),validation_time=at)
        leaf=v.chain(obj["attStmt"]["x5c"])
        self.assertEqual(digest(point(leaf.public_key())),obj["authData"][55:87])
        with self.assertRaises(ValueError):v.attest(obj["authData"][55:87],b"example_server_challenge",cbor2.dumps(obj))
    def test_http_registration_and_prediction_gate(self):
        class Predictor:
            def predict(self,req):return {"model":"dictabert","eligible":True,"suggestions":[{"word":"הודעה","rank":1}]}
        s=LimitedServer(("127.0.0.1",0),Predictor(),self.e)
        t=threading.Thread(target=s.serve_forever,daemon=True);t.start()
        base="http://127.0.0.1:"+str(s.server_port)
        def post(path,body,token=None):
            h={"Content-Type":"application/json"}
            if token:h["Authorization"]="Bearer "+token
            req=urllib.request.Request(base+path,data=json.dumps(body).encode(),headers=h)
            try:
                with urllib.request.urlopen(req,timeout=3) as r:return r.status,json.load(r)
            except urllib.error.HTTPError as ex:return ex.code,json.load(ex)
        try:
            fixture={"context":"אני רוצה","prefix":"ה","mode":"modern"}
            self.assertEqual(post("/v1/predict",fixture)[0],401)
            status,body=post("/v2/challenge",{"keyID":b64(self.device.kid),"action":"register"})
            self.assertEqual(status,200);c=body["challenge"]
            status,body=post("/v2/register",self.request(c,self.device.proof(base64.b64decode(c))))
            self.assertEqual(status,200);token=body["token"]
            self.assertEqual(post("/v1/predict",fixture,token)[0],200)
            self.assertEqual(post("/v2/revoke",{},token)[0],200)
            self.assertEqual(post("/v1/predict",fixture,token)[0],401)
        finally:s.shutdown();s.server_close();t.join(timeout=2)

if __name__=="__main__":unittest.main(verbosity=2)
