"""Password accounts and per-account reading backups."""
import hashlib
import hmac
import json
import re
import secrets
import sqlite3
import uuid

MAX_STATE = 4 * 1024 * 1024


def setup(db):
    db.executescript("""
        CREATE TABLE IF NOT EXISTS accounts(
            user INTEGER PRIMARY KEY REFERENCES users, public_id TEXT UNIQUE NOT NULL,
            email TEXT UNIQUE NOT NULL, salt BLOB NOT NULL, verifier BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS reading_backups(
            user INTEGER PRIMARY KEY REFERENCES users, revision INTEGER NOT NULL, state TEXT NOT NULL);
    """)


def validate(state, problem):
    if not isinstance(state, dict) or not isinstance(state.get("preferences"), dict):
        raise problem(400, "Invalid Save.")
    journal = state.get("journal")
    if not isinstance(journal, dict) or journal.get("version") != 1 or not isinstance(journal.get("records"),dict) or not isinstance(journal.get("history"),list):
        raise problem(400, "Invalid Reader Log.")
    if len(json.dumps(state,ensure_ascii=False).encode()) > MAX_STATE:
        raise problem(413, "Save exceeding 4 MB.")


def password_key(password,salt):
    return hashlib.scrypt(password.encode(), salt=salt, n=2**15, r=8, p=1, maxmem=64*1024*1024)


def authenticate(db, action, data, existing_token, problem):
    email, password = data.get("email"), data.get("password")
    if not isinstance(email,str) or len(email)>254 or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+",email.strip()):
        raise problem(400,"Enter valid e-mail address.")
    email = email.strip().casefold()
    if not isinstance(password,str) or not 1 <= len(password) <= 256:
        raise problem(400,"Invalid password.")
    if action == "signup":
        if len(password)<10:
            raise problem(400,"The password must be at least 10 characters.")
        validate(data.get("initial"),problem)
        salt = secrets.token_bytes(16)
        public_id = str(uuid.uuid4())
        uid = None
        if existing_token:
            row = db.execute("SELECT u.id FROM sessions s JOIN users u ON s.user=u.id WHERE s.hash=? AND u.enabled=1",(hashlib.sha256(existing_token.encode()).hexdigest(),)).fetchone()
            if not row: raise problem(401,"The session of the previous account has expired.")
            uid = row[0]
        if uid is None:
            uid = db.execute("INSERT INTO users(name) VALUES(?)",(email.split('@')[0][:64],)).lastrowid
        try:
            db.execute("INSERT INTO accounts VALUES(?,?,?,?,?)",(uid,public_id,email,salt,password_key(password,salt)))
        except sqlite3.IntegrityError:
            raise problem(409,"The account already exists. Check in.")
        db.execute("INSERT INTO reading_backups VALUES(?,1,?)",(uid,json.dumps(data["initial"],ensure_ascii=False)))
    else:
        row = db.execute("SELECT a.user,a.public_id,a.salt,a.verifier,u.enabled FROM accounts a JOIN users u ON u.id=a.user WHERE email=?",(email,)).fetchone()
        candidate = password_key(password,row[2] if row else bytes(16))
        if not row or not hmac.compare_digest(candidate,row[3]) or not row[4]:
            raise problem(401,"False email address or password, or account suspended.")
        uid,public_id = row[:2]
    token = secrets.token_urlsafe(32)
    db.execute("INSERT INTO sessions VALUES(?,?)",(hashlib.sha256(token.encode()).hexdigest(),uid))
    rev,raw = db.execute("SELECT revision,state FROM reading_backups WHERE user=?",(uid,)).fetchone()
    return dict(account=public_id,email=email,token=token,revision=rev,snapshot=json.loads(raw))


MISSING = object()


def merge(base, local, remote, path=()):
    if base == local: return remote
    if remote == base or remote == local: return local
    if isinstance(local,dict) and isinstance(remote,dict):
        old = base if isinstance(base,dict) else {}
        result = {}
        for k in local.keys() | remote.keys() | old.keys():
            value = merge(old.get(k,MISSING),local.get(k,MISSING),remote.get(k,MISSING),path+(k,))
            if value is not MISSING: result[k]=value
        return result
    if isinstance(local,list) and isinstance(remote,list):
        old = base if isinstance(base,list) else []
        values = [v for v in local if v not in old or v in remote]
        values.extend(v for v in remote if v not in old and v not in values)
        return values[:150] if path==("journal","history") else values
    return local


def sync(db,uid,data,problem):
    row = db.execute("SELECT revision,state FROM reading_backups WHERE user=?",(uid,)).fetchone()
    if not row: raise problem(404,"The account has not yet been saved.")
    rev,raw = row
    if "snapshot" not in data:
        return {"revision":rev} if data.get("revision")==rev else {"revision":rev,"snapshot":json.loads(raw)}
    local = data["snapshot"]
    validate(local,problem)
    if rev != data.get("revision"):
        validate(data.get("base"),problem)
        local = merge(data["base"],local,json.loads(raw))
        validate(local,problem)
    if local != json.loads(raw):
        rev += 1
        db.execute("UPDATE reading_backups SET revision=?,state=? WHERE user=?",(rev,json.dumps(local,ensure_ascii=False),uid))
    return {"revision":rev,"snapshot":local}
