#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -m venv .mac-build-venv
.mac-build-venv/bin/python -m pip install -r calendar/requirements.txt 'pyinstaller==6.22.0'
.mac-build-venv/bin/python -m PyInstaller --noconfirm --clean windows/Dashboard.spec
result="$PWD/dist/macos-self-test.txt"
rm -f "$result"
dist/Dashboard.app/Contents/MacOS/Dashboard --self-test "$result"
test "$(cat "$result")" = OK
rm "$result"
staging=$(mktemp -d /private/tmp/dashboard-dmg.XXXXXX)
trap 'rm -rf "$staging"' EXIT
cp -R dist/Dashboard.app "$staging/"
ln -s /Applications "$staging/Applications"
cp README.md "$staging/README.md"
hdiutil create -volname Dashboard -srcfolder "$staging" -ov -format UDZO "dist/Dashboard-macOS-$(uname -m).dmg"
