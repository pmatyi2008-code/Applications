"""Build offline timeline from Theographic json/{people,verses}.json (CC BY-SA 4.0).
Usage: python3 BibleData/build_people_timeline.py people.json verses.json
"""
import collections
import json
import re
import sqlite3
import sys
import unicodedata
from pathlib import Path

APP = Path(__file__).resolve().parents[1] / "Biblia"


def load(path):
    return {r["id"]: r["fields"] for r in json.loads(Path(path).read_text())}


def folded(word):
    plain = "".join(c for c in unicodedata.normalize("NFD", word.lower())
                    if not unicodedata.combining(c))
    return plain.replace("sh", "s").replace("ph", "f").replace("ch", "kh")


people, verses = map(load, sys.argv[1:])
bible = sqlite3.connect(APP / "bible.sqlite")
texts = {f"{b}.{c}.{v}": t for b, c, v, t in bible.execute(
    "select book_id,chapter,verse,text from verses where translation_id='KJV'")}
lexicon = collections.defaultdict(set)
names = {}
titles = {}
result = []
for p in people.values():
    refs = sorted((verses[v] for v in p["verses"] if v in verses), key=lambda v: v["verseID"])
    born = int(p["birthYear"]) if p.get("birthYear") else None
    end = int(p["deathYear"]) if p.get("deathYear") else None
    dated = [v for v in refs if v.get("yearNum")]
    contemporary = [v for v in dated if (born is None or born <= v["yearNum"])
                    and (end is None or v["yearNum"] <= end)]
    first = next(iter(contemporary or dated or refs), {})
    en = p["name"]
    # Accept a dictionary spelling only if it also occurs in a linked verse.
    candidates = collections.Counter()
    for v in refs:
        for w in re.findall(r"[^\W\d_]+", texts.get(v["osisRef"], "")):
            if w.istitle() and (folded(w) == folded(en) or w in lexicon[en]):
                candidates[w] += 1
    name = titles.get(p["displayTitle"]) or names.get(en) or (
        candidates.most_common(1)[0][0] if candidates else en)
    result.append(dict(id=p["personID"], name=name, original=p["displayTitle"],
                       ref=first.get("osisRef", ""), mention=first.get("yearNum") or None,
                       born=born, end=end))
assert len({r["id"] for r in result}) == len(people)
(APP / "peopleTimeline.json").write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
