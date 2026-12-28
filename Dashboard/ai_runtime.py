"""Opt-in AI runtime. No model downloads until the user clicks Prepare."""
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import socket
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request
import zipfile
from app_config import data_home

RESOURCES = Path(__file__).resolve().parent
UV_VERSION = '0.13.5'


def child_env():
    env = os.environ.copy()
    # The app's bundled libraries must not shadow external Python/uv/Ollama.
    for key in ('PYTHONHOME', 'PYTHONPATH'):
        env.pop(key, None)
    for key in ('DYLD_LIBRARY_PATH', 'LD_LIBRARY_PATH'):
        if key + '_ORIG' in env:
            env[key] = env[key + '_ORIG']
        else:
            env.pop(key, None)
    env['PYTHONIOENCODING'] = 'utf-8'
    env['PYTHONUNBUFFERED'] = '1'
    return env


def spawn(args, env=None, log=None):
    return subprocess.Popen([str(a) for a in args], env=env or child_env(),
                            stdin=subprocess.DEVNULL, stdout=log or subprocess.DEVNULL,
                            stderr=subprocess.STDOUT,
                            creationflags=subprocess.CREATE_NO_WINDOW if sys.platform == 'win32' else 0)


def run(args, env=None, log=None):
    p = spawn(args, env, log)
    if p.wait() != 0:
        raise RuntimeError('Operation failed. Details: ' + str(data_home() / 'ai-setup.log'))


def python_path():
    return data_home() / 'ai-runtime' / ('Scripts/python.exe' if sys.platform == 'win32' else 'bin/python')


def download(url, path):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_name(path.name + '.download')
    with urllib.request.urlopen(url, timeout=90) as response, partial.open('wb') as target:
        shutil.copyfileobj(response, target)
    partial.replace(path)


def install_uv():
    name = 'uv.exe' if sys.platform == 'win32' else 'uv'
    target = data_home() / 'tools' / name
    if target.exists():
        return target
    arch = 'aarch64' if platform.machine().lower() in ('arm64', 'aarch64') else 'x86_64'
    archive_name = f'uv-{arch}-' + ('pc-windows-msvc.zip' if sys.platform == 'win32' else 'apple-darwin.tar.gz')
    url = f'https://github.com/astral-sh/uv/releases/download/{UV_VERSION}/{archive_name}'
    with tempfile.TemporaryDirectory() as directory:
        archive = Path(directory) / archive_name
        download(url, archive)
        with urllib.request.urlopen(url + '.sha256', timeout=30) as response:
            expected = response.read().decode().split()[0]
        if hashlib.sha256(archive.read_bytes()).hexdigest() != expected:
            raise RuntimeError('Check the AI installer’s download failed.')
        if archive_name.endswith('.zip'):
            with zipfile.ZipFile(archive) as z:
                raw = z.read(next(n for n in z.namelist() if Path(n).name == name))
        else:
            with tarfile.open(archive) as z:
                raw = z.extractfile(next(m for m in z.getmembers() if Path(m.name).name == name)).read()
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(raw)
        target.chmod(0o755)
    return target


def free_port():
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        return sock.getsockname()[1]


def wait_ready(process, url):
    for _ in range(100):
        if process.poll() is not None:
            raise RuntimeError('The AI process has stopped. Check the ai-setup.log log.')
        try:
            with urllib.request.urlopen(url, timeout=1) as response:
                if response.status == 200:
                    return
        except OSError:
            time.sleep(.2)
    raise RuntimeError('The AI process did not start in time.')


def stop(process):
    if process and process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=8)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def start_ollama(config, log):
    env = child_env()
    env['OLLAMA_HOST'] = '127.0.0.1:' + str(free_port())
    env['OLLAMA_MODELS'] = config['model_dir']
    env['OLLAMA_NO_CLOUD'] = '1'
    p = spawn([config['ollama'], 'serve'], env, log)
    try:
        wait_ready(p, 'http://' + env['OLLAMA_HOST'] + '/api/tags')
    except Exception:
        stop(p)
        raise
    return p, env


def prepare(config, progress):
    home = data_home()
    home.mkdir(parents=True, exist_ok=True)
    with (home / 'ai-setup.log').open('a', encoding='utf-8') as log:
        progress('Installation of AI running environment…')
        uv = install_uv()
        env = child_env()
        env['UV_PYTHON_INSTALL_DIR'] = str(home / 'python')
        env['UV_CACHE_DIR'] = str(home / 'uv-cache')
        if not python_path().exists():
            run([uv, 'venv', '--python', '3.12', '--managed-python', str(home / 'ai-runtime')], env, log)
        run([uv, 'pip', 'install', '--python', python_path(), '-r', RESOURCES / 'assistant/requirements.txt'], env, log)
        # Write only non-secret AI preferences for the independent model downloader.
        settings = home / 'ai-install.json'
        settings.write_text(json.dumps(config), encoding='utf-8')
        progress('Check / download audio models…')
        run([python_path(), RESOURCES / 'assistant/prepare_models.py', settings], env, log)
        progress('Control / import / download language model…')
        process, ollama_env = start_ollama(config, log)
        try:
            with urllib.request.urlopen('http://' + ollama_env['OLLAMA_HOST'] + '/api/tags', timeout=10) as response:
                names = {m['name'] for m in json.load(response)['models']}
            model = config['model']
            if config['gguf']:
                modelfile = home / 'Modelfile'
                modelfile.write_text('FROM ' + json.dumps(config['gguf'].replace('\\', '/')) + '\n', encoding='utf-8')
                run([config['ollama'], 'create', model, '-f', modelfile], ollama_env, log)
            elif model not in names and model + ':latest' not in names:
                if not config['download_models']:
                    raise ValueError('This language model is not in the selected Ollama folder. Choose existing or allow download.')
                run([config['ollama'], 'pull', model], ollama_env, log)
        finally:
            stop(process)
    progress('The AI is ready.')


class LocalAI:
    def __init__(self):
        self.processes = []
        self.log = None

    def start(self, config):
        self.close()
        if not python_path().is_file():
            raise ValueError('First, click on the Local AI Preparation button in the settings.')
        if not (Path(config['whisper_dir']) / 'model.bin').is_file() or not Path(config['piper_file']).is_file() or not Path(config['piper_file'] + '.json').is_file():
            raise ValueError('Missing audio model. Check the routes or prepare local AI.')
        self.log = (data_home() / 'ai-setup.log').open('a', encoding='utf-8')
        try:
            ollama, env = start_ollama(config, self.log)
            self.processes.append(ollama)
            env.update(OLLAMA_URL='http://' + env['OLLAMA_HOST'], AI_MODEL=config['model'],
                       WHISPER_MODEL=config['whisper_dir'], PIPER_MODEL=config['piper_file'],
                       AI_BIND='127.0.0.1', AI_PORT=str(free_port()), AI_ALLOWED_IPS='127.0.0.1', HF_HUB_OFFLINE='1')
            worker = spawn([python_path(), RESOURCES / 'assistant/server.py'], env, self.log)
            self.processes.append(worker)
            endpoint = 'http://127.0.0.1:' + env['AI_PORT']
            wait_ready(worker, endpoint + '/health')
            return endpoint
        except Exception:
            self.close()
            raise

    def close(self):
        for process in reversed(self.processes):
            stop(process)
        self.processes.clear()
        if self.log:
            self.log.close()
            self.log = None
