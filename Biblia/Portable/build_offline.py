"""Create an atomic, content-addressed inventory for the web app."""
import hashlib
import json
from pathlib import Path
web = Path(__file__).resolve().parent / 'web'
assets = {}
for path in sorted(web.rglob('*')):
    if path.is_file() and not any(p.startswith('.') for p in path.relative_to(web).parts) and path.name not in ('sw.js','offline-index.json'):
        content = path.read_bytes()
        assets[path.relative_to(web).as_posix()] = [hashlib.sha256(content).hexdigest(), len(content)]
inventory = json.dumps(assets,separators=(',',':')).encode()
(web/'offline-index.json').write_bytes(inventory)
worker = (web.parent/'service-worker.js').read_text()
revision = hashlib.sha256(inventory + worker.encode()).hexdigest()[:20]
(web/'sw.js').write_text(worker.replace('__REVISION__',revision))
print(f'{len(assets)} file, {sum(x[1] for x in assets.values())/1e6:.1f} MB, {revision}')
