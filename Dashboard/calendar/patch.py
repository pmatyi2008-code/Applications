from pathlib import Path
ROOT = Path(__file__).resolve().parent.parent


def patch_html(source):
    if 'id="calendarstrip"' in source:
        return source
    markup=(ROOT/'calendar/calendar.html').read_text()
    strip,dialog=markup.split('<dialog id="calendardialog"',1)
    source=source.replace('</main>',strip+'\n</main>',1)
    source=source.replace('<script>','<dialog id="calendardialog"'+dialog+'\n<script>',1)
    source=source.replace('</style>',(ROOT/'calendar/calendar.css').read_text()+'\n</style>',1)
    source=source.replace('tick(); refreshAll();',(ROOT/'calendar/calendar.js').read_text()+'\n\ntick(); refreshAll();',1)
    source=source.replace("$('#weekdialog')?.open?$('#weekdialog'):document.body", "$('#weekdialog')?.open?$('#weekdialog'):$('#calendardialog')?.open?$('#calendardialog'):document.body")
    return source


def patch_server(source):
    if 'CALENDAR_TOKEN = ' in source:
        return source
    source=source.replace('import gzip\n','import gzip\nimport secrets\n',1)
    marker='class Handler(BaseHTTPRequestHandler):'
    before='''CALENDAR_TOKEN = secrets.token_urlsafe(32)


def calendar_same_origin(handler):
    host = handler.headers.get("Host", "")
    try:
        if urllib.parse.urlsplit("http://" + host).hostname not in ("127.0.0.1", "localhost", "::1"):
            return False
    except ValueError:
        return False
    origin = handler.headers.get("Origin")
    return not origin or origin == "http://" + host


'''
    source=source.replace(marker,before+marker,1)
    marker='    def do_GET(self):\n'
    methods='''    def send_private(self, body, status=200, content_type="application/json; charset=utf-8"):
        if not isinstance(body, bytes):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "frame-ancestors 'self'")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def calendar_request(self, url):
        token = self.headers.get("X-Dashboard-Token", "")
        if not calendar_same_origin(self) or not secrets.compare_digest(token, CALENDAR_TOKEN):
            return self.send_private({"error": "Private calendar is only available from the local dashboard."}, 403)
        try:
            import icloud_calendar
            params = urllib.parse.parse_qs(url.query)
            result = icloud_calendar.calendar_data(params.get("start", [""])[0], params.get("end", [""])[0],
                                                   params.get("refresh", [""])[0] == "1")
            self.send_private(result)
        except ValueError:
            self.send_private({"error": "Invalid date range. Up to 62 days may be requested."}, 400)
        except Exception:
            self.send_private({"error": "The calendar cannot be loaded. Run the Naptar _ beallitas.Command file and then start Dashboard _ inctas.Command."}, 503)

'''
    source=source.replace(marker,methods+marker,1)
    source=source.replace('''        if url.path == "/":
''','''        if url.path == "/calendar":
            return self.calendar_request(url)
        if url.path == "/":
''',1)
    old='''                self.send_body(Path(__file__).with_name("dashboard.html").read_bytes(),
                               content_type="text/html; charset=utf-8")'''
    new='''                if not calendar_same_origin(self):
                    return self.send_private({"error": "Only local access allowed."}, 403)
                html = Path(__file__).with_name("dashboard.html").read_bytes()
                self.send_private(html.replace(b"__CALENDAR_SESSION_TOKEN__", CALENDAR_TOKEN.encode()),
                                  content_type="text/html; charset=utf-8")'''
    assert old in source
    return source.replace(old,new,1)


if __name__=='__main__':
    for name,patch in [('dashboard.html',patch_html),('train_server.py',patch_server)]:
        file=ROOT/name
        file.write_text(patch(file.read_text()))
