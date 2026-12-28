import json
import sys
import unittest
from collections import Counter
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent.parent))
import train_server as server

class BibleTests(unittest.TestCase):
    def test_complete_plan_and_valid_readings(self):
        plan=json.loads(Path('reading_plan.json').read_text())
        self.assertEqual(len(plan['days']),365)
        ids=[c for day in plan['days'] for c in day[2]]
        self.assertEqual(len(ids),1189)
        self.assertEqual(set(Counter(ids).values()),{1})
        for version in ['kjv']:
            books=server.bible_books(version)
            self.assertEqual(len(books),66)
            self.assertEqual(set(ids),{f'{b}.{n}' for b,v in books.items() for n in range(1,len(v['chapters'])+1)})
            for label,_,chapters in plan['days']:
                passage=server.reading_passage(chapters,version)
                self.assertEqual(len(passage['sections']),len(chapters),label)
                for section in passage['sections']:
                    self.assertTrue(section['verses'])
                    self.assertTrue(all(v['text'] for v in section['verses']))
    def test_gospels_interleaved(self):
        days=json.loads(Path('reading_plan.json').read_text())['days']
        self.assertEqual(days[273][2],['LUK.1','JHN.1'])
        self.assertEqual(days[274][2],['MAT.1','LUK.2'])
        self.assertEqual(days[317][2],['MAT.28','MRK.16'])
        self.assertEqual(days[318][2],['LUK.24','JHN.20','JHN.21'])
    def test_passages_and_bad_requests(self):
        for version in ['kjv']:
            p=server.local_passage('JHN.3.36-JHN.4.2',version)
            self.assertEqual([len(s['verses']) for s in p['sections']],[1,2])
            p=server.local_passage('PSA.23.1+JHN.3.16',version)
            self.assertEqual(len(p['sections']),2)
        for ref in ['','JHN.3.0','JHN.3.999','GEN.1.3-1','XXX.1.1']:
            with self.assertRaises(ValueError): server.local_passage(ref)
        with self.assertRaises(ValueError): server.local_passage('JHN.3.16','bogus')

if __name__=='__main__':unittest.main()
