import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).parent))
import unittest
from datetime import datetime
from zoneinfo import ZoneInfo
from unittest.mock import patch
import actions
import server
NOW=datetime(2026,10,27,16,0,tzinfo=ZoneInfo('Europe/Budapest'))
class Actions(unittest.TestCase):
 def cmd(self,q,**kw):return actions.command(q,now=NOW,**kw)
 def test_alarm_tomorrow(self):
  a=self.cmd('Set an alarm for tomorrow morning at 06: 30')['action']
  self.assertEqual(a['time'],'06:30');self.assertEqual(datetime.fromtimestamp(a['next']/1000,NOW.tzinfo).day,28)
 def test_spoken_alarm(self):
  self.assertEqual(self.cmd('Wake me tomorrow morning at 7: 00 a.m')['action']['time'],'07:00')
  self.assertEqual(self.cmd('Wake me tomorrow at 7: 30')['action']['time'],'06:30')
 def test_repeat(self):
  self.assertEqual(self.cmd('Set alarm for every weekday at 7: 00')['action']['days'],[1,2,3,4,5])
 def test_relative(self):
  a=self.cmd('Set an alarm in 10 minutes')['action'];self.assertEqual(a['time'],'16:10')
 def test_missing_time_followup(self):
  draft=self.cmd('Set an alarm')['pending_action'];self.assertEqual(draft['kind'],'alarm')
  self.assertEqual(self.cmd('Holnap 7:30-ra',pending=draft)['action']['time'],'07:30')
 def test_negative_and_explanation_do_not_mutate(self):
  self.assertNotIn('action',self.cmd('Don’t set the alarm at 7: 30'))
  self.assertIsNone(self.cmd('What does it mean to set an alarm at 7: 30?'))
 def test_past_explicit_time(self):self.assertNotIn('action',self.cmd('Set an alarm for 7: 30 today'))
 def test_create_event(self):
  a=self.cmd('Pick up tomorrow at 15: 00 a Dentist event in my calendar')['action']
  self.assertEqual(a['title'],'Fogorvos');self.assertEqual(a['start'],'2026-10-28T15:00:00+01:00');self.assertEqual(a['end'],'2026-10-28T16:00:00+01:00')
 def test_quoted_title_and_duration(self):
  a=self.cmd('Create a 30 minute tomorrow at 15: 00 "Training" event')['action']
  self.assertEqual(a['title'],'Training');self.assertIn('15:30',a['end'])
 def test_explicit_end(self):
  a=self.cmd('Create tomorrow from 15: 00 to 18: 30 one \"Training\" event')['action'];self.assertIn('18:30',a['end'])
 def test_calendar_missing_title(self):
  r=self.cmd('Create an event tomorrow at 3: 00');self.assertNotIn('action',r)
  self.assertEqual(self.cmd('Fogorvos',pending=r['pending_action'])['action']['title'],'Fogorvos')
 def test_cancel(self):
  self.assertIsNone(self.cmd('Cancel',pending={'kind':'calendar'})['pending_action'])
 def test_daylong(self):
  a=self.cmd('Create me tomorrow all day "Rest" event')['action'];self.assertTrue(a['all_day']);self.assertEqual(a['end'],'2026-10-29')
 def test_weather(self):
  s={'sections':{'idojaras':{'hely':'Budapest','current':{'temperature_2m':12,'wind_speed_10m':10},'kerdezett_nap':{'temperature_2m_min':5,'temperature_2m_max':16,'precipitation_probability_max':20}}}}
  r=actions.weather_report(s,'What time is tomorrow?');self.assertIn('5 and 16',r);self.assertIn('20 per cent',r);self.assertNotIn('Now',r)
 def test_missing_weather(self):self.assertIn('not yet',actions.weather_report({},'Give me a weather report'))
 def test_weather_not_false_tomorrow(self):self.assertIsNone(actions.weather_report({},'What time is it the day after tomorrow?'))
 def test_action_does_not_infer_or_claim_success(self):
  with patch.object(server,'infer') as infer,patch.object(server,'synthesize') as speech:
   r=server.answer({'text':'Set an alarm for tomorrow at 7: 30'})
  infer.assert_not_called();speech.assert_not_called();self.assertIn('action',r);self.assertNotIn('Configured',r['reply'])
if __name__=='__main__':unittest.main()
