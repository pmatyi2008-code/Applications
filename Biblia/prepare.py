"""Build the English reader from the collection's KJV JSON file."""
import json
from pathlib import Path
import re
import sqlite3
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
APP = ROOT / 'Biblia'
PORTABLE = ROOT / 'Portable'
SOURCE = ROOT.parent / 'Dashboard' / 'king_james.json'


def main():
    books = json.loads(SOURCE.read_text(encoding='utf-8-sig'))
    codes = re.findall(r'"(\w+)":', (APP / 'Library.swift').read_text().split('struct Passage')[0])
    if len(books) != 66 or len(set(codes)) != 66 or len(codes) != 66:
        raise ValueError('Expected 66 books in canonical order')
    target = APP / 'bible.sqlite'
    if not target.exists():
        with sqlite3.connect(':memory:') as db:
            db.executescript((ROOT / 'BibleData/schema.sql').read_text())
            db.execute("INSERT INTO translations VALUES ('KJV')")
            position = 0
            for code, book in zip(codes, books):
                db.execute('INSERT INTO books VALUES (?)', (code,))
                for chapter, verses in enumerate(book['chapters'], 1):
                    for verse, text in enumerate(verses, 1):
                        position += 1
                        db.execute("INSERT INTO verses VALUES (NULL,'KJV',?,?,?,?,?,?)",
                                   (code, book['name'], chapter, str(verse), text, position))
            db.commit()
            with sqlite3.connect(target) as output:
                db.backup(output)
            print(f'Created {position} verses')
    else:
        print('Reusing the existing local database')
    for script in ('build_reader.py', 'build_offline.py'):
        subprocess.run([sys.executable, str(PORTABLE / script)], check=True)


if __name__ == '__main__':
    main()
