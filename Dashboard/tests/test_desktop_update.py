import base64
import hashlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import desktop_update as updater
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization


class SignedUpdateTests(unittest.TestCase):
    def setUp(self):
        self.key=Ed25519PrivateKey.generate()
        self.public=self.key.public_key().public_bytes(serialization.Encoding.PEM,serialization.PublicFormat.SubjectPublicKeyInfo)
        self.binary=b'MZtest-new-exe'
        self.release={'version':'2.1.1','platform':'windows-x64','file':'Dashboard-2.1.1.exe','size':len(self.binary),'sha256':hashlib.sha256(self.binary).hexdigest()}

    def envelope(self, release=None):
        payload=json.dumps(release or self.release).encode()
        return json.dumps({'payload':base64.b64encode(payload).decode(),'signature':base64.b64encode(self.key.sign(payload)).decode()}).encode()

    def test_valid_release_and_no_downgrade_comparison(self):
        with patch.object(updater,'open_release',return_value=io.BytesIO(self.envelope())):
            self.assertEqual(updater.read_manifest('http://mac/manifest.json',self.public),self.release)
        self.assertGreater(updater.version_tuple('2.10.0'),updater.version_tuple('2.9.9'))
        for bad in ('../x','2.1','2.1.1-patch',123):
            with self.assertRaises(ValueError):updater.version_tuple(bad)

    def test_modified_payload_and_wrong_key_are_rejected(self):
        envelope=json.loads(self.envelope())
        changed={**self.release,'sha256':'0'*64}
        envelope['payload']=base64.b64encode(json.dumps(changed).encode()).decode()
        for raw,key in ((json.dumps(envelope).encode(),self.public),(self.envelope(),Ed25519PrivateKey.generate().public_key().public_bytes(serialization.Encoding.PEM,serialization.PublicFormat.SubjectPublicKeyInfo))):
            with patch.object(updater,'open_release',return_value=io.BytesIO(raw)), self.assertRaises(ValueError):
                updater.read_manifest('http://mac/manifest.json',key)

    def test_signed_wrong_platform_and_traversal_are_rejected(self):
        for release in ({**self.release,'file':'../Dashboard.exe'},{**self.release,'platform':'macos'},{**self.release,'size':True}):
            with patch.object(updater,'open_release',return_value=io.BytesIO(self.envelope(release))),self.assertRaises(ValueError):
                updater.read_manifest('http://mac/manifest.json',self.public)

    def test_download_validates_size_hash_and_preserves_previous_staging(self):
        with tempfile.TemporaryDirectory() as folder:
            with patch.object(updater,'open_release',return_value=io.BytesIO(self.binary)):
                target=updater.stage_release('http://mac/manifest.json',self.release,folder)
            self.assertEqual(target.read_bytes(),self.binary)
            for corrupted in (b'MZshort',b'MZ' + b'x'*100,self.binary[:-1]+b'X'):
                with patch.object(updater,'open_release',return_value=io.BytesIO(corrupted)),self.assertRaises(ValueError):
                    updater.stage_release('http://mac/manifest.json',self.release,folder)
                self.assertEqual(target.read_bytes(),self.binary)
                self.assertFalse(target.with_suffix('.download').exists())

    def test_offline_check_leaves_running_app_usable(self):
        import threading
        done=threading.Event()
        original=threading.Thread
        threads=[]
        def create(*args,**kwargs):
            thread=original(*args,**kwargs);threads.append(thread);return thread
        manager=updater.UpdateManager('http://mac/manifest.json',lambda *args:done.set())
        with patch.object(updater,'read_manifest',side_effect=OSError('offline')),patch.object(updater.threading,'Thread',side_effect=create):
            manager.check();threads[0].join(timeout=3)
        self.assertFalse(manager.snapshot()['busy'])
        self.assertIsNone(manager.snapshot()['available'])
        self.assertFalse(done.is_set())
        self.assertIn('not available',manager.snapshot()['message'])


if __name__=='__main__':unittest.main()

class UpdateEndpointTests(unittest.TestCase):
    def test_actions_require_token_and_local_origin(self):
        from http.server import ThreadingHTTPServer
        import threading
        import urllib.request
        import urllib.error
        from types import SimpleNamespace
        import train_server as server
        calls=[]
        manager=SimpleNamespace(check=lambda:calls.append('check'),install=lambda:calls.append('install'),snapshot=lambda:{'supported':True,'current':'2.1.0'})
        httpd=ThreadingHTTPServer(('127.0.0.1',0),server.Handler)
        threading.Thread(target=httpd.serve_forever,daemon=True).start()
        def request(token=None,origin=None,action='check'):
            headers={'Content-Type':'application/json'}
            if token:headers['X-Dashboard-Token']=token
            if origin:headers['Origin']=origin
            req=urllib.request.Request(f'http://127.0.0.1:{httpd.server_port}/desktop/update',json.dumps({'action':action}).encode(),headers)
            try:
                with urllib.request.urlopen(req) as response:return response.status
            except urllib.error.HTTPError as error:
                error.close();return error.code
        try:
            with patch.object(updater,'ACTIVE',manager):
                self.assertEqual(request(),403)
                self.assertEqual(request(server.CALENDAR_TOKEN,'https://other.example'),403)
                self.assertEqual(calls,[])
                self.assertEqual(request(server.CALENDAR_TOKEN),200)
                self.assertEqual(request(server.CALENDAR_TOKEN,action='unknown'),400)
                self.assertEqual(calls,['check'])
        finally:httpd.shutdown();httpd.server_close()


class AccountMigrationTests(unittest.TestCase):
    def test_legacy_calendar_and_journal_move_without_plaintext_password(self):
        import types
        import icloud_calendar as calendar
        with tempfile.TemporaryDirectory() as directory:
            home=Path(directory)
            identity=hashlib.sha256(str((home/'Dashboard').resolve()).encode()).hexdigest()[:12]
            config_home=home/'accounts'
            old=config_home/identity/'icloud.json';old.parent.mkdir(parents=True)
            old.write_text(json.dumps({'username':'test@example.invalid','calendars':[{'name':'Test','url':'https://caldav.icloud.com/test/'}]}))
            old.with_name('created-events.json').write_text('{}')
            new=config_home/'windows-app'/'icloud.json'
            saved=[]
            backend=types.SimpleNamespace(get_password=lambda service,user:'test-secret',set_password=lambda *args:saved.append(args))
            with patch.object(calendar.sys,'platform','win32'),patch.object(calendar.sys,'frozen',True,create=True),patch.object(calendar.Path,'home',return_value=home),patch.object(calendar,'CONFIG_HOME',config_home),patch.object(calendar,'CONFIG_FILE',new),patch.object(calendar,'native_keyring',return_value=backend),patch.dict(sys.modules,{'keyring':types.SimpleNamespace()}):
                self.assertTrue(calendar.migrate_legacy())
                self.assertFalse(calendar.migrate_legacy())
            self.assertTrue(old.exists())
            self.assertTrue(new.exists())
            self.assertNotIn('test-secret',new.read_text())
            self.assertEqual(new.with_name('created-events.json').read_text(),'{}')
            self.assertEqual(saved[0][0],calendar.SERVICE)


class WindowsScriptEncodingTests(unittest.TestCase):
    def test_installer_uses_explicit_utf8_bom_for_windows_powershell(self):
        script=Path(__file__).resolve().parents[1]/'packaging/install-update.ps1'
        self.assertTrue(script.read_bytes().startswith(b'\xef\xbb\xbf'))

class InstallerPreflightTests(unittest.TestCase):
    def test_parser_failure_keeps_app_running_without_starting_installer(self):
        import types
        with tempfile.TemporaryDirectory() as directory:
            home=Path(directory);(home/'updates').mkdir()
            with patch.object(updater.sys,'platform','win32'),patch.object(updater.sys,'frozen',True,create=True),patch.object(updater,'data_home',return_value=home),patch.object(updater.subprocess,'CREATE_NO_WINDOW',0,create=True),patch.object(updater.subprocess,'run',return_value=types.SimpleNamespace(returncode=1)),patch.object(updater.subprocess,'Popen') as start:
                with self.assertRaisesRegex(RuntimeError,'Keep running'):
                    updater.launch_installer(home/'candidate.exe',{'version':'2.1.2','sha256':'0'*64})
                start.assert_not_called()
            self.assertTrue((home/'updates/install-update.ps1').read_bytes().startswith(b'\xef\xbb\xbf'))
