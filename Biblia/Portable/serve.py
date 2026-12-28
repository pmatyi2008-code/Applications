"""Serve the private offline reader on this computer and relay account requests."""
import argparse
import http.client
import json
import ssl
import threading
import webbrowser
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
ACTIONS = set('signup signin backup signout profile settings create join progress sync rooms'.split())


class ReaderServer(ThreadingHTTPServer):
    request_queue_size = 64
    daemon_threads = True


class ReaderHandler(SimpleHTTPRequestHandler):
    def valid_host(self):
        if self.headers.get('Host') != self.server.authority:
            self.send_error(403)
            return False
        return True

    def do_GET(self):
        if self.valid_host():
            super().do_GET()

    def do_HEAD(self):
        if self.valid_host():
            super().do_HEAD()

    def list_directory(self, path):
        self.send_error(404)

    def log_request(self, code='-', size='-'):
        if str(code)[:1] in ('4','5'):
            super().log_request(code,size)

    def do_POST(self):
        if not self.valid_host():
            return
        if (self.headers.get('Origin') != 'http://' + self.server.authority
                or self.path not in {'/v1/'+a for a in ACTIONS}
                or self.headers.get_content_type() != 'application/json'):
            self.send_error(403)
            return
        try:
            size = int(self.headers.get('Content-Length', '0'))
        except ValueError:
            size = 0
        if not 0 < size <= 8 * 1024 * 1024:
            self.send_error(413)
            return
        headers = {'Content-Type':'application/json'}
        if self.headers.get('Authorization'):
            headers['Authorization'] = self.headers['Authorization']
        conn = http.client.HTTPSConnection(self.server.upstream,8764,context=self.server.tls,timeout=10)
        try:
            conn.request('POST',self.path,self.rfile.read(size),headers=headers)
            response = conn.getresponse()
            status, body = response.status, response.read()
        except OSError:
            status, body = 503, json.dumps({'error':'Private Bible server is not available. Check your home network or Tailscale connection.'}).encode()
        finally:
            conn.close()
        self.send_response(status)
        self.send_header('Content-Type','application/json')
        self.send_header('Cache-Control','no-store')
        self.send_header('Content-Length',str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == '__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--port',type=int,default=8766)
    parser.add_argument('--lan',action='store_true')
    parser.add_argument('--open',action='store_true')
    args=parser.parse_args()
    handler=partial(ReaderHandler,directory=str(HERE/'web'))
    address='127.0.0.1'
    with ReaderServer((address,args.port),handler) as server:
        server.authority=f'{address}:{server.server_port}'
        server.upstream='127.0.0.1' if args.lan else '127.0.0.2'
        server.tls=ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        ca=HERE/'Biblia-CA.cer'
        if not ca.exists():
            ca=HERE.parent/'Biblia/Biblia-CA.cer'
        server.tls.load_verify_locations(cadata=ca.read_bytes())
        url='http://'+server.authority+'/'
        print('Bible · '+url,flush=True)
        if args.open:
            threading.Timer(.3,webbrowser.open,args=(url,)).start()
        server.serve_forever()
