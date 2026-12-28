"""Signed, manually installed desktop releases from a the owner's Mac release folder."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import threading
import urllib.request
from urllib.parse import urljoin, urlsplit
from app_config import data_home

VERSION = '2.2.2'
DEFAULT_SOURCE = 'http://127.0.0.1:18776/manifest.json'
RESOURCES = Path(__file__).resolve().parent
MAX_EXE = 250 * 1024 * 1024
ACTIVE = None


def version_tuple(value):
    if not isinstance(value, str) or not re.fullmatch(r'\d{1,5}\.\d{1,5}\.\d{1,5}', value):
        raise ValueError('Invalid expenditure version.')
    return tuple(map(int, value.split('.')))


def open_release(url):
    parsed = urlsplit(url)
    if parsed.scheme not in ('http', 'https') or not parsed.hostname or parsed.username or parsed.password:
        raise ValueError('Invalid update address.')
    response = urllib.request.urlopen(urllib.request.Request(url, headers={'Cache-Control': 'no-cache'}), timeout=10)
    final = urlsplit(response.geturl())
    if (final.scheme, final.netloc) != (parsed.scheme, parsed.netloc):
        response.close()
        raise ValueError('The update storage site has been transferred to another server.')
    return response


def read_manifest(source, public_key=None):
    from cryptography.hazmat.primitives.serialization import load_pem_public_key
    from cryptography.exceptions import InvalidSignature
    with open_release(source) as stream:
        raw = stream.read(65537)
    if len(raw) > 65536:
        raise ValueError('Too large a list of expenditure.')
    try:
        envelope = json.loads(raw)
        payload = base64.b64decode(envelope['payload'], validate=True)
        signature = base64.b64decode(envelope['signature'], validate=True)
        key = load_pem_public_key(public_key or (RESOURCES / 'packaging/release-public.pem').read_bytes())
        key.verify(signature, payload)
        release = json.loads(payload)
        version_tuple(release['version'])
        if release['platform'] != 'windows-x64':
            raise ValueError()
        if not re.fullmatch(r'Dashboard-\d+\.\d+\.\d+\.exe', release['file']):
            raise ValueError()
        if not re.fullmatch(r'[0-9a-f]{64}', release['sha256']):
            raise ValueError()
        if type(release['size']) is not int or not 2 <= release['size'] <= MAX_EXE:
            raise ValueError()
        return release
    except (KeyError, TypeError, ValueError, InvalidSignature) as error:
        raise ValueError('The digital signature or data of the release are incorrect.') from error


def stage_release(source, release, home=None):
    home = Path(home) if home else data_home()
    destination = home / 'updates' / release['version'] / 'Dashboard.exe'
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial = destination.with_suffix('.download')
    digest, count = hashlib.sha256(), 0
    try:
        with open_release(urljoin(source, release['file'])) as incoming, partial.open('wb') as output:
            while chunk := incoming.read(1024 * 1024):
                count += len(chunk)
                if count > release['size']:
                    raise ValueError('The size of the update is wrong.')
                digest.update(chunk)
                output.write(chunk)
        if count != release['size'] or digest.hexdigest() != release['sha256']:
            raise ValueError('The downloaded update is damaged or incomplete.')
        with partial.open('rb') as stream:
            if stream.read(2) != b'MZ':
                raise ValueError('Update is not Windows program.')
        partial.replace(destination)
        return destination
    finally:
        partial.unlink(missing_ok=True)


def launch_installer(staged, release):
    if sys.platform != 'win32' or not getattr(sys, 'frozen', False):
        raise RuntimeError('The automatic replacement can be used in Windows EXE.')
    script = data_home() / 'updates' / 'install-update.ps1'
    script.write_text((RESOURCES / 'packaging/install-update.ps1').read_text(encoding='utf-8-sig'), encoding='utf-8-sig')
    env = os.environ.copy()
    # A fresh one-file EXE must extract its own bundled libraries.
    env['PYINSTALLER_RESET_ENVIRONMENT'] = '1'
    for key in list(env):
        if key.startswith('_PYI_'):
            env.pop(key, None)
    env['DASHBOARD_INSTALL_SCRIPT'] = str(script)
    validation = subprocess.run([
        'powershell.exe', '-NoProfile', '-Command',
        "$errors=$null; [System.Management.Automation.Language.Parser]::ParseFile($env:DASHBOARD_INSTALL_SCRIPT,[ref]$null,[ref]$errors)|Out-Null; if($errors){exit 1}"],
        env=env, capture_output=True, timeout=15, creationflags=subprocess.CREATE_NO_WINDOW)
    if validation.returncode:
        raise RuntimeError('The refresher cannot be started. Dashboard continues to run.')
    return subprocess.Popen([
        'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
        '-File', str(script), '-ParentPid', str(os.getpid()), '-Target', str(Path(sys.executable).resolve()),
        '-Staged', str(staged), '-ExpectedHash', release['sha256'], '-Version', release['version'],
        '-ResultPath', str(data_home() / 'updates' / 'last-result.json')], env=env,
        creationflags=subprocess.CREATE_NO_WINDOW, close_fds=True)


class UpdateManager:
    def __init__(self, source, ready):
        self.source, self.ready = source, ready
        self.lock = threading.Lock()
        self.candidate = None
        self.state = dict(current=VERSION, available=None, busy=False, supported=sys.platform == 'win32' and bool(getattr(sys, 'frozen', False)),
                          message='Update Check…')

    def snapshot(self):
        with self.lock:
            return dict(self.state)

    def _start(self, install):
        with self.lock:
            if self.state['busy']:
                return
            self.state.update(busy=True, message='Download and check update…' if install else 'Update Check…')
        def work():
            try:
                release = read_manifest(self.source)
                available = version_tuple(release['version']) > version_tuple(VERSION)
                if install and not available:
                    raise ValueError('No new version to install.')
                staged = stage_release(self.source, release) if install else None
                with self.lock:
                    self.candidate = release if available else None
                    self.state.update(available=release['version'] if available else None,
                                      message=('Available: ' + release['version']) if available else 'The latest version runs.')
                if staged:
                    self.ready(staged, release)
            except Exception as error:
                with self.lock:
                    self.candidate = None
                    self.state.update(available=None, message=str(error) if isinstance(error, ValueError) else 'The updated storage space is not available now.')
            finally:
                with self.lock:
                    self.state['busy'] = False
        threading.Thread(target=work, daemon=True).start()

    def check(self):
        self._start(False)

    def install(self):
        if not self.snapshot()['supported']:
            raise ValueError('The update is available in Windows EXE.')
        self._start(True)
