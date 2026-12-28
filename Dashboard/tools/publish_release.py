"""Publish verified EXE/DMG files; the signing key stays in the Mac OS vault."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import shutil
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from desktop_update import VERSION, version_tuple


def publish(exe, dmg, directory, version=VERSION):
    import keyring
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    from cryptography.hazmat.primitives import serialization
    version_tuple(version)
    raw = keyring.get_password('PrivateDashboard.ReleaseSigning', 'ed25519')
    if not raw:
        raise RuntimeError('The expenditure signature key is not available in the system’s password dictionary.')
    key = Ed25519PrivateKey.from_private_bytes(base64.b64decode(raw))
    public = Path(__file__).resolve().parent.parent / 'packaging/release-public.pem'
    if key.public_key().public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo) != public.read_bytes():
        raise RuntimeError('The expenditure key is different from the application control key.')
    target = Path(directory)
    target.mkdir(parents=True, exist_ok=True)
    exe = Path(exe)
    if exe.read_bytes()[:2] != b'MZ':
        raise ValueError('Windows release is not EXE.')
    release = dict(version=version, platform='windows-x64', file=f'Dashboard-{version}.exe',
                   sha256=hashlib.sha256(exe.read_bytes()).hexdigest(), size=exe.stat().st_size)
    for source, name in ((exe, release['file']), (Path(dmg), f'Dashboard-{version}.dmg')):
        partial = target / (name + '.new')
        shutil.copy2(source, partial)
        partial.replace(target / name)
    payload = json.dumps(release, sort_keys=True, separators=(',', ':')).encode()
    envelope = dict(payload=base64.b64encode(payload).decode(), signature=base64.b64encode(key.sign(payload)).decode())
    partial = target / 'manifest.json.new'
    partial.write_text(json.dumps(envelope), encoding='utf-8')
    partial.replace(target / 'manifest.json')  # Publish the pointer only after both files exist.
    print('Publication:', version, target)


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('--exe', default='dist/Dashboard.exe')
    p.add_argument('--dmg', default='dist/Dashboard-macOS-arm64.dmg')
    p.add_argument('--directory', default=str(Path.home() / 'Documents/Dashboard-frissitesek'))
    p.add_argument('--version', default=VERSION)
    a = p.parse_args()
    publish(a.exe, a.dmg, a.directory, a.version)
