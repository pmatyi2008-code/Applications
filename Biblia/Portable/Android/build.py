#!/usr/bin/env python3
"""Build a self-contained, signed Biblia APK with Android SDK platform/build-tools 35."""
import argparse
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import tempfile
from xml.etree import ElementTree
from zipfile import ZipFile, ZIP_DEFLATED

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent


def run(*args):
    subprocess.run([str(arg) for arg in args], check=True)


def signing_key():
    # Retain the local identity for upgrades. Neither key nor password goes into the APK or Git.
    directory = HERE / '.signing'
    directory.mkdir(mode=0o700, exist_ok=True)
    key, password = directory / 'biblia.p12', directory / 'password'
    if key.exists() and not password.exists():
        raise SystemExit('Password file missing from the signature key.')
    if not password.exists():
        with open(password, 'x', opener=lambda p, f: os.open(p, f, 0o600)) as f:
            f.write(secrets.token_urlsafe(36))
    if not key.exists():
        run('keytool', '-genkeypair', '-alias', 'biblia', '-keyalg', 'RSA', '-keysize', '3072',
            '-validity', '10000', '-dname', 'CN=Bible', '-keystore', key,
            '-storetype', 'PKCS12', '-storepass:file', password)
        key.chmod(0o600)
    return key, password


def resources(path):
    shutil.copytree(HERE / 'res', path)
    (path / 'raw').mkdir()
    cert = ROOT / 'Biblia/Biblia-CA.cer'
    (path / 'raw/biblia_ca.cer').write_bytes(cert.read_bytes() if cert.exists() else b'')
    verses = re.findall(r'^\s*\("([^"]+)", "([^"]+)"\)', (ROOT / 'Biblia/DailyPassage.swift').read_text(), re.M)
    if not verses:
        raise ValueError('Daily verses are missing.')
    doc = ElementTree.Element('resources')
    for index, name in enumerate(('references', 'verses')):
        array = ElementTree.SubElement(doc, 'string-array', name=name)
        for pair in verses:
            ElementTree.SubElement(array, 'item').text = pair[index].replace("'", "\\'")
    (path / 'values').mkdir(exist_ok=True)
    ElementTree.ElementTree(doc).write(path / 'values/passages.xml', encoding='utf-8')


def build(sdk, web, dest):
    jar = sdk / 'platforms/android-35/android.jar'
    bt = sdk / 'build-tools/35.0.0'
    if not jar.is_file() or not (bt / 'aapt2').is_file():
        raise SystemExit('Android SDK Platform 35 and Build Tools 35.0.0 required.')
    if not (web / 'index.html').is_file():
        raise SystemExit('Missing web application index.html file.')
    key, password = signing_key()
    with tempfile.TemporaryDirectory(prefix='biblia-apk-') as directory:
        tmp = Path(directory)
        res, generated, compiled = tmp / 'res', tmp / 'generated', tmp / 'classes'
        generated.mkdir()
        compiled.mkdir()
        resources(res)
        run(bt / 'aapt2', 'compile', '--dir', res, '-o', tmp / 'resources.zip')
        base = tmp / 'base.apk'
        run(bt / 'aapt2', 'link', '-I', jar, '--manifest', HERE / 'AndroidManifest.xml',
            '--java', generated, '-o', base, tmp / 'resources.zip')
        run('javac', '-encoding', 'UTF-8', '--release', '8', '-classpath', jar,
            '-d', compiled, *sorted((HERE / 'src').rglob('*.java')), *sorted(generated.rglob('*.java')))
        run(bt / 'd8', '--lib', jar, '--min-api', '26', '--output', tmp, *sorted(compiled.rglob('*.class')))
        with ZipFile(base, 'a', ZIP_DEFLATED, compresslevel=6) as apk:
            apk.write(tmp / 'classes.dex', 'classes.dex')
            for item in sorted(web.rglob('*')):
                if item.is_file() and not any(p.startswith('.') for p in item.relative_to(web).parts):
                    apk.write(item, 'assets/' + item.relative_to(web).as_posix())
        aligned = tmp / 'aligned.apk'
        run(bt / 'zipalign', '-f', '4', base, aligned)
        signed = tmp / 'signed.apk'
        run(bt / 'apksigner', 'sign', '--ks', key, '--ks-pass', 'file:' + str(password),
            '--v4-signing-enabled', 'false', '--out', signed, aligned)
        run(bt / 'apksigner', 'verify', '--verbose', signed)
        run(bt / 'zipalign', '-c', '4', signed)
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(signed, dest)
    print(dest)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sdk', type=Path, default=os.environ.get('ANDROID_HOME') or os.environ.get('ANDROID_SDK_ROOT') or Path.home() / 'Library/Android/sdk')
    parser.add_argument('--web', type=Path, default=HERE.parent / 'web')
    parser.add_argument('--out', type=Path, default=ROOT / 'outputs/Biblia.apk')
    args = parser.parse_args()
    build(args.sdk.resolve(), args.web.resolve(), args.out.resolve())
