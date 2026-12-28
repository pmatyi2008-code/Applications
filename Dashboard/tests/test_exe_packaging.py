import importlib.util
import io
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import dashboard_app as app


class PackagingTests(unittest.TestCase):
    def test_calendar_identity_does_not_depend_on_extraction_directory(self):
        source = Path(__file__).resolve().parent.parent / 'icloud_calendar.py'
        identities = []
        with patch.object(sys, 'frozen', True, create=True):
            for directory in ('/tmp/_MEI_first', '/tmp/_MEI_second'):
                spec = importlib.util.spec_from_file_location('calendar_packaging_test', source)
                module = importlib.util.module_from_spec(spec)
                with patch('pathlib.Path.resolve', return_value=Path(directory) / 'icloud_calendar.py'):
                    spec.loader.exec_module(module)
                identities.append((module.SERVICE, module.CONFIG_FILE))
        self.assertEqual(identities[0], identities[1])
        self.assertIn('macos-app' if sys.platform == 'darwin' else 'windows-app', identities[0][0])

    def test_health_rejects_other_application(self):
        for identity, expected in ((app.APP_ID, True), ('other-app', False)):
            response = io.BytesIO(json.dumps({'app': identity, 'desktop_version': '2'}).encode())
            with patch.object(app.urllib.request, 'urlopen', return_value=response):
                self.assertEqual(app.existing_server(), expected)

    def test_browser_keeps_profile_and_paths_with_spaces(self):
        with patch.object(sys, 'platform', 'win32'), patch.object(app, 'edge_path', return_value=Path('C:/Program Files/Edge/msedge.exe')), \
                patch.object(app, 'data_home', return_value=Path('C:/Users/Test User/PrivateDashboard')), \
                patch('windows_browser.show_existing', return_value=False), patch('time.sleep'), patch.object(app.subprocess, 'Popen') as launch:
            app.open_dashboard()
        args = launch.call_args.args[0]
        self.assertEqual(args[0], 'C:/Program Files/Edge/msedge.exe')
        self.assertIn('--user-data-dir=C:/Users/Test User/PrivateDashboard/EdgeProfile', args)
        self.assertEqual(args[-1], app.URL)
