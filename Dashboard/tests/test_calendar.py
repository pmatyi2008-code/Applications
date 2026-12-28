import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent.parent))
import unittest
from unittest.mock import patch, MagicMock
from datetime import datetime
from zoneinfo import ZoneInfo
import icloud_calendar as module

ICS='''BEGIN:VCALENDAR\r
VERSION:2.0\r
PRODID:-//Dashboard test//EN\r
BEGIN:VEVENT\r
UID:weekly\r
DTSTART;TZID=Europe/Budapest:20261019T090000\r
DTEND;TZID=Europe/Budapest:20261019T100000\r
RRULE:FREQ=WEEKLY;COUNT=3\r
EXDATE;TZID=Europe/Budapest:20261026T090000\r
SUMMARY:Weekly event\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:all-day\r
DTSTART;VALUE=DATE:20261026\r
DTEND;VALUE=DATE:20261028\r
SUMMARY:Two-day event\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:floating\r
DTSTART:20261026T120000\r
DURATION:PT45M\r
SUMMARY:Floating time\r
LOCATION:Budapest\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:cancelled\r
DTSTART:20261026T140000Z\r
STATUS:CANCELLED\r
SUMMARY:Deleted\r
END:VEVENT\r
END:VCALENDAR\r
'''
class CalendarTests(unittest.TestCase):
 def test_recurrence_timezone_all_day(self):
  tz=ZoneInfo('Europe/Budapest');events=module.normalized_events(ICS,{'url':'https://p123-caldav.icloud.com/test/','name':'Test'},datetime(2026,10,18,tzinfo=tz),datetime(2026,11,4,tzinfo=tz),tz)
  weekly=[e for e in events if e['title']=='Weekly event'];self.assertEqual(len(weekly),2);self.assertTrue(weekly[0]['start'].endswith('+02:00'));self.assertTrue(weekly[1]['start'].endswith('+01:00'))
  all_day=next(e for e in events if e['all_day']);self.assertEqual(all_day['end'],'2026-10-28');self.assertEqual(all_day['start'],'2026-10-26')
  floating=next(e for e in events if e['title']=='Floating time');self.assertIn('12:45',floating['end']);self.assertFalse(any(e['title']=='Deleted' for e in events))
 def test_trusted_hosts(self):
  self.assertTrue(module.validate_calendar_url('https://p123-caldav.icloud.com/123/calendar'))
  for url in ['http://caldav.icloud.com/x','https://icloud.com.evil.example/x','https://other.example/x','https://test:fixture@calendar.example.invalid/x']:
   with self.assertRaises(ValueError):module.validate_calendar_url(url)
 def test_memory_cache_and_stale(self):
  module.CACHE.clear();config={'username':'test@example.invalid','timezone':'Europe/Budapest','calendars':[{'name':'Test'}]}
  with patch.object(module,'load_config',return_value=config),patch.object(module,'fetch_events',return_value=[]) as fetch:
   data=module.calendar_data('2026-10-01','2026-11-01');self.assertTrue(data['configured']);self.assertFalse(data['stale']);module.calendar_data('2026-10-01','2026-11-01');self.assertEqual(fetch.call_count,1)
  with patch.object(module,'load_config',return_value=config),patch.object(module,'fetch_events',side_effect=RuntimeError('Connection error')):
   data=module.calendar_data('2026-10-01','2026-11-01',True);self.assertTrue(data['stale']);self.assertEqual(data['events'],[])
   with self.assertRaises(ValueError):module.calendar_data('2026-01-01','2027-01-01')
 def test_not_configured(self):
  with patch.object(module,'load_config',return_value=None):self.assertFalse(module.calendar_data('2026-10-01','2026-11-01')['configured'])
 def test_setup_keeps_password_out_of_files(self):
  import tempfile
  import io
  import contextlib
  with tempfile.TemporaryDirectory() as folder:
   config_file=Path(folder)/'icloud.json'
   fake_calendar=MagicMock();fake_calendar.url='https://p123-caldav.icloud.com/test/';fake_calendar.name='Test'
   caldav=MagicMock();caldav.DAVClient.return_value.__enter__.return_value.principal.return_value.calendars.return_value=[fake_calendar]
   backend=MagicMock()
   with patch.object(module,'dependencies',return_value=(caldav,MagicMock(),None,None)),patch.object(module,'native_keyring',return_value=backend),patch.object(module,'CONFIG_FILE',config_file),patch('builtins.input',side_effect=['test@example.invalid','1']),patch.object(module.getpass,'getpass',return_value='fake-test-password'),contextlib.redirect_stdout(io.StringIO()) as output:
    module.setup()
   backend.set_password.assert_called_once_with(module.SERVICE,'test@example.invalid','fake-test-password')
   self.assertNotIn('fake-test-password',config_file.read_text());self.assertNotIn('fake-test-password',output.getvalue());self.assertEqual(config_file.stat().st_mode & 0o777,0o600)
 def test_plaintext_keyring_rejected(self):
  backend=type('Plaintext',(),{'__module__':'keyrings.alt.file'})()
  keyring=MagicMock();keyring.get_keyring.return_value=backend
  with self.assertRaises(RuntimeError):module.native_keyring(keyring)
 def test_icloud_calendar_uses_its_own_host(self):
  config={'username':'test@example.invalid','timezone':'Europe/Budapest','calendars':[{'name':'One','url':'https://p123-caldav.icloud.com/a/'},{'name':'Two','url':'https://p456-caldav.icloud.com/b/'}]}
  library=MagicMock();clients=[]
  def make_client(**kwargs):
   client=MagicMock();client.__enter__.return_value=client
   def calendar(url):
    self.assertEqual(url,kwargs['url'])
    result=MagicMock();result.search.return_value=[];return result
   client.calendar.side_effect=calendar;clients.append(kwargs['url']);return client
  library.DAVClient.side_effect=make_client;backend=MagicMock();backend.get_password.return_value='fake-password'
  tz=ZoneInfo('Europe/Budapest')
  with patch.object(module,'dependencies',return_value=(library,MagicMock(),None,None)),patch.object(module,'native_keyring',return_value=backend):
   self.assertEqual(module.fetch_events(config,datetime(2026,10,26,tzinfo=tz),datetime(2026,11,9,tzinfo=tz)),[])
  self.assertEqual(clients,[c['url'] for c in config['calendars']])
 def test_base_python_uses_private_environment(self):
  import subprocess
  tz=ZoneInfo('Europe/Budapest')
  with patch.object(module,'dependencies',side_effect=RuntimeError('missing')),patch.object(module.sys,'prefix','/test-base-python'),patch.object(module.subprocess,'run',return_value=subprocess.CompletedProcess([],0,'[]','')) as run:
   self.assertEqual(module.fetch_events({},datetime(2026,10,26,tzinfo=tz),datetime(2026,11,9,tzinfo=tz)),[])
   self.assertIn('--read-events',run.call_args.args[0]);self.assertEqual(run.call_args.args[0][-2:],['2026-10-26','2026-11-09'])
if __name__=='__main__':unittest.main()
