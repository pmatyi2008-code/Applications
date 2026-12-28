"""Persistent desktop preferences. Credentials belong exclusively to the OS vault."""
import json
import os
from pathlib import Path
import shutil
import sys
from urllib.parse import urlsplit


def data_home():
    if os.environ.get('DASHBOARD_DATA_HOME'):
        return Path(os.environ['DASHBOARD_DATA_HOME']).expanduser()
    if sys.platform == 'darwin':
        return Path.home() / 'Library/Application Support/PrivateDashboard'
    return Path(os.environ.get('LOCALAPPDATA', Path.home() / '.config')) / 'PrivateDashboard'


def defaults():
    models = data_home() / 'models'
    candidates = [shutil.which('ollama'), '/Applications/Ollama.app/Contents/Resources/ollama',
                  str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/Ollama/ollama.exe')]
    return dict(version=2, ai_mode='off', server_url='', model='qwen3.5:4b',
                update_source='http://127.0.0.1:18776/manifest.json',
                ollama=next((p for p in candidates if p and Path(p).is_file()), ''),
                model_dir=str(models / 'ollama'), gguf='',
                whisper_dir=str(models / 'whisper-medium'),
                piper_file=str(models / 'en_US-lessac-medium.onnx'),
                download_models=True, calendar_enabled=False)


def load():
    path = data_home() / 'settings.json'
    if not path.exists():
        return defaults(), False
    try:
        stored = json.loads(path.read_text(encoding='utf-8'))
        if not isinstance(stored, dict):
            raise ValueError()
        values = defaults()
        values.update({k:v for k,v in stored.items() if k in values})
        return values, True
    except (ValueError, OSError):
        raise ValueError('Cannot read the configuration file: ' + str(path)) from None


def validate(values):
    result = defaults()
    result.update({k:v for k,v in values.items() if k in result})
    if result['ai_mode'] not in ('off', 'remote', 'local'):
        raise ValueError('Choose AI mode.')
    if result['ai_mode'] == 'remote':
        url = urlsplit(result['server_url'].strip())
        if url.scheme not in ('http', 'https') or not url.hostname or url.username or url.password or url.query or url.fragment:
            raise ValueError('Enter an HTTP or HTTPS AI server address without password.')
        result['server_url'] = result['server_url'].strip().rstrip('/')
    if result['ai_mode'] == 'local':
        for key in ('ollama', 'model_dir', 'whisper_dir', 'piper_file'):
            if not result[key].strip():
                raise ValueError('Specify all mandatory local AI routes.')
            result[key] = str(Path(result[key]).expanduser().absolute())
        if not Path(result['ollama']).is_file():
            raise ValueError('Select your installed Ollama executable file. The download button opens the official installer.')
        if not result['model'].strip() or result['model'].startswith('-') or any(c.isspace() for c in result['model']):
            raise ValueError('Invalid Ollama Model Name.')
        if result['gguf']:
            result['gguf'] = str(Path(result['gguf']).expanduser().absolute())
            if not Path(result['gguf']).is_file() or Path(result['gguf']).suffix.lower() != '.gguf':
                raise ValueError('The selected GGUF model is not found.')
    return result


def save(values):
    values = validate(values)
    home = data_home()
    home.mkdir(parents=True, exist_ok=True)
    temporary = home / 'settings.tmp'
    temporary.write_text(json.dumps(values, ensure_ascii=False, indent=2), encoding='utf-8')
    temporary.replace(home / 'settings.json')
    return values
