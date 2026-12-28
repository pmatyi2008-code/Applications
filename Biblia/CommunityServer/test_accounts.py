import sqlite3
import tempfile
import unittest
from pathlib import Path

from CommunityServer import admin, server


class AccountTests(unittest.TestCase):
    def test_migration_permissions_settings_and_moderation(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "accounts"
            db = sqlite3.connect(path)
            self.addCleanup(db.close)
            db.execute("CREATE TABLE users(id INTEGER PRIMARY KEY,name TEXT NOT NULL)")
            db.execute("INSERT INTO users (name) VALUES (old profile)")
            db.commit()
            server.setup(path)
            server.setup(path)
            keyfile = Path(temp) / "admin"
            admin.initialize(db, keyfile)
            key = keyfile.read_text().splitlines()[1].split()[-1]
            self.assertEqual(keyfile.stat().st_mode & 0o777, 0o600)
            def account(name):
                return server.handle(db, "register", {"name":name}, "")["token"]
            a,b = account("First"), account("Second")
            preferences = {"reader.appearance":"dark","remind.minute":"490"}
            server.handle(db, "settings", {"settings":preferences}, a)
            db.commit()
            with sqlite3.connect(path) as reopened:
                self.assertEqual(server.handle(reopened, "settings", {}, a)["settings"], preferences)
                self.assertIsNone(server.handle(reopened, "settings", {}, b)["settings"])
            with self.assertRaises(server.Problem):
                admin.manage(db, "list", {}, a, server.Problem)
            users = admin.manage(db, "list", {}, key, server.Problem)["users"]
            self.assertEqual(len(users),3)
            edit = dict(id=users[1]["id"], name="New name", enabled=False)
            admin.manage(db,"edit",edit,key,server.Problem)
            with self.assertRaises(server.Problem):
                server.handle(db,"profile",{},a)
            admin.manage(db,"edit",dict(edit,enabled=True),key,server.Problem)
            self.assertEqual(server.handle(db,"profile",{},a)["name"],"New name")
            self.assertEqual(server.handle(db,"profile",{},b)["name"],"Second")
