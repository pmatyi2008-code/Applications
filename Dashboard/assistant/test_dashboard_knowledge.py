import importlib.util
import io
import json
from pathlib import Path
import sys
import types
import unittest
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).parent))
import knowledge
import server

class KnowledgeTests(unittest.TestCase):
    def test_exact_timetable_answer(self):
        snapshot={'sections':{'orarend':{'kerdezett_nap':{'orak':[{'nev':'Turkeys','kezdes':'08:00','vege':'08:40'},{'nev':'Tesi','kezdes':'12:15','vege':'12:55'}]}}}}
        reply=knowledge.dashboard_answer(snapshot,'What classes do I have tomorrow?')
        self.assertIn('2 lessons',reply)
        self.assertIn('Turkish, Tesi',reply)
        self.assertIn('12:55',reply)

    def test_scope(self):
        self.assertEqual(knowledge.choose_scope('What classes do I have tomorrow?'),'dashboard')
        self.assertEqual(knowledge.choose_scope('Search the moon on the Internet'),'web')
        self.assertEqual(knowledge.choose_scope('And tomorrow?','auto','dashboard'),'dashboard')
    def test_snapshot_chooses_relevant_sections(self):
        result=knowledge.pack_dashboard({'captured_at':'2026-10-26T21:00:00Z','sections':{'orarend':{'display':'Matek'},'naptar':{'esemenyek':[{'title':'private appointment'}]}}},'What classes do I have?')
        self.assertEqual(result['captured_at'],'2026-10-26T21:00:00Z')
        self.assertEqual(set(result['sections']),{'orarend'})
    def test_followup_preserves_section_but_changes_day(self):
        days=[{'datum':'2026-10-26'},{'datum':'2026-10-27'}]
        data=knowledge.pack_dashboard({'sections':{'orarend':{'kovetkezo_7_nap':days},'naptar':{}}},'Es holnap?',section_hint=['orarend'])
        self.assertEqual(list(data['sections']),['orarend'])
        self.assertEqual(data['sections']['orarend']['kerdezett_nap']['datum'],'2026-10-27')

    def test_search_only_receives_the_question(self):
        called={}
        class Search:
            def __init__(self,**kwargs):pass
            def text(self,q,**kwargs):
                called['query']=q
                return [{'href':'javascript:alert(1)','title':'bad'},{'href':'https://example.org/info','title':'Info','body':'Public facts'}]
        with patch.dict(sys.modules,{'ddgs':types.SimpleNamespace(DDGS=Search)}):
            result=knowledge.search_web('Public search question')
        self.assertEqual(called['query'],'Public search question')
        self.assertEqual(len(result),1)
    def test_typed_dashboard_question_and_citations(self):
        observed={}
        def infer(request,timeout):
            observed['payload']=json.loads(request.data)
            return io.BytesIO(json.dumps({'message':{'content':'You have math class tomorrow.'}}).encode())
        def speech(args,**kwargs):Path(args[-1]).write_bytes(b'RIFFtest')
        with patch.object(server.urllib.request,'urlopen',infer),patch.object(server,'synthesize',return_value='UklGRnRlc3Q='),patch.object(server,'search_web') as search:
            result=server.answer({'text':'What classes do I have tomorrow?','mode':'dashboard','dashboard':{'captured_at':'now','sections':{'orarend':{'display':'Matek'}}}})
        search.assert_not_called()
        self.assertEqual(result['scope'],'dashboard')
        self.assertEqual(result['snapshot_at'],'now')
        self.assertIn('Matek',observed['payload']['messages'][-1]['content'])
    def test_web_failure_is_explicit_and_does_not_forward_calendar(self):
        observed={}
        def infer(request,timeout):
            observed['evidence']=json.loads(request.data)['messages'][-1]['content']
            return io.BytesIO(json.dumps({'message':{'content':'Search failed.'}}).encode())
        def speech(args,**kwargs):Path(args[-1]).write_bytes(b'RIFFtest')
        with patch.object(server.urllib.request,'urlopen',infer),patch.object(server,'synthesize',return_value='UklGRnRlc3Q='),patch.object(server,'search_web',side_effect=RuntimeError('offline')):
            result=server.answer({'text':'Find the moon','mode':'web','dashboard':{'sections':{'naptar':{'display':'private appointment'}}}})
        self.assertEqual(result['search_status'],'error')
        self.assertNotIn('private appointment',observed['evidence'])

if __name__=='__main__':unittest.main()
