"""Add only the AI feature to another existing dashboard checkout."""
from datetime import datetime
from pathlib import Path
import re
import shutil
import sys

source = Path(__file__).resolve().parents[1]
target = Path(sys.argv[1]).resolve()
backup = target / ('backup-before-ai-' + datetime.now().strftime('%Y%m%d-%H%M%S'))
backup.mkdir()
for name in ('dashboard.html', 'train_server.py', 'StartDashboard.command'):
    shutil.copy2(target / name, backup / name)
server = (target / 'train_server.py').read_text()
reference = (source / 'train_server.py').read_text()
if '    def do_POST(self):' not in server:
    post = reference.split('    def do_POST(self):', 1)[1].split('    def send_private(', 1)[0]
    server = server.replace('    def do_GET(self):', '    def do_POST(self):' + post + '    def do_GET(self):', 1)
if 'import os\n' not in server:
    server = server.replace('import json\n', 'import json\nimport os\n', 1)
if 'url.path == "/assistant/"' not in server:
    server = server.replace('        elif url.path == "/passage":', '        elif url.path == "/assistant/":\n            self.send_body(Path(__file__).with_name("assistant").joinpath("client.html").read_bytes(),\n                           content_type="text/html; charset=utf-8")\n        elif url.path == "/passage":', 1)
compile(server, str(target / 'train_server.py'), 'exec')
(target / 'train_server.py').write_text(server)
html = (target / 'dashboard.html').read_text()
reference_html = (source / 'dashboard.html').read_text()
if 'id="ai-open"' not in html:
    button = re.search(r'<button type="button" id="ai-open".*?</button>', reference_html)[0]
    html = html.replace('<h2 id="srvTitle">Proxmox</h2>', '<div style="display:flex;align-items:baseline;justify-content:space-between;gap:10px;flex-wrap:wrap;margin-bottom:12px"><h2 id="srvTitle" style="margin:0">Proxmox</h2>' + button + '</div>', 1)
    assert 'id="ai-open"' in html
if 'id="ai-dialog"' not in html:
    feature = '<dialog id="ai-dialog"' + reference_html.split('<dialog id="ai-dialog"', 1)[1].split('</body>', 1)[0]
    html = html.replace('</body>', feature + '</body>', 1)
(target / 'dashboard.html').write_text(html)
(target / 'assistant').mkdir(exist_ok=True)
shutil.copy2(source / 'assistant/client.html', target / 'assistant/client.html')
launcher = (target / 'StartDashboard.command').read_text()
if 'export LOCAL_AI_URL=' not in launcher:
    launcher = launcher.replace('(sleep 2;', 'export LOCAL_AI_URL="${LOCAL_AI_URL:-http://127.0.0.1:8770}"\n(sleep 2;', 1)
(target / 'StartDashboard.command').write_text(launcher)
print('AI feature installed. Backup:', backup)
