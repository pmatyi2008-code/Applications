import copy
import sqlite3
import tempfile
import unittest
from pathlib import Path

from CommunityServer import server


class EmailAccounts(unittest.TestCase):
    def setUp(self):
        folder=tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path=Path(folder.name)/"db"
        server.setup(path)
        self.db=sqlite3.connect(path)
        self.addCleanup(self.db.close)
        self.state={"journal":{"version":1,"history":[],"records":{},"planDays":{"john":[0]}},"preferences":{"edition":"KJV"}}
        self.login={"email":" Reader@example.invalid ","password":"test-" + "x" * 12}
        self.first=self.call("signup",dict(self.login,initial=self.state))

    def call(self,action,data,token=""):
        with self.db:
            return server.handle(self.db,action,data,token)

    def test_two_devices(self):
        second=self.call("signin",dict(self.login,email="reader@example.invalid"))
        self.assertEqual(second["snapshot"],self.state)
        self.assertNotEqual(second["token"],self.first["token"])
        a=copy.deepcopy(self.state)
        b=copy.deepcopy(self.state)
        a["journal"]["records"]["John/1/1"]={"comment":"jegyzet"}
        b["journal"]["planDays"]["john"].append(1)
        for state,session in [(a,self.first),(b,second)]:
            result=self.call("backup",dict(snapshot=state,base=self.state,revision=1),session["token"])
        self.assertEqual(result["snapshot"]["journal"]["records"],a["journal"]["records"])
        self.assertEqual(result["snapshot"]["journal"]["planDays"],b["journal"]["planDays"])
        self.call("signout",{},self.first["token"])
        with self.assertRaises(server.Problem): self.call("backup",{},self.first["token"])
        self.assertEqual(self.call("signin",self.login)["snapshot"],result["snapshot"])
        self.assertEqual(self.call("backup",{},second["token"])["snapshot"],result["snapshot"])

    def test_isolation(self):
        with self.assertRaises(server.Problem): self.call("signup",dict(self.login,initial=self.state))
        with self.assertRaises(server.Problem): self.call("signin",dict(self.login,password="rossz"))
        other=self.call("signup",dict(self.login,email="other@example.invalid",initial=self.state))
        more=copy.deepcopy(self.state)
        more["preferences"]["reader.appearance"]="dark"
        self.call("backup",dict(snapshot=more,revision=1),other["token"])
        self.assertEqual(self.call("backup",{},self.first["token"])["snapshot"],self.state)
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM users").fetchone()[0],2)
