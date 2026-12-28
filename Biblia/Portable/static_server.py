"""Small static server for the standalone, offline-capable Biblia web app."""
import argparse
import mimetypes
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class BibliaHandler(SimpleHTTPRequestHandler):
    def list_directory(self, path):
        self.send_error(404)

    def log_message(self, format, *args):
        return


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--directory", type=Path, default=Path("/app/web"))
    parser.add_argument("--bind", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    mimetypes.add_type("application/manifest+json", ".webmanifest")
    handler = lambda *a, **kw: BibliaHandler(*a, directory=str(args.directory), **kw)
    server = ThreadingHTTPServer((args.bind, args.port), handler)
    server.serve_forever()
