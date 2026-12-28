"""Extract notes and word correspondences from eBible.org's eng-kjv_usfx.zip."""
import argparse
from pathlib import Path
import re
import sqlite3
import tempfile
import xml.etree.ElementTree as ET
import zipfile

from build_reader import BOOKS

USFM = """GEN EXO LEV NUM DEU JOS JDG RUT 1SA 2SA 1KI 2KI 1CH 2CH EZR NEH EST JOB PSA PRO ECC SNG ISA JER LAM EZK DAN HOS JOL AMO OBA JON MIC NAM HAB ZEP HAG ZEC MAL MAT MRK LUK JHN ACT ROM 1CO 2CO GAL EPH PHP COL 1TH 2TH 1TI 2TI TIT PHM HEB JAS 1PE 2PE 1JN 2JN 3JN JUD REV""".split()


def build(archive, output):
    with zipfile.ZipFile(archive) as source:
        root = ET.fromstring(source.read("eng-kjv_usfx.xml"))
    names = dict(zip(USFM, BOOKS, strict=True))
    with tempfile.TemporaryDirectory(dir=output.parent) as staging:
        path = Path(staging) / "notes.db"
        db = sqlite3.connect(path)
        db.executescript("""
          CREATE TABLE notes(book TEXT, chapter INTEGER, verse TEXT, note TEXT);
          CREATE INDEX note_at ON notes(book,chapter,verse);
          CREATE TABLE alignment(book TEXT, chapter INTEGER, verse TEXT, word TEXT, base TEXT, frequency INTEGER,
            PRIMARY KEY(book,chapter,verse,word,base)) WITHOUT ROWID;
        """)
        for book in root.findall("book"):
            name = names.get(book.get("id"))
            if not name:
                continue
            chapter = verse = None
            for element in book.iter():
                if element.tag == "c":
                    chapter, verse = element.get("id"), None
                elif element.tag == "v":
                    verse = element.get("id")
                elif element.tag == "ve":
                    verse = None
                elif chapter and verse and element.tag == "f":
                    content = " ".join(" ".join(child.itertext()) for child in element if child.tag != "fr")
                    content = " ".join(content.split())
                    if content:
                        db.execute("INSERT INTO notes VALUES (?,?,?,?)", (name, chapter, verse, content))
                elif chapter and verse and element.tag == "w":
                    word = "".join(element.itertext()).strip().lower()
                    for base in element.get("s", "").split():
                        if re.fullmatch("[GH][0-9]+", base) and word:
                            db.execute("INSERT INTO alignment VALUES (?,?,?,?,?,1) ON CONFLICT DO UPDATE SET frequency=frequency+1",
                                       (name, chapter, verse, word, base[0]+base[1:].zfill(4)))
        db.execute("CREATE INDEX by_original ON alignment(base,word)")
        db.commit()
        print(db.execute("SELECT count(*) FROM notes").fetchone(), db.execute("SELECT count(*) FROM alignment").fetchone())
        db.close()
        path.replace(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    build(args.archive, args.output)
