"""Biblia community service. Bind behind an HTTPS reverse proxy for remote devices."""
import argparse
import mimetypes
from urllib.parse import unquote, urlsplit
import ssl
import ipaddress
import os
from pathlib import Path
if __package__:
    from . import admin, accounts
else:
    import admin, accounts
import hashlib
import json
import secrets
import sqlite3
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PLANS = {"prayer-5": 5, "psalms-7": 7, "john-21": 21, "proverbs-31": 31}


def setup(path):
    with closing(sqlite3.connect(path)) as db:
        db.executescript("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE IF NOT EXISTS administrators(name TEXT PRIMARY KEY, hash TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS preferences(user INTEGER PRIMARY KEY REFERENCES users, value TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY, name TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS sessions(hash TEXT PRIMARY KEY, user INTEGER NOT NULL REFERENCES users);
            CREATE TABLE IF NOT EXISTS rooms(id INTEGER PRIMARY KEY, plan TEXT NOT NULL, invite TEXT UNIQUE NOT NULL);
            CREATE TABLE IF NOT EXISTS members(room INTEGER NOT NULL REFERENCES rooms, user INTEGER NOT NULL REFERENCES users,
                PRIMARY KEY(room,user));
            CREATE TABLE IF NOT EXISTS progress(user INTEGER NOT NULL REFERENCES users, plan TEXT NOT NULL,
                done INTEGER, PRIMARY KEY(user,plan));
        """)
        if "enabled" not in {row[1] for row in db.execute("PRAGMA table_info(users)")}:
            db.execute("ALTER TABLE users ADD COLUMN enabled INTEGER NOT NULL DEFAULT 1")
        accounts.setup(db)
        db.commit()


class Problem(Exception):
    def __init__(self, status, message):
        self.status, self.message = status, message


def handle(db, action, data, token):
    def field(key, maximum):
        value = data.get(key)
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise Problem(400, "Missing or erroneous field.")
        return value.strip()

    if action in ("signup","signin"):
        return accounts.authenticate(db,action,data,token,Problem)

    if action == "register":
        user = db.execute("INSERT INTO users(name) VALUES(?)", (field("name", 64),)).lastrowid
        secret = secrets.token_urlsafe(32)
        db.execute("INSERT INTO sessions VALUES(?,?)", (hashlib.sha256(secret.encode()).hexdigest(), user))
        return {"token": secret}

    user = db.execute("SELECT s.user FROM sessions s JOIN users u ON u.id=s.user WHERE s.hash=? AND u.enabled=1", (hashlib.sha256(token.encode()).hexdigest(),)).fetchone()
    if not token or not user:
        raise Problem(401, "Invalid account key.")
    uid = user[0]
    if action == "backup":
        return accounts.sync(db,uid,data,Problem)
    if action == "signout":
        db.execute("DELETE FROM sessions WHERE hash=?", (hashlib.sha256(token.encode()).hexdigest(),))
        return {}
    if action == "profile":
        if "name" in data:
            db.execute("UPDATE users SET name=? WHERE id=?", (field("name", 64), uid))
        return {"name": db.execute("SELECT name FROM users WHERE id=?", (uid,)).fetchone()[0]}

    if action == "settings":
        if "settings" in data:
            values = data["settings"]
            if not isinstance(values,dict) or len(values)>32 or not all(isinstance(k,str) and len(k)<=64 and isinstance(v,str) and len(v)<=160 for k,v in values.items()):
                raise Problem(400, "Error Options.")
            db.execute("INSERT OR REPLACE INTO preferences VALUES(?,?)",(uid,json.dumps(values)))
        row = db.execute("SELECT value FROM preferences WHERE user=?",(uid,)).fetchone()
        return {"settings":json.loads(row[0]) if row else None}

    plan = field("plan", 40)
    if plan not in PLANS:
        raise Problem(400, "Ismeretlen terv.")
    if action == "create":
        invite = secrets.token_urlsafe(18)
        room = db.execute("INSERT INTO rooms(plan,invite) VALUES(?,?)", (plan,invite)).lastrowid
        db.execute("INSERT INTO members VALUES(?,?)", (room,uid))
    elif action == "join":
        room = db.execute("SELECT id FROM rooms WHERE plan=? AND invite=?", (plan,field("invite",64))).fetchone()
        if not room:
            raise Problem(404, "The code is not part of this plan.")
        db.execute("INSERT OR IGNORE INTO members VALUES(?,?)",(room[0],uid))
    elif action in ("progress", "sync"):
        done = data.get("done")
        if done is not None and (type(done) is not int or not 0 <= done <= PLANS[plan]):
            raise Problem(400, "Invalid progress.")
        if action == "sync":
            if done is None:
                raise Problem(400, "Absence of progress.")
            db.execute("UPDATE progress SET done=? WHERE user=? AND plan=? AND done IS NOT NULL", (done,uid,plan))
        else:
            db.execute("INSERT INTO progress VALUES(?,?,?) ON CONFLICT(user,plan) DO UPDATE SET done=excluded.done",(uid,plan,done))
    elif action != "rooms":
        raise Problem(404, "Unknown operation.")
    rooms = []
    for rid, invite in db.execute("SELECT r.id,r.invite FROM rooms r JOIN members m ON r.id=m.room WHERE m.user=? AND r.plan=? ORDER BY r.id",(uid,plan)):
        rows = db.execute("""SELECT u.id,u.name,p.done FROM members m JOIN users u ON u.id=m.user
            LEFT JOIN progress p ON p.user=m.user AND p.plan=? WHERE m.room=? ORDER BY u.id""",(plan,rid))
        rooms.append({"id":rid,"invite":invite,"members":[{"id":i,"name":n,"done":d} for i,n,d in rows]})
    visible = db.execute("SELECT done FROM progress WHERE user=? AND plan=?",(uid,plan)).fetchone()
    return {"rooms":rooms,"visible":bool(visible and visible[0] is not None)}


class NetworkServer(ThreadingHTTPServer):
    allowed_network = None

    def verify_request(self, request, client_address):
        return self.allowed_network is None or ipaddress.ip_address(client_address[0]) in self.allowed_network


class Handler(BaseHTTPRequestHandler):
    def reader_asset(self, path):
        root = getattr(self.server, 'web_directory', None)
        if root is None:
            self.send_error(404)
            return
        name = unquote(path.lstrip('/')) or 'index.html'
        if any(part.startswith('.') for part in Path(name).parts):
            self.send_error(404)
            return
        file = (root / name).resolve()
        if not file.is_relative_to(root) or not file.is_file():
            self.send_error(404)
            return
        payload = file.read_bytes()
        self.send_response(200)
        self.send_header('Content-Type',mimetypes.guess_type(file.name)[0] or 'application/octet-stream')
        self.send_header('Cache-Control','no-cache')
        self.send_header('Content-Length',str(len(payload)))
        self.send_header('X-Content-Type-Options','nosniff')
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        path = urlsplit(self.path).path
        files = {"/admin":("admin.html","text/html; charset=utf-8"),"/admin/":("admin.html","text/html; charset=utf-8"),"/admin/app.js":("admin.js","text/javascript; charset=utf-8")}
        if path in files:
            name,mime = files[path]
            payload = Path(__file__).with_name(name).read_bytes()
            self.send_response(200)
            self.send_header("Content-Type",mime)
            self.send_header("Content-Security-Policy","default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
            self.send_header("Cache-Control","no-store")
            self.send_header("X-Content-Type-Options","nosniff")
            self.send_header("Content-Length",str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        self.reader_asset(path)

    def do_POST(self):
        try:
            size = int(self.headers.get("Content-Length","0"))
            if not 0 < size <= (accounts.MAX_STATE * 4 if self.path in ("/v1/backup","/v1/signup") else 4096):
                raise Problem(400,"Wrong request.")
            data = json.loads(self.rfile.read(size))
            if not isinstance(data,dict):
                raise Problem(400,"Wrong request.")
            with closing(sqlite3.connect(self.server.database,timeout=10)) as db, db:
                db.execute("PRAGMA foreign_keys=ON")
                db.execute("BEGIN IMMEDIATE")
                token = self.headers.get("Authorization","").removeprefix("Bearer ")
                if self.path.startswith("/admin/api/"):
                    result = admin.manage(db,self.path.removeprefix("/admin/api/"),data,token,Problem)
                else:
                    result = handle(db,self.path.removeprefix("/v1/") if self.path.startswith("/v1/") else "",data,token)
            self.reply(200,result)
        except Problem as e:
            self.reply(e.status, {"error":e.message})
        except (ValueError,UnicodeError):
            self.reply(400,{"error":"Wrong request."})
        except sqlite3.Error:
            self.reply(503,{"error":"The database is temporarily unavailable."})

    def reply(self,status,result):
        payload = json.dumps(result,ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type","application/json; charset=utf-8")
        self.send_header("Cache-Control","no-store")
        self.send_header("Content-Length",str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--web-directory",type=Path, help="The static web folder of the Bible webapp")
    parser.add_argument("--port",type=int,default=8764)
    parser.add_argument("--database",default="community.sqlite")
    parser.add_argument("--create-admin",metavar="PRIVATE_KEY_FILE")
    parser.add_argument("--bind",default="127.0.0.1")
    parser.add_argument("--allow-network", type=ipaddress.ip_network)
    parser.add_argument("--allow-http", action="store_true", help="Enable unencrypted private network web service.")
    parser.add_argument("--cert")
    parser.add_argument("--key")
    args = parser.parse_args()
    os.umask(0o077)
    if bool(args.cert) != bool(args.key):
        parser.error("Give me a certificate and a private key.")
    if args.bind not in ("127.0.0.1","localhost") and not args.cert and not args.allow_http:
        parser.error("For network access, a HTTPS certificate is required.")
    setup(args.database)
    if args.create_admin:
        try:
            with closing(sqlite3.connect(args.database)) as db, db:
                db.execute("BEGIN IMMEDIATE")
                admin.initialize(db,args.create_admin)
        except (ValueError,OSError) as error:
            parser.exit(1,str(error)+"\n")
        parser.exit(0,"The adminfio is ready.\n")
    server = NetworkServer((args.bind,args.port),Handler)
    server.allowed_network = args.allow_network
    if args.cert:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(args.cert,args.key)
        server.socket = context.wrap_socket(server.socket,server_side=True)
    server.web_directory = args.web_directory.resolve() if args.web_directory else None
    server.database = args.database
    server.serve_forever()
