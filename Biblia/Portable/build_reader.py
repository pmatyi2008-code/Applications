"""Export only the English King James edition to the portable reader."""
import json
from pathlib import Path
import re
import sqlite3

root = Path(__file__).resolve().parent
source = root.parent / 'Biblia'
output = root / 'web' / 'data'


def save(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')


books, names, aliases = {}, {}, {}
with sqlite3.connect((source / 'bible.sqlite').as_uri() + '?mode=ro', uri=True) as db:
    for code, name in db.execute("""SELECT book_id, book_name FROM verses
            WHERE translation_id='KJV' GROUP BY book_id, book_name ORDER BY min(position)"""):
        chapters = {}
        for chapter, verse, text in db.execute("""SELECT chapter, verse, text FROM verses
                WHERE translation_id='KJV' AND book_id=? ORDER BY position""", (code,)):
            chapters.setdefault(chapter, []).append([verse, text])
        books[code] = [name, list(chapters)]
        names[code] = name
        aliases[name.lower().replace(' ', '')] = aliases[code.lower()] = code
        save(output / 'KJV' / (code + '.json'), chapters)
if len(books) != 66:
    raise ValueError('The local database must contain all 66 KJV books')
daily = re.findall(r'\("([^"]+)", "([^"]+)"\)', (source / 'DailyPassage.swift').read_text())
save(output / 'catalog.json', dict(editions={'KJV': books}, names=names, aliases=aliases, daily=daily,
     sections={}, notes={}, topics={}, definitions={}, placesHU={}, english={}))
