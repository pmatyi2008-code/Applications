import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from datetime import datetime
import unittest
from unittest.mock import patch
from windows_display import DisplaySchedule


class DisplayTests(unittest.TestCase):
    def test_boundaries_and_midnight(self):
        schedule = DisplaySchedule()
        for stamp, expected in [('2026-10-26T22:59:59', True), ('2026-10-26T23:00:00', False),
                                ('2026-10-27T00:00:00', False), ('2026-10-27T07:59:59', False),
                                ('2026-10-27T08:00:00', True)]:
            self.assertEqual(schedule.should_show(datetime.fromisoformat(stamp)), expected)

    def test_alarm_wakes_until_next_night(self):
        schedule = DisplaySchedule()
        alarm = datetime(2026, 10, 27, 6, 30)
        schedule.update([alarm.timestamp() * 1000])
        self.assertFalse(schedule.should_show(datetime(2026, 10, 27, 6, 29)))
        self.assertTrue(schedule.should_show(alarm))
        schedule.update([])
        self.assertTrue(schedule.should_show(datetime(2026, 10, 27, 7)))
        self.assertFalse(schedule.should_show(datetime(2026, 10, 27, 23)))

    def test_cancelled_alarm_and_previous_day(self):
        schedule = DisplaySchedule()
        schedule.update([datetime(2026, 10, 26, 7).timestamp() * 1000])
        self.assertFalse(schedule.should_show(datetime(2026, 10, 27, 7)))
        schedule.update([datetime(2026, 10, 27, 6).timestamp() * 1000])
        schedule.update([])
        self.assertFalse(schedule.should_show(datetime(2026, 10, 27, 7)))

    def test_browser_fired_event_survives_recurring_reschedule(self):
        schedule = DisplaySchedule()
        now = datetime(2026, 10, 27, 6, 30)
        with patch('windows_display.datetime') as clock:
            clock.now.return_value = now
            schedule.wake_for_alarm(now.timestamp() * 1000)
        schedule.update([datetime(2026, 10, 28, 6, 30).timestamp() * 1000])
        self.assertTrue(schedule.should_show(now))

    def test_reject_invalid_timestamps(self):
        for value in [None, {}, [True], [float('nan')], [float('inf')], ['123'], [-1], [0] * 31]:
            with self.assertRaises(ValueError):
                DisplaySchedule().update(value)


class DisplayEndpointTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import threading
        import train_server as server
        cls.server_module = server
        cls.server = server.ThreadingHTTPServer(('127.0.0.1', 0), server.Handler)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def request(self, data, token=None, origin=None):
        import json
        import urllib.request
        import urllib.error
        headers = {'Content-Type': 'application/json'}
        if token is not None:
            headers['X-Dashboard-Token'] = token
        if origin:
            headers['Origin'] = origin
        request = urllib.request.Request(f'http://127.0.0.1:{self.server.server_port}/display/alarms',
                                         json.dumps(data).encode(), headers)
        try:
            with urllib.request.urlopen(request, timeout=3) as response:
                return response.status
        except urllib.error.HTTPError as error:
            error.close()
            return error.code

    def test_requires_token_and_local_origin(self):
        self.assertEqual(self.request({'alarms': []}), 403)
        self.assertEqual(self.request({'alarms': []}, self.server_module.CALENDAR_TOKEN,
                                      'https://foreign.example'), 403)

    def test_updates_schedule_and_rejects_invalid_body(self):
        from windows_display import schedule
        token = self.server_module.CALENDAR_TOKEN
        self.assertEqual(self.request({'alarms': [123000]}, token), 200)
        self.assertEqual(schedule.alarms, [123])
        self.assertEqual(self.request({'alarms': ['bad']}, token), 400)
        self.assertEqual(schedule.alarms, [123])

if __name__ == '__main__':
    unittest.main()
