"""Runs in the optional AI environment, never inside the frozen application."""
import json
from pathlib import Path
import shutil
import sys
import urllib.request


def prepare(config):
    whisper = Path(config['whisper_dir'])
    piper = Path(config['piper_file'])
    if not (whisper / 'model.bin').is_file():
        if not config['download_models']:
            raise ValueError('The Whisper model is missing from the selected folder.')
        from huggingface_hub import snapshot_download
        snapshot_download('Systran/faster-whisper-medium', local_dir=str(whisper))
    if not piper.is_file():
        if not config['download_models']:
            raise ValueError('The Piper voice model is missing.')
        base = 'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/medium/'
        piper.parent.mkdir(parents=True, exist_ok=True)
        for remote, target in [('en_US-lessac-medium.onnx', piper), ('en_US-lessac-medium.onnx.json', Path(str(piper)+'.json')), ('MODEL_CARD', piper.with_suffix('.MODEL_CARD'))]:
            partial = target.with_name(target.name + '.download')
            with urllib.request.urlopen(base + remote, timeout=90) as response, partial.open('wb') as output:
                shutil.copyfileobj(response, output)
            partial.replace(target)
    if not Path(str(piper) + '.json').is_file():
        raise ValueError('The existing Piper voice is missing from the .onnx.json file.')
    # Loading verifies that custom model files are usable, beyond checking paths.
    from faster_whisper import WhisperModel
    from piper import PiperVoice
    WhisperModel(str(whisper), device='cpu', compute_type='int8', local_files_only=True)
    PiperVoice.load(str(piper))


if __name__ == '__main__':
    prepare(json.loads(Path(sys.argv[1]).read_text(encoding='utf-8')))
