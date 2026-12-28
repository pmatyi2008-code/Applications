import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch, MagicMock
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import app_config
import ai_runtime


class ConfigTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.env = patch.dict(os.environ, {'DASHBOARD_DATA_HOME': self.directory.name})
        self.env.start()

    def tearDown(self):
        self.env.stop()
        self.directory.cleanup()

    def test_first_run_does_not_enable_private_services(self):
        settings, configured = app_config.load()
        self.assertFalse(configured)
        self.assertEqual(settings['ai_mode'], 'off')
        self.assertFalse(settings['calendar_enabled'])

    def test_roundtrip_drops_unknown_fields_and_passwords(self):
        value = app_config.defaults()
        value.update(ai_mode='remote', server_url='http://127.0.0.1:8770/', password='never-store-me')
        app_config.save(value)
        loaded, configured = app_config.load()
        self.assertTrue(configured)
        self.assertNotIn('password', loaded)
        self.assertEqual(loaded['server_url'], 'http://127.0.0.1:8770')
        self.assertNotIn('never-store-me', (app_config.data_home() / 'settings.json').read_text())

    def test_invalid_remote_addresses(self):
        for url in ('file:///tmp/a', 'https://user:password@host', 'localhost:8770', 'http://host/?token=x'):
            with self.subTest(url=url), self.assertRaises(ValueError):
                app_config.validate(dict(ai_mode='remote', server_url=url))

    def test_local_missing_executable_is_actionable(self):
        with self.assertRaisesRegex(ValueError, 'Ollama'):
            app_config.validate(dict(ai_mode='local', ollama='/no/such/program'))

    def test_runtime_env_keeps_model_locations(self):
        config = app_config.defaults()
        config['model_dir'] = '/tmp/Custom Models'
        config['ollama'] = '/tmp/Ollama'
        process = MagicMock()
        with patch.object(ai_runtime, 'spawn', return_value=process) as spawn, patch.object(ai_runtime, 'wait_ready'), patch.object(ai_runtime, 'free_port', return_value=12345):
            _, env = ai_runtime.start_ollama(config, None)
        self.assertEqual(env['OLLAMA_MODELS'], '/tmp/Custom Models')
        self.assertEqual(env['OLLAMA_HOST'], '127.0.0.1:12345')
        self.assertEqual(spawn.call_args.args[0], ['/tmp/Ollama', 'serve'])

    def test_failed_worker_start_cleans_up_owned_processes(self):
        config = app_config.defaults()
        process = MagicMock()
        local = ai_runtime.LocalAI()
        with patch('pathlib.Path.is_file', return_value=True), patch.object(ai_runtime, 'start_ollama', return_value=(process, {'OLLAMA_HOST':'127.0.0.1:12345'})), patch.object(ai_runtime, 'spawn', side_effect=OSError('failed')), patch.object(ai_runtime, 'stop') as stop:
            with self.assertRaises(OSError):
                local.start(config)
        stop.assert_called_with(process)
        self.assertEqual(local.processes, [])
        self.assertIsNone(local.log)

    def test_missing_custom_piper_config_is_not_replaced_by_default(self):
        import importlib.util
        path = Path(__file__).resolve().parent.parent / 'assistant/prepare_models.py'
        spec = importlib.util.spec_from_file_location('prepare_models', path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        home = Path(self.directory.name)
        (home / 'model.bin').touch()
        (home / 'custom.onnx').touch()
        config = dict(whisper_dir=str(home), piper_file=str(home / 'custom.onnx'), download_models=True)
        with patch.object(module.urllib.request, 'urlopen') as network:
            with self.assertRaisesRegex(ValueError, 'onnx.json'):
                module.prepare(config)
        network.assert_not_called()
