"""Build the offline index from OpenBible.info's cross-references.zip.

Run from the repository root with the downloaded ZIP as the argument.
"""
import csv
import io
import os
import sqlite3
import sys
import tempfile
import zipfile
from collections import defaultdict
from pathlib import Path

APP = Path(__file__).resolve().parents[1] / "Biblia"


def chapters(database, edition):
    result = defaultdict(list)
    with sqlite3.connect(f"file:{database}?mode=ro", uri=True) as db:
        for book, chapter, verse in db.execute(
            "SELECT book_id,chapter,verse FROM verses WHERE translation_id=? ORDER BY position",
            (edition,),
        ):
            result[book, chapter].append(verse)
    return result


def addresses(edition, local, canon):
    for (book, chapter), labels in local.items():
        for label in labels:
            if book == '3John' and chapter == 1 and label == '14':
                continue
            if label.isdecimal() and label in canon.get((book, chapter), []):
                yield (book, chapter, label), (book, chapter, label)


def add_downloadable_editions(db):
    # GetBible KJV shares the AKJV addresses. ASV skips these verse numbers.
    omitted = set("Acts.15.34 Acts.24.7 Acts.28.29 Acts.8.37 John.5.4 Luke.17.36 Luke.23.17 Mark.11.26 Mark.15.28 Mark.7.16 Mark.9.44 Mark.9.46 Matt.17.21 Matt.18.11 Matt.23.14 Rom.16.24".split())
    source = list(db.execute("SELECT book,chapter,verse,unit,run FROM address WHERE edition='KJV' ORDER BY unit"))
    for edition in ("AKJV", "ASV"):
        previous = -2
        region = 0
        for book, chapter, verse, unit, run in source:
            if edition == "ASV" and f"{book}.{chapter}.{verse}" in omitted:
                continue
            if unit != previous + 1:
                region += 1
            db.execute("INSERT INTO address VALUES (?,?,?,?,?,?)", (edition,book,chapter,verse,unit,region))
            previous = unit


def build(archive, target):
    canon = chapters(APP / "bible.sqlite", "KJV")
    canon["3John", 1].append("15")
    keys = [(b, c, v) for (b, c), vs in canon.items() for v in vs]
    ids = {key: i for i, key in enumerate(keys, 1)}
    by_osis = {".".join(map(str, key)): i for key, i in ids.items()}
    db = sqlite3.connect(target)
    try:
        db.executescript("""
            CREATE TABLE address(edition TEXT, book TEXT, chapter INTEGER, verse TEXT,
                unit INTEGER, run INTEGER, PRIMARY KEY(edition,book,chapter,verse),
                UNIQUE(edition,unit)) WITHOUT ROWID;
            CREATE TABLE link(source INTEGER, start INTEGER, finish INTEGER, votes INTEGER,
                PRIMARY KEY(source,start,finish)) WITHOUT ROWID;
        """)
        for edition in ("KJV",):
            local = chapters(APP / "bible.sqlite", edition)
            mapping = sorted((ids[k], addr) for k, addr in addresses(edition, local, canon))
            positions = {key: i for i, key in enumerate(
                (b, c, v) for (b, c), vs in local.items() for v in vs)}
            last_unit = last_pos = -2
            run = 0
            for unit, addr in mapping:
                pos = positions[addr]
                if unit != last_unit + 1 or pos != last_pos + 1:
                    run += 1
                db.execute("INSERT INTO address VALUES (?,?,?,?,?,?)", (edition, *addr, unit, run))
                last_unit, last_pos = unit, pos
        add_downloadable_editions(db)
        with zipfile.ZipFile(archive) as z, z.open("cross_references.txt") as stream:
            rows = csv.reader(io.TextIOWrapper(stream, encoding="utf8"), delimiter="\t")
            assert next(rows)[:3] == ["From Verse", "To Verse", "Votes"]
            for source, target_range, score in rows:
                first, _, last = target_range.partition("-")
                start, finish = by_osis[first], by_osis[last or first]
                if int(score) > 0 and start <= finish and not (start == finish == by_osis[source]):
                    db.execute("INSERT INTO link VALUES(?,?,?,?) ON CONFLICT DO UPDATE SET votes=max(votes,excluded.votes)",
                               (by_osis[source], start, finish, int(score)))
        db.commit()
        assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    finally:
        db.close()


if __name__ == "__main__":
    with tempfile.NamedTemporaryFile(dir=APP, delete=False) as tmp:
        path = Path(tmp.name)
    try:
        build(sys.argv[1], path)
        path.chmod(0o644)
        os.replace(path, APP / "crossReferences.db")
    finally:
        path.unlink(missing_ok=True)
