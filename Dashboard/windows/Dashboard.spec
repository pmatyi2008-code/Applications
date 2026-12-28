from pathlib import Path
import sys
import re
from PyInstaller.utils.hooks import collect_all

root = Path(SPECPATH).parent
app_version = re.search(r"^VERSION = '([^']+)'", (root / 'desktop_update.py').read_text(), re.MULTILINE).group(1)
datas = [(str(root / name), '.') for name in (
    'dashboard.html', 'king_james.json',
    'reading_plan.json', 'BIBLE_JSON_LICENSE.txt', 'SOURCES.txt')]
for name in ('client.html', 'server.py', 'knowledge.py', 'requirements.txt', 'prepare_models.py'):
    datas.append((str(root / 'assistant' / name), 'assistant'))
for name in ('actions.py', 'routing.py'):
    datas.append((str(root / 'assistant' / name), 'assistant'))
for name in ('install-update.ps1', 'release-public.pem'):
    datas.append((str(root / 'packaging' / name), 'packaging'))
for asset in (root / 'bible_extension').iterdir():
    if asset.is_file():
        datas.append((str(asset), 'bible_extension'))
binaries = []
hiddenimports = ['keyring.backends.Windows', 'win32timezone'] if sys.platform == 'win32' else ['keyring.backends.macOS']
for package in ('caldav', 'icalendar', 'recurring_ical_events', 'tzdata', 'keyring'):
    data, binary, hidden = collect_all(package)
    datas += data
    binaries += binary
    hiddenimports += [h for h in hidden if '.test' not in h]
a = Analysis([str(root / 'dashboard_app.py')], pathex=[str(root)],
             binaries=binaries, datas=datas, hiddenimports=hiddenimports)
pyz = PYZ(a.pure)
if sys.platform == 'darwin':
    exe = EXE(pyz, a.scripts, [], exclude_binaries=True, name='Dashboard', console=False, upx=False)
    coll = COLLECT(exe, a.binaries, a.datas, name='Dashboard', strip=False, upx=False)
    app = BUNDLE(coll, name='Dashboard.app', bundle_identifier='hu.privatedashboard.desktop',
                 info_plist={'CFBundleShortVersionString': app_version, 'NSHighResolutionCapable': True,
                             'NSMicrophoneUsageDescription': 'Voice commands require microphone access.'})
else:
    exe = EXE(pyz, a.scripts, a.binaries, a.datas, name='Dashboard',
              console=False, debug=False, strip=False, upx=False)
