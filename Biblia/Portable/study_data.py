"""Build the browser/Android offline study library from the exact bundled iOS data."""
from collections import defaultdict
import json
from pathlib import Path
import re
import shutil
import sqlite3

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parent / 'Biblia'
DEST = HERE / 'web/data/study'


def read(database, sql):
    with sqlite3.connect(SOURCE / (database + '.db')) as conn:
        yield from conn.execute(sql)


def write(name, value):
    file = DEST / (name + '.json')
    file.parent.mkdir(exist_ok=True, parents=True)
    file.write_text(json.dumps(value, ensure_ascii=False, separators=(',', ':')), encoding='utf8')


def grouped(database, sql):
    result = defaultdict(list)
    for key, *values in read(database, sql):
        result[key].append(values[0] if len(values) == 1 else values)
    return result


def by_book(database, sql, prefix):
    books = {}
    for book, chapter, verse, *values in read(database, sql):
        row = books.setdefault(book, {}).setdefault(chapter, {}).setdefault(verse, [])
        row.append(values)
    for book, chapters in books.items():
        write(prefix + '/' + book, chapters)


def build():
    DEST.mkdir(parents=True, exist_ok=True)
    for name in ['places', 'familyTrees', 'peopleTimeline', 'morphologyHU', 'sourceGlosses', 'wordSenseNotes']:
        shutil.copyfile(SOURCE / (name + '.json'), DEST / (name + '.json'))
    for edition, in read('crossReferences', 'SELECT DISTINCT edition FROM address'):
        rows = [list(row) for row in read('crossReferences',
                f"SELECT unit,book,chapter,verse,run FROM address WHERE edition='{edition}' ORDER BY unit")]
        write('address/' + edition, rows)

    groups = {}
    for source, start, end in read('crossReferences', 'SELECT source,start,finish FROM link ORDER BY source,votes DESC,start,finish'):
        groups.setdefault(source // 1000, {}).setdefault(source, []).append([start, end] if start != end else start)
    for part, links in groups.items():
        write('cross/' + str(part), links)
    by_book('study', "SELECT book,chapter,verse,replace(surface,'\\',''),code,roman,gloss,morph FROM words ORDER BY rowid", 'tokens')
    by_book('igeszotar', 'SELECT book,chapter,verse,word,card,start FROM marks ORDER BY rowid', 'marks')
    by_book('kjvStudy', 'SELECT book,chapter,verse,note FROM notes ORDER BY rowid', 'notes')
    by_book('kjvStudy', 'SELECT book,chapter,verse,word,base FROM alignment', 'alignment')
    for prefix, db, table in [('marks','igeszotar','marks'), ('notes','kjvStudy','notes'), ('tokens','study','words'), ('alignment','kjvStudy','alignment')]:
        write(prefix + '/books', [row[0] for row in read(db, 'SELECT DISTINCT book FROM ' + table)])

    catalog, shards = [], {}
    for code, base, lemma, roman, gloss, hu, definition, auto, kind, forms, note, sense in read('study', '''
        SELECT e.code,e.base,e.lemma,e.roman,e.gloss,e.hu,e.definition,e.automatic,
               coalesce(d.kind,''),coalesce(d.forms,''),coalesce(d.note,''),coalesce(d.sense_group,'')
        FROM entries e LEFT JOIN details d ON d.code=e.code ORDER BY e.code'''):
        catalog.append([code, lemma, roman, hu, gloss, forms, note, kind])
        shards.setdefault(base[:3], {})[code] = [base, definition, auto, sense]
    write('catalog', catalog)
    for key, values in shards.items():
        write('lex/' + key, values)
    for table, sql in [('occ', "SELECT code,book,chapter,verse FROM words WHERE code<>'' GROUP BY code,book,chapter,verse ORDER BY min(rowid)"),
                       ('kjvForms', 'SELECT base,word,sum(frequency) AS n FROM alignment GROUP BY base,word ORDER BY n DESC')]:
        data = grouped('study' if table == 'occ' else 'kjvStudy', sql)
        for shard in shards:
            write(table + '/' + shard, {k:v for k,v in data.items() if k.startswith(shard)})
    write('cards', list(read('igeszotar', 'SELECT * FROM cards ORDER BY rowid')))
    write('examples', grouped('translationExamples', 'SELECT base,form,book,chapter,verse,explanation FROM examples ORDER BY base,rank'))
    write('names', grouped('nameMeanings', 'SELECT id,target FROM names'))
    write('readings', grouped('nameMeanings', 'SELECT target,source,hu,original FROM readings'))
    write('spellings', grouped('nameMeanings', 'SELECT name,code FROM spellings'))
    write('headwords', dict((key,[lemma,roman]) for key,lemma,roman in read('nameMeanings', 'SELECT target,lemma,roman FROM headwords')))
    for edition in ['KJV']:
        candidates = grouped('wordCandidates', f"SELECT word,code FROM candidates WHERE edition='{edition}' ORDER BY word,score DESC")
        if edition == 'KJV':
            for word, codes in grouped('study', 'SELECT word,code FROM hints ORDER BY word,score DESC').items():
                candidates[word] = list(dict.fromkeys(candidates[word] + codes))
        write('candidates/' + edition, candidates)
    # Extract the hand-verified glossary from the source so the two builds stay in sync.
    swift = (SOURCE / 'WordStudy.swift').read_text()
    links = {}
    for verse, fields in re.findall(r'"([A-Za-z0-9]+\.\d+\.\d+)":\[([^\]]+)\]', swift):
        links[verse] = dict(re.findall(r'"([^"]+)":"([^"]+)"', fields))
    write('links/KJV', links)



if __name__ == '__main__':
    build()
