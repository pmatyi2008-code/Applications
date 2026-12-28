import base64
import importlib.util
import io
import json
import sys
import threading
import types
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch
import urllib.request
import urllib.error

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / 'assistant'))
import train_server as dashboard
spec = importlib.util.spec_from_file_location('voice_worker', ROOT / 'assistant/server.py')
worker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(worker)


class AssistantTests(unittest.TestCase):
    def request(self, handler, data, origin=None):
        server = ThreadingHTTPServer(('127.0.0.1', 0), handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            request = urllib.request.Request(f'http://127.0.0.1:{server.server_port}/assistant/talk' if handler is dashboard.Handler else f'http://127.0.0.1:{server.server_port}/talk', json.dumps(data).encode(), {'Content-Type': 'application/json', **({'Origin': origin} if origin else {})})
            try:
                with urllib.request.urlopen(request, timeout=3) as response:
                    return response.status, json.load(response)
            except urllib.error.HTTPError as error:
                with error:
                    return error.code, json.load(error)
        finally:
            server.shutdown()
            server.server_close()

    def test_proxy_requires_configuration(self):
        with patch.dict('os.environ', {'LOCAL_AI_URL': ''}):
            status, result = self.request(dashboard.Handler, {})
        self.assertEqual(status, 503)
        self.assertIn('LOCAL_AI_URL', result['error'])

    def test_proxy_rejects_foreign_origin(self):
        self.assertEqual(self.request(dashboard.Handler, {}, 'https://foreign.example')[0], 403)

    def test_worker_rejects_unlisted_client(self):
        with patch.dict('os.environ', {'AI_ALLOWED_IPS': '192.0.2.1'}):
            self.assertEqual(self.request(worker.Handler, {})[0], 403)

    def test_worker_busy(self):
        worker.LOCK.acquire()
        try:
            self.assertEqual(self.request(worker.Handler, {})[0], 429)
        finally:
            worker.LOCK.release()

    def test_worker_bad_shape(self):
        self.assertEqual(self.request(worker.Handler, [])[0], 400)

    def test_pipeline_uses_local_models_and_bounded_context(self):
        captured = {}
        class Whisper:
            def __init__(self, *args, **kwargs):
                captured['whisper'] = kwargs
            def transcribe(self, audio, **kwargs):
                captured['language'] = kwargs['language']
                captured['decoding'] = kwargs
                return [types.SimpleNamespace(text='Szia!')], None
        def ollama(request, timeout):
            captured['request'] = json.loads(request.data)
            self.assertEqual(request.full_url, 'http://127.0.0.1:11434/api/chat')
            return io.BytesIO(json.dumps({'message': {'content': 'Hey, how can I help you?'}}).encode())
        worker.whisper = None
        with patch.dict(sys.modules, {'faster_whisper': types.SimpleNamespace(WhisperModel=Whisper)}), patch.object(worker.urllib.request, 'urlopen', ollama), patch.object(worker, 'synthesize', return_value=base64.b64encode(b'RIFF-test-audio').decode()):
            result = worker.answer({'audio': base64.b64encode(b'audio').decode(), 'web': False, 'history': [{'role': 'user', 'content': 'x'*2000}]*20})
        self.assertEqual(result['text'], 'Szia!')
        self.assertEqual(base64.b64decode(result['audio']), b'RIFF-test-audio')
        self.assertTrue(captured['whisper']['local_files_only'])
        self.assertEqual(captured['language'], 'hu')
        self.assertEqual(captured['decoding']['beam_size'], 5)
        self.assertFalse(captured['decoding']['condition_on_previous_text'])
        self.assertLessEqual(len(captured['request']['messages']), 4)
        self.assertLessEqual(len(captured['request']['messages'][1]['content']), 400)
        self.assertFalse(captured['request']['think'])
        worker.whisper = None


if __name__ == '__main__':
    unittest.main()
