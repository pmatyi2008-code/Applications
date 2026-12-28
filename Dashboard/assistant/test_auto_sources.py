import json
import io
import wave
import types
import unittest
from unittest.mock import Mock, patch
import routing
import server

class FastSources(unittest.TestCase):
 def test_route_has_no_model_call(self):
  infer=Mock(side_effect=AssertionError('extra inference'))
  for question,scope in [
   ('Why is the sky blue?','general'),('What’s photosynthesis?','general'),
   ('What’s RAM for?','general'),('Hogyan tanuljak angolul?','general'),
   ('What classes do I have tomorrow?','dashboard'),('Mikor kezdek holnap?','dashboard'),
   ('What time is tomorrow?','dashboard'),('When’s the next train leaving?','dashboard'),
   ('What’s in my calendar?','dashboard'),('What’s the latest?','web'),
   ('Find out why the train is late on the dashboard','mixed')]:
   with self.subTest(question=question):
    self.assertEqual(routing.scope_of(routing.plan_sources(question,'auto',None,[],infer)),scope)
  infer.assert_not_called()
 def test_followup_and_manual_modes(self):
  self.assertEqual(routing.scope_of(routing.plan_sources('And tomorrow?','auto','dashboard',[])),'dashboard')
  for mode,scope in [('general','general'),('web','web'),('dashboard','dashboard')]:
   self.assertEqual(routing.scope_of(routing.plan_sources('Question',mode,None,[])),scope)
  self.assertFalse(routing.plan_sources('Look for news','auto',None,[],web_enabled=False)['web'])
 def pipeline(self,question,answers,**data):
  with patch.object(server,'infer',side_effect=answers) as infer,patch.object(server,'synthesize',return_value='UklGRg=='),patch.object(server,'search_web',return_value=[{'title':'Public','url':'https://example.org','snippet':'Source'}]) as search:
   result=server.answer({'text':question,**data})
  return result,search,infer
 def test_general_uses_only_one_inference(self):
  result,search,infer=self.pipeline('Why is the sky blue?',['Because of the diffusion of light.'])
  self.assertEqual(result['scope'],'general');self.assertEqual(infer.call_count,1);search.assert_not_called()
 def test_uncertainty_triggers_one_web_retry(self):
  result,search,infer=self.pipeline('What is the special X object?', ['Nem vagyok biztos.','Based on the hit, it’s an object.'],dashboard={'sections':{'naptar':{'secret':'private calendar'}}})
  search.assert_called_once_with('What is the special X object?')
  self.assertEqual(infer.call_count,2);self.assertEqual(result['source_decision'],'uncertainty_retry');self.assertEqual(result['scope'],'web')
 def test_implicit_dashboard_request_can_retry(self):
  result,search,infer=self.pipeline('What do I see?', ['KELL_DASHBOARD','The screen shows server status.'],dashboard={'sections':{'szerver':{'display':'Online'}}})
  self.assertEqual(result['source_decision'],'dashboard_retry');self.assertEqual(result['scope'],'dashboard');search.assert_not_called()
 def test_missing_private_data_never_searched(self):
  result,search,infer=self.pipeline('What’s in my calendar?', ['I don’t know, I miss the calendar.'])
  search.assert_not_called();self.assertEqual(infer.call_count,1)
 def test_explicit_web_one_inference(self):
  result,search,infer=self.pipeline('Find some fresh news',['We got a hit that says this happened.'])
  self.assertEqual(result['scope'],'web');self.assertEqual(infer.call_count,1);search.assert_called_once()
 def test_web_failure_no_private_leak(self):
  with patch.object(server,'infer',return_value='Search failed.') as infer,patch.object(server,'synthesize',return_value='UklGRg=='),patch.object(server,'search_web',side_effect=RuntimeError('offline')),self.assertLogs(level='ERROR'):
   result=server.answer({'text':'Look into this topic','dashboard':{'sections':{'naptar':{'secret':'PRIVATE'}}}})
  self.assertEqual(result['search_status'],'error');self.assertNotIn('PRIVATE',infer.call_args.args[0][-1]['content'])
 def test_mixed_evidence_both_sources(self):
  result,search,infer=self.pipeline('Find out why the train is late on the dashboard',['The train is late.'],dashboard={'sections':{'vonatok':{'display':'22:52'}}})
  evidence=infer.call_args.args[0][-1]['content']
  self.assertEqual(result['scope'],'mixed');self.assertIn('22:52',evidence);self.assertIn('Source',evidence)
 def test_exact_timetable_avoids_all_inference(self):
  data={'sections':{'orarend':{'kovetkezo_7_nap':[{'orak':[]},{'orak':[{'nev':'Matek','kezdes':'08:00','vege':'08:45'}]}]}}}
  result,search,infer=self.pipeline('What classes do I have tomorrow?',[],dashboard=data)
  infer.assert_not_called();search.assert_not_called();self.assertIn('Matek',result['reply'])
 def test_persistent_voice_and_audio_cache(self):
  voice=Mock()
  def write(text,wav):
   wav.setnchannels(1);wav.setsampwidth(2);wav.setframerate(22050);wav.writeframes(b'\0\0'*10)
  voice.synthesize_wav.side_effect=write
  cls=Mock();cls.load.return_value=voice
  server.synthesize.cache_clear();server.voice=None
  try:
   with patch.dict('sys.modules',{'piper':types.SimpleNamespace(PiperVoice=cls)}):
    a=server.synthesize('First');b=server.synthesize('First');server.synthesize('Second')
   self.assertEqual(a,b);cls.load.assert_called_once();self.assertEqual(voice.synthesize_wav.call_count,2)
  finally:server.voice=None;server.synthesize.cache_clear()

if __name__=='__main__':unittest.main()
