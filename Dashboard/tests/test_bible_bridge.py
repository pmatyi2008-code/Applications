import io
import json
from pathlib import Path
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch
import urllib.request
import urllib.error
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import bible_bridge as bridge
import train_server as server

ORIGIN='chrome-extension://'+'a'*32
SAMPLE={'profile_url':'https://www.bible.com/users/test-user/reading-plans','plans':[{'name':'Test plan','day':3,'total':30,'url':'https://www.bible.com/users/test-user/reading-plans/123-test-plan/subscription/123456/day/3'}]}

class BridgeTests(unittest.TestCase):
    def setUp(self):
        self.folder=tempfile.TemporaryDirectory()
        self.patch=patch.object(bridge,'data_home',return_value=Path(self.folder.name));self.patch.start();bridge.PAIR=None
    def tearDown(self):self.patch.stop();self.folder.cleanup()
    def connect(self):return bridge.pair(bridge.make_pairing()['code'],ORIGIN)['token']
    def test_pairing_is_expiring_single_use_and_origin_bound(self):
        code=bridge.make_pairing()['code']
        for origin in ('https://evil.example','null','chrome-extension://not-a-valid-id'):
            with self.assertRaises(PermissionError):bridge.pair(code,origin)
        token=bridge.pair(code,ORIGIN)['token']
        with self.assertRaises(PermissionError):bridge.pair(code,ORIGIN)
        with self.assertRaises(PermissionError):bridge.receive(SAMPLE,token,'chrome-extension://'+'b'*32)
        with self.assertRaises(PermissionError):bridge.receive(SAMPLE,'wrong',ORIGIN)
        code=bridge.make_pairing()['code'];bridge.PAIR['expires']=0
        with self.assertRaises(PermissionError):bridge.pair(code,ORIGIN)
    def test_progress_follows_received_day_not_dates_and_no_secrets_in_snapshot(self):
        bridge.import_snapshot(SAMPLE)
        self.assertEqual(bridge.snapshot()['source'],'import')
        token=self.connect();bridge.receive(SAMPLE,token,ORIGIN)
        value=bridge.snapshot();self.assertEqual(value['plans'][0]['day'],3);self.assertNotIn('token',value);self.assertNotIn('origin',value)
        newer=json.loads(json.dumps(SAMPLE));newer['plans'][0]['day']=7;newer['plans'][0]['url']=newer['plans'][0]['url'].replace('/day/3','/day/7')
        bridge.receive(newer,token,ORIGIN);self.assertEqual(bridge.snapshot()['plans'][0]['day'],7)
        bridge.disconnect()
        with self.assertRaises(PermissionError):bridge.receive(SAMPLE,token,ORIGIN)
        self.assertEqual(bridge.snapshot()['plans'][0]['day'],7)
    def test_account_changes_need_new_pairing(self):
        token=self.connect();bridge.receive(SAMPLE,token,ORIGIN)
        other=json.loads(json.dumps(SAMPLE));other['profile_url']=other['profile_url'].replace('test-user','another-user');other['plans'][0]['url']=other['plans'][0]['url'].replace('test-user','another-user')
        with self.assertRaises(PermissionError):bridge.receive(other,token,ORIGIN)
        token=self.connect();bridge.receive(other,token,ORIGIN)
        self.assertIn('another-user',bridge.snapshot()['profile_url'])
    def test_invalid_payload_never_overwrites_last_sync(self):
        token=self.connect();bridge.receive(SAMPLE,token,ORIGIN)
        for field,value in (('day',True),('total',1),('url','https://evil.example/'),('name','')):
            bad=json.loads(json.dumps(SAMPLE));bad['plans'][0][field]=value
            with self.assertRaises(ValueError):bridge.receive(bad,token,ORIGIN)
            self.assertEqual(bridge.snapshot()['plans'][0]['day'],3)
        empty={**SAMPLE,'plans':[]};bridge.receive(empty,token,ORIGIN);self.assertEqual(bridge.snapshot()['plans'],[])
    def test_packaged_extension_has_no_personal_state_or_cookie_permission(self):
        import zipfile
        with zipfile.ZipFile(io.BytesIO(bridge.extension_zip())) as archive:
            manifest=json.loads(archive.read('Dashboard-Bible-Bridge/manifest.json'))
            self.assertNotIn('cookies',manifest['permissions']);self.assertNotIn('tabs',manifest['permissions'])
            self.assertNotIn('private-account@example.invalid',b''.join(archive.read(n) for n in archive.namelist()).decode())

class BridgeEndpointTests(unittest.TestCase):
    setUp=BridgeTests.setUp
    tearDown=BridgeTests.tearDown
    def test_local_token_extension_pair_and_sync_cors(self):
        httpd=server.ThreadingHTTPServer(('127.0.0.1',0),server.Handler);threading.Thread(target=httpd.serve_forever,daemon=True).start()
        base=f'http://127.0.0.1:{httpd.server_port}'
        def request(path,body=None,headers=None,method=None):
            req=urllib.request.Request(base+path,None if body is None else json.dumps(body).encode(),headers or {},method=method)
            try:
                with urllib.request.urlopen(req) as response:return response.status,dict(response.headers),response.read()
            except urllib.error.HTTPError as error:
                with error:return error.code,dict(error.headers),error.read()
        try:
            self.assertEqual(request('/bible/plans')[0],403)
            self.assertEqual(request('/bible/bridge/pair',{'code':'wrong'},{'Origin':'https://evil.example'})[0],403)
            dashboard={'X-Dashboard-Token':server.CALENDAR_TOKEN}
            status,_,raw=request('/bible/pairing',{},dashboard);self.assertEqual(status,200)
            code=json.loads(raw)['code'];status,headers,raw=request('/bible/bridge/pair',{'code':code},{'Origin':ORIGIN})
            self.assertEqual(status,200);self.assertEqual(headers['Access-Control-Allow-Origin'],ORIGIN)
            token=json.loads(raw)['token']
            self.assertEqual(request('/bible/bridge/sync',SAMPLE,{'Origin':ORIGIN,'X-Bible-Bridge-Token':token})[0],200)
            status,_,raw=request('/bible/plans',headers=dashboard);self.assertEqual(json.loads(raw)['plans'][0]['day'],3)
            self.assertNotIn(token,raw.decode())
            status,headers,_=request('/bible/bridge/sync',headers={'Origin':ORIGIN},method='OPTIONS');self.assertEqual(status,204);self.assertEqual(headers['Access-Control-Allow-Origin'],ORIGIN)
        finally:httpd.shutdown();httpd.server_close()

if __name__=='__main__':unittest.main()

class CompletionTests(BridgeTests):
    def ready(self):
        token=self.connect()
        bridge.receive({**SAMPLE,'completion_version':1},token,ORIGIN)
        return token
    def test_completion_requires_updated_paired_bridge_and_valid_user_intent(self):
        bridge.import_snapshot(SAMPLE)
        with self.assertRaises(PermissionError):bridge.request_completion('123456',3)
        token=self.ready()
        for identity,day in [('wrong',3),('123456',0),('123456',True),('123456',31)]:
            with self.assertRaises(ValueError):bridge.request_completion(identity,day)
        first=bridge.request_completion('123456',3)
        self.assertEqual(first['id'],bridge.request_completion('123456',3)['id'])
        with self.assertRaises(ValueError):bridge.request_completion('123456',4)
        with self.assertRaises(PermissionError):bridge.claim_completion('wrong',ORIGIN)
        job=bridge.claim_completion(token,ORIGIN)['job']
        self.assertTrue(job['url'].endswith('/day/3'))
        self.assertIsNone(bridge.claim_completion(token,ORIGIN)['job'])
        self.assertNotIn('receipt',bridge.snapshot()['completion'])
        bad={**job,'verified':True,'done':True,'url':job['url'].replace('/day/3','/day/4')}
        with self.assertRaises(ValueError):bridge.finish_completion(bad,token,ORIGIN)
        bridge.finish_completion({**job,'verified':False,'done':True},token,ORIGIN)
        self.assertFalse(bridge.snapshot().get('day_states'))
        bridge.request_completion('123456',3);job=bridge.claim_completion(token,ORIGIN)['job']
        bridge.finish_completion({**job,'verified':True,'done':True},token,ORIGIN)
        snap=bridge.snapshot();self.assertTrue(snap['day_states']['123456']['3']['done'])
        self.assertEqual(snap['plans'][0]['day'],3) # Never guess the next day.
        self.assertNotIn('receipt',json.dumps(snap));self.assertNotIn(token,json.dumps(snap))
    def test_expiry_repair_and_disconnect_never_replay_writes(self):
        token=self.ready();bridge.request_completion('123456',3)
        state=bridge.load();state['completion']['expires']=0;bridge.save(state)
        self.assertIsNone(bridge.claim_completion(token,ORIGIN)['job'])
        self.assertEqual(bridge.snapshot()['completion']['status'],'error')
        bridge.request_completion('123456',3)
        bridge.pair(bridge.make_pairing()['code'],ORIGIN)
        self.assertIsNone(bridge.snapshot()['completion'])
        self.assertFalse(bridge.snapshot()['completion_supported'])
        bridge.disconnect();self.assertFalse(bridge.snapshot()['paired'])
