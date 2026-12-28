"""Admin credentials are provisioned only by the operator on the server."""
import hashlib
import secrets


def initialize(db, output):
    if db.execute("SELECT 1 FROM administrators LIMIT 1").fetchone():
        raise ValueError("An administrator already exists.")
    secret = secrets.token_urlsafe(36)
    # Exclusive creation prevents overwriting an existing credential.
    with private_file(output) as file:
        file.write("User: admin\nAccess key: " + secret + "\n")
    db.execute("INSERT INTO administrators VALUES('admin',?)", (digest(secret),))


def private_file(path):
    import os
    return open(path, "x", encoding="utf-8", opener=lambda name, flags: os.open(name, flags, 0o600))


def digest(secret):
    return hashlib.sha256(secret.encode()).hexdigest()


def manage(db, action, data, token, problem):
    credential = db.execute("SELECT hash FROM administrators WHERE name='admin'").fetchone()
    if not credential or not secrets.compare_digest(credential[0], digest(token)):
        raise problem(401, "Invalid administrator access key.")
    if action == "edit":
        uid, name, enabled = data.get("id"), data.get("name"), data.get("enabled")
        if type(uid) is not int or not isinstance(name,str) or not 1 <= len(name.strip()) <= 64 or type(enabled) is not bool:
            raise problem(400, "Defective account details.")
        if not db.execute("UPDATE users SET name=?,enabled=? WHERE id=?", (name.strip(), enabled, uid)).rowcount:
            raise problem(404, "Account not found.")
    elif action != "list":
        raise problem(404, "Unknown operation.")
    offset = data.get("offset",0)
    if type(offset) is not int or not 0 <= offset <= 2**31:
        raise problem(400, "Invalid page number.")
    rows = db.execute("SELECT id,name,enabled FROM users ORDER BY id LIMIT 51 OFFSET ?", (offset,)).fetchall()
    return {"users":[{"id":i,"name":n,"enabled":bool(e)} for i,n,e in rows[:50]], "more":len(rows)>50}
