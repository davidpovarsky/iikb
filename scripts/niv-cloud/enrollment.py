"""Niv App Attest registration. Only verified production installations receive scoped sessions."""
import base64,hashlib,hmac,io,re,secrets,sqlite3,time,threading
from datetime import datetime,timezone
from pathlib import Path
import cbor2
from OpenSSL import crypto
from cryptography import x509
from cryptography.hazmat.primitives import hashes,serialization
from cryptography.hazmat.primitives.asymmetric import ec

APP_ID="NA6HPWARQ2.com.itorah.niv"
ROOT_FINGERPRINT="1cb9823ba28ba6ad2d33a006941de2ae4f513ef1d4e831b9f7e0fa7b6242c932"
SESSION_SECONDS=30*86400
CHALLENGE_SECONDS=600
MAX_INSTALLATIONS=2000

def require(ok):
    if not ok:raise ValueError("verification failed")
def digest(data):return hashlib.sha256(data).digest()
def b64(value,limit):
    require(isinstance(value,str) and len(value)<=4*((limit+2)//3))
    raw=base64.b64decode(value,validate=True)
    require(len(raw)<=limit and base64.b64encode(raw).decode()==value)
    return raw
def decode(raw):
    require(isinstance(raw,bytes) and len(raw)<=20000)
    f=io.BytesIO(raw)
    result=cbor2.CBORDecoder(f,read_size=1).decode()
    require(f.tell()==len(raw) and isinstance(result,dict))
    return result
def launch_policy(ext):
    if not ext:return # iOS 26 and earlier attestations lack launch extensions.
    require(isinstance(ext,dict))
    category=ext.get("apple_validation_category_01",ext.get("validationCategory"))
    if isinstance(category,bytes):
        require(len(category)==4)
        category=int.from_bytes(category,"little")
    version=ext.get("apple_bundle_version_01",ext.get("bundleVersion"))
    require(type(category) is int and category in (2,4))
    require(isinstance(version,str) and re.fullmatch(r"[0-9]{1,9}(?:\.[0-9]{1,9}){0,3}",version))
def point(pub):
    require(isinstance(pub,ec.EllipticCurvePublicKey) and isinstance(pub.curve,ec.SECP256R1))
    return pub.public_bytes(serialization.Encoding.X962,serialization.PublicFormat.UncompressedPoint)

class Verifier:
    def __init__(self,root_file,app_id=APP_ID,*,test_root=False,validation_time=None):
        self.root=x509.load_pem_x509_certificate(Path(root_file).read_bytes())
        if not test_root:require(self.root.fingerprint(hashes.SHA256()).hex()==ROOT_FINGERPRINT and app_id==APP_ID)
        self.rp=digest(app_id.encode())
        self.validation_time=validation_time
    def chain(self,chain):
        require(isinstance(chain,list) and len(chain)==2 and all(isinstance(x,bytes) and 0<len(x)<8192 for x in chain))
        leaf,intermediate=(x509.load_der_x509_certificate(x) for x in chain)
        store=crypto.X509Store()
        store.add_cert(crypto.X509.from_cryptography(self.root))
        if self.validation_time:store.set_time(self.validation_time)
        crypto.X509StoreContext(store,crypto.X509.from_cryptography(leaf),[crypto.X509.from_cryptography(intermediate)]).verify_certificate()
        require(not leaf.extensions.get_extension_for_class(x509.BasicConstraints).value.ca)
        require(leaf.extensions.get_extension_for_class(x509.KeyUsage).value.digital_signature)
        return leaf
    def attest(self,key,challenge,raw):
        obj=decode(raw)
        require(set(obj)=={"fmt","attStmt","authData"} and obj["fmt"]=="apple-appattest")
        st=obj["attStmt"]; auth=obj["authData"]
        require(isinstance(st,dict) and set(st)=={"x5c","receipt"} and isinstance(st["receipt"],bytes) and 0<len(st["receipt"])<=16000)
        require(isinstance(auth,bytes) and 87<len(auth)<=2048 and hmac.compare_digest(auth[:32],self.rp))
        require(auth[32]&64 and auth[33:37]==bytes(4) and auth[37:53]==b"appattest"+bytes(7))
        require(auth[53:55]==b"\x00\x20" and hmac.compare_digest(auth[55:87],key))
        leaf=self.chain(st["x5c"]);pub=point(leaf.public_key())
        require(hmac.compare_digest(digest(pub),key))
        expected=b"\x30\x24\xa1\x22\x04\x20"+digest(auth+digest(challenge))
        actual=leaf.extensions.get_extension_for_oid(x509.ObjectIdentifier("1.2.840.113635.100.8.2")).value.value
        require(hmac.compare_digest(actual,expected))
        f=io.BytesIO(auth[87:]);dec=cbor2.CBORDecoder(f,read_size=1);k=dec.decode()
        require(isinstance(k,dict) and k.get(1)==2 and k.get(3)==-7 and k.get(-1)==1)
        require(isinstance(k.get(-2),bytes) and isinstance(k.get(-3),bytes) and len(k[-2])==len(k[-3])==32 and hmac.compare_digest(pub,b"\x04"+k[-2]+k[-3]))
        if f.tell()<len(auth)-87:
            launch_policy(dec.decode());require(f.tell()==len(auth)-87)
        return pub
    def assertion(self,pub,previous,challenge,raw):
        obj=decode(raw);require(set(obj)=={"signature","authenticatorData"})
        auth=obj["authenticatorData"];sig=obj["signature"]
        require(isinstance(auth,bytes) and 37<=len(auth)<=2048 and hmac.compare_digest(auth[:32],self.rp))
        count=int.from_bytes(auth[33:37],"big");require(count>previous)
        require(isinstance(sig,bytes) and 8<=len(sig)<=80)
        if len(auth)>37:launch_policy(decode(auth[37:]))
        key=ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(),pub)
        key.verify(sig,digest(auth+digest(challenge)),ec.ECDSA(hashes.SHA256()))
        return count

class Enrollment:
    def __init__(self,db,verifier):
        self.db=str(db);self.verifier=verifier;self.lock=threading.Lock()
        with self.connect() as c:
            c.executescript("""
            CREATE TABLE IF NOT EXISTS installations (key BLOB PRIMARY KEY, public BLOB NOT NULL, counter INTEGER NOT NULL, token BLOB UNIQUE, expires INTEGER NOT NULL, updated INTEGER NOT NULL);
            CREATE TABLE IF NOT EXISTS challenges (digest BLOB PRIMARY KEY, key BLOB NOT NULL, action TEXT NOT NULL, expires INTEGER NOT NULL);
            CREATE INDEX IF NOT EXISTS expiry ON challenges(expires);
            """)
    def connect(self):return sqlite3.connect(self.db,timeout=1)
    def challenge(self,request):
        require(isinstance(request,dict) and set(request)=={"keyID","action"})
        key=b64(request["keyID"],32);action=request["action"];require(len(key)==32 and action in ("register","renew"))
        now=int(time.time());value=secrets.token_bytes(32)
        with self.lock,self.connect() as c:
            c.execute("DELETE FROM challenges WHERE expires<=?",(now,))
            if c.execute("SELECT COUNT(*) FROM challenges").fetchone()[0]>=1000:raise RuntimeError("busy")
            exists=c.execute("SELECT 1 FROM installations WHERE key=?",(key,)).fetchone() is not None
            if (action=="renew")!=exists:raise LookupError("registration state")
            c.execute("DELETE FROM challenges WHERE key=? AND action=?",(key,action))
            c.execute("INSERT INTO challenges VALUES (?,?,?,?)",(digest(value),key,action,now+CHALLENGE_SECONDS))
        return {"challenge":base64.b64encode(value).decode(),"expiresIn":CHALLENGE_SECONDS}
    def finish(self,action,request):
        require(isinstance(request,dict) and set(request)=={"keyID","challenge","proof"})
        key=b64(request["keyID"],32);challenge=b64(request["challenge"],32);proof=b64(request["proof"],20000)
        require(len(key)==len(challenge)==32)
        now=int(time.time())
        # Consume a challenge even if the cryptographic check later fails.
        with self.lock,self.connect() as c:
            row=c.execute("SELECT key,action,expires FROM challenges WHERE digest=?",(digest(challenge),)).fetchone()
            require(row is not None and row[0]==key and row[1]==action and row[2]>now)
            c.execute("DELETE FROM challenges WHERE digest=?",(digest(challenge),))
        with self.lock,self.connect() as c:
            prior=c.execute("SELECT public,counter FROM installations WHERE key=?",(key,)).fetchone()
            if action=="register":
                require(prior is None)
                require(c.execute("SELECT COUNT(*) FROM installations").fetchone()[0]<MAX_INSTALLATIONS)
                public=self.verifier.attest(key,challenge,proof);counter=0
            else:
                require(prior is not None)
                public=prior[0];counter=self.verifier.assertion(public,prior[1],challenge,proof)
            token=secrets.token_urlsafe(32);expires=now+SESSION_SECONDS
            c.execute("INSERT INTO installations VALUES (?,?,?,?,?,?) ON CONFLICT(key) DO UPDATE SET counter=excluded.counter,token=excluded.token,expires=excluded.expires,updated=excluded.updated",(key,public,counter,digest(token.encode()),expires,now))
        return {"token":token,"expiresIn":SESSION_SECONDS}
    def authorized(self,token):
        if not isinstance(token,str) or not re.fullmatch(r"[A-Za-z0-9_-]{43}",token):return False
        with self.connect() as c:
            return c.execute("SELECT 1 FROM installations WHERE token=? AND expires>?",(digest(token.encode()),int(time.time()))).fetchone() is not None
    def revoke(self,token):
        with self.lock,self.connect() as c:
            c.execute("UPDATE installations SET token=NULL,expires=0 WHERE token=?",(digest(token.encode()),))
