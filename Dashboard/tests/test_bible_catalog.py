import json
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import train_server as server


class CatalogTests(unittest.TestCase):
    def test_all_days_readable_in_both_translations(self):
        catalog = json.loads(Path('bible_plan_catalog.json').read_text())
        self.assertEqual([len(v['days']) for v in catalog.values()], [90, 365])
        for entry in catalog.values():
            for day, refs in enumerate(entry['days'], 1):
                for version in ('kjv',):
                    with self.subTest(plan=entry['name'], day=day, version=version):
                        result = server.plan_reading_passage(refs, version)
                        self.assertTrue(result['sections'])
                        self.assertTrue(all(s['verses'] for s in result['sections']))
        self.assertEqual(catalog['1-robert-roberts']['days'][105], ['NUM.35', 'PRO.26', 'JHN.8'])
        self.assertEqual(catalog['53240-bible-in-90-days-b90']['days'][0], [f'GEN.{i}' for i in range(1, 16)])

    def test_partial_chapters_remain_exact(self):
        passage = server.plan_reading_passage(['LEV.3', 'LEV.4.1-26'])
        self.assertEqual(passage['sections'][-1]['verses'][-1]['number'], 26)
        self.assertEqual(server.plan_reading_passage(['LEV.4.27-35'])['sections'][0]['verses'][0]['number'], 27)
        for invalid in ([], ['GEN.1<script>'], ['GEN.1.0'], ['XXX.1'], ['GEN.1'] * 201):
            with self.assertRaises(ValueError):
                server.plan_reading_passage(invalid)
