import json
import sys
import threading
import unittest
import urllib.request
import urllib.error
from pathlib import Path
from unittest.mock import patch, MagicMock
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import icloud_calendar as calendar
import train_server as dashboard


class SetupTests(unittest.TestCase):
    def test_validated_account_uses_os_vault_and_never_returns_password(self):
        backend = MagicMock()
        client = MagicMock()
        client.__enter__.return_value.principal.return_value.calendars.return_value = [
            type('Calendar', (), {'name': 'Calendar', 'url': 'https://p123-caldav.icloud.com/test/'})()]
        caldav = MagicMock(); caldav.DAVClient.return_value = client
        calendar.CACHE['old'] = {'private': True}
        with patch.object(calendar, 'dependencies', return_value=(caldav, MagicMock(), None, None)), \
             patch.object(calendar, 'native_keyring', return_value=backend), \
             patch.object(calendar, 'save_config') as save:
            result = calendar.configure_account('test@example.invalid', 'test-only-password')
        backend.set_password.assert_called_once_with(calendar.SERVICE, 'test@example.invalid', 'test-only-password')
        self.assertNotIn('test-only-password', json.dumps(result))
        self.assertNotIn('test-only-password', json.dumps(save.call_args.args[0]))
        self.assertEqual(calendar.CACHE, {})

    def test_rejects_invalid_inputs(self):
        for email, password in [(None, 'test'), ('user', None), ('', 'test'), ('user', ''), ('a'*255, 'test')]:
            with self.assertRaises(ValueError):
                calendar.configure_account(email, password)


class SetupEndpointTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = dashboard.ThreadingHTTPServer(('127.0.0.1', 0), dashboard.Handler)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown(); cls.server.server_close()

    def request(self, payload, token=None, origin=None):
        headers = {'Content-Type': 'application/json'}
        if token: headers['X-Dashboard-Token'] = token
        if origin: headers['Origin'] = origin
        request = urllib.request.Request(f'http://127.0.0.1:{self.server.server_port}/calendar/setup',
                                         json.dumps(payload).encode(), headers)
        try:
            with urllib.request.urlopen(request, timeout=3) as response:
                return response.status, json.load(response)
        except urllib.error.HTTPError as response:
            with response: return response.code, json.load(response)

    def test_token_and_origin_required(self):
        with patch.object(calendar, 'configure_account') as configure:
            self.assertEqual(self.request({})[0], 403)
            self.assertEqual(self.request({}, dashboard.CALENDAR_TOKEN, 'https://foreign.example')[0], 403)
            configure.assert_not_called()

    def test_setup_success_and_errors_do_not_expose_credentials(self):
        payload = {'username': 'test@example.invalid', 'password': 'test-only-password'}
        with patch.object(calendar, 'configure_account', return_value={'configured': True, 'calendars': ['Calendar']}):
            code, body = self.request(payload, dashboard.CALENDAR_TOKEN)
            self.assertEqual(code, 200); self.assertTrue(body['configured'])
        with patch.object(calendar, 'configure_account', side_effect=RuntimeError('test-only-password')):
            code, body = self.request(payload, dashboard.CALENDAR_TOKEN)
            self.assertEqual(code, 503); self.assertNotIn('test-only-password', json.dumps(body))
        self.assertEqual(self.request([], dashboard.CALENDAR_TOKEN)[0], 400)

if __name__ == '__main__': unittest.main()
