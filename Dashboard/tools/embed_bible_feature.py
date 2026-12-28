"""Embed the generic public schedules into the existing standalone dashboard."""
import json
from pathlib import Path
from build_reading_plan import CODES
ROOT = Path(__file__).resolve().parent.parent
catalog = json.loads((ROOT / 'bible_plan_catalog.json').read_text())
books = json.loads((ROOT / 'king_james.json').read_text(encoding='utf-8-sig'))
source = (ROOT / 'tools/bible_feature.js').read_text()
source = source.replace('__PUBLIC_PLAN_CATALOG__', json.dumps(catalog, ensure_ascii=False, separators=(',', ':')))
source = source.replace('__PUBLIC_BOOK_NAMES__', json.dumps(dict(zip(CODES, (b['name'] for b in books))), ensure_ascii=False))
p = ROOT / 'dashboard.html'
html = p.read_text()
a = html.index('/* BIBLE_PLANS_FEATURE_START */')
b = html.index('/* BIBLE_PLANS_FEATURE_END */', a) + len('/* BIBLE_PLANS_FEATURE_END */')
p.write_text(html[:a] + source.rstrip() + html[b:])
print('Bible plan feature embedded.')
