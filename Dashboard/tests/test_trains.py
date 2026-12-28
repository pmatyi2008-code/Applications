import sys
from pathlib import Path
import unittest
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import train_server as server


class TrainRecoveryTests(unittest.TestCase):
    def test_offline_start_uses_schedule(self):
        with patch.dict(server.state, items=[], error=None), \
                patch.object(server, 'fetch', side_effect=OSError('offline')), \
                patch.object(server, 'build', return_value=[{'line': 'S80', 'delay': None}]) as build:
            server.poll()
            build.assert_called_once_with({})
            self.assertEqual(server.state['items'][0]['delay'], None)
            self.assertIn('offline', server.state['error'])

    def test_failure_preserves_last_success_and_recovers(self):
        items = [{'line': 'S80', 'delay': 5}]
        with patch.dict(server.state, items=items, error=None), \
                patch.object(server, 'fetch', side_effect=[OSError('offline'), []]), \
                patch.object(server, 'build', return_value=[{'line': 'IR85'}]):
            server.poll()
            self.assertIs(server.state['items'], items)
            server.poll()
            self.assertEqual(server.state['items'], [{'line': 'IR85'}])
            self.assertIsNone(server.state['error'])

    def test_mac_prevents_idle_sleep_for_server_lifetime(self):
        with patch.object(sys, 'platform', 'darwin'), patch.object(server.subprocess, 'Popen') as launch:
            server.prevent_idle_sleep()
            self.assertEqual(launch.call_args.args[0], ['/usr/bin/caffeinate', '-i', '-w', str(server.os.getpid())])

    def test_other_platforms_and_missing_utility(self):
        with patch.object(sys, 'platform', 'win32'), patch.object(server.subprocess, 'Popen') as launch:
            server.prevent_idle_sleep()
            launch.assert_not_called()
        with patch.object(sys, 'platform', 'darwin'), patch.object(server.subprocess, 'Popen', side_effect=OSError):
            server.prevent_idle_sleep()


if __name__ == '__main__':
    unittest.main()
