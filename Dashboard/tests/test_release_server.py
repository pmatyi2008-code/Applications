from pathlib import Path
import sys
import tempfile
import threading
import unittest
import urllib.request
import urllib.error
from http.server import ThreadingHTTPServer
sys.path.insert(0,str(Path(__file__).resolve().parents[1] / 'tools'))
from release_server import handler_for


class ReleaseServerTests(unittest.TestCase):
    def test_only_explicit_release_files_are_exposed(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            (root/'manifest.json').write_text('{}')
            (root/'Dashboard-2.1.0.exe').write_bytes(b'MZtest')
            (root/'private.txt').write_text('private')
            server=ThreadingHTTPServer(('127.0.0.1',0),handler_for(root))
            threading.Thread(target=server.serve_forever,daemon=True).start()
            base=f'http://127.0.0.1:{server.server_port}'
            try:
                for name in ('health','manifest.json','Dashboard-2.1.0.exe'):
                    with urllib.request.urlopen(base+'/'+name) as response:self.assertEqual(response.status,200)
                for name in ('','private.txt','../private.txt','%2e%2e/private.txt','release_server.py'):
                    with self.assertRaises(urllib.error.HTTPError) as error:urllib.request.urlopen(base+'/'+name)
                    self.assertEqual(error.exception.code,404)
                request=urllib.request.Request(base+'/manifest.json',b'write',method='POST')
                with self.assertRaises(urllib.error.HTTPError) as error:urllib.request.urlopen(request)
                self.assertEqual(error.exception.code,501)
                self.assertEqual((root/'manifest.json').read_text(),'{}')
            finally:server.shutdown();server.server_close()
