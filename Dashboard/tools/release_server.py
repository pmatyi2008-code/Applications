"""Read-only release server. Exposes only explicit release files, never Documents."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import ipaddress
import json
from pathlib import Path
import re
from urllib.parse import unquote, urlsplit


def handler_for(directory):
    root = Path(directory).resolve()
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if not ipaddress.ip_address(self.client_address[0]).is_private:
                return self.send_error(403)
            name = unquote(urlsplit(self.path).path).lstrip('/')
            if name == 'health':
                raw = json.dumps({'service': 'dashboard-releases-v1'}).encode()
                self.send_response(200)
                self.send_header('Content-Type', 'application/json')
                self.send_header('Content-Length', str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)
                return
            if not re.fullmatch(r'manifest\.json|Dashboard-\d+\.\d+\.\d+\.(?:exe|dmg)', name):
                return self.send_error(404)
            target = (root / name).resolve()
            if target.parent != root or not target.is_file():
                return self.send_error(404)
            try:
                with target.open('rb') as source:
                    self.send_response(200)
                    self.send_header('Content-Type', 'application/json' if name.endswith('.json') else 'application/octet-stream')
                    self.send_header('Content-Length', str(target.stat().st_size))
                    self.send_header('Cache-Control', 'no-store')
                    self.end_headers()
                    while chunk := source.read(1024 * 1024):
                        self.wfile.write(chunk)
            except (BrokenPipeError, ConnectionResetError):
                pass
        def log_message(self, *args):
            pass
    return Handler


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--directory', required=True)
    parser.add_argument('--port', type=int, default=18776)
    args = parser.parse_args()
    ThreadingHTTPServer(('0.0.0.0', args.port), handler_for(args.directory)).serve_forever()
