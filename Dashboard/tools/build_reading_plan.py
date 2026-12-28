"""Build the sourced chapter-level plan; run with extracted BLB PDF text as argv[1]."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CODES = '''GEN EXO LEV NUM DEU JOS JDG RUT 1SA 2SA 1KI 2KI 1CH 2CH EZR NEH EST JOB PSA PRO ECC SNG ISA JER LAM EZK DAN HOS JOL AMO OBA JON MIC NAM HAB ZEP HAG ZEC MAL MAT MRK LUK JHN ACT ROM 1CO 2CO GAL EPH PHP COL 1TH 2TH 1TI 2TI TIT PHM HEB JAS 1PE 2PE 1JN 2JN 3JN JUD REV'''.split()
EN = ['Genesis','Exodus','Leviticus','Numbers','Deuteronomy','Joshua','Judges','Ruth','1 Samuel','2 Samuel','1 Kings','2 Kings','1 Chronicles','2 Chronicles','Ezra','Nehemiah','Esther','Job','Psalms','Proverbs','Ecclesiastes','Song of Solomon','Isaiah','Jeremiah','Lamentations','Ezekiel','Daniel','Hosea','Joel','Amos','Obadiah','Jonah','Micah','Nahum','Habakkuk','Zephaniah','Haggai','Zechariah','Malachi','Matthew','Mark','Luke','John','Acts','Romans','1 Corinthians','2 Corinthians','Galatians','Ephesians','Philippians','Colossians','1 Thessalonians','2 Thessalonians','1 Timothy','2 Timothy','Titus','Philemon','Hebrews','James','1 Peter','2 Peter','1 John','2 John','3 John','Jude','Revelation']
HU = EN
books = dict(zip(CODES, json.loads((ROOT/'king_james.json').read_text(encoding='utf-8-sig'))))
weights = {f'{code}.{c}': sum(len(v) for v in verses) for code, book in books.items() for c, verses in enumerate(book['chapters'], 1)}

def expand(text, names):
    lookup = dict(zip(names, CODES))
    lookup['Psalm'] = 'PSA'
    out = []
    for part in text.split(';'):
        part = part.strip().replace('–','-')
        name = next((n for n in sorted(lookup, key=len, reverse=True) if part == n or part.startswith(n+' ')), None)
        if not name:
            raise ValueError(part)
        code = lookup[name]
        nums = part[len(name):].strip() or f'1-{len(books[code]["chapters"])}'
        for r in nums.split(','):
            lo, _, hi = r.strip().partition('-')
            lo, hi = int(lo), int(hi or lo)
            assert 1 <= lo <= hi <= len(books[code]['chapters']), part
            out.extend(f'{code}.{c}' for c in range(lo, hi+1))
    return out

if __name__ == '__main__':
    text=Path(sys.argv[1]).read_text()
    matches=list(re.finditer(r'(?m)^\s*(\d{1,3})\.\s+',text))
    assert [int(m[1]) for m in matches] == list(range(1,366))
    overrides={331:'1 Thessalonians; 2 Thessalonians',349:'Colossians; Philemon',359:'2 Peter; Jude',361:'2 John; 3 John'}
    days=[]
    for i,m in enumerate(matches):
        raw=' '.join(text[m.end():matches[i+1].start() if i+1<len(matches) else len(text)].split())
        raw=overrides.get(i+1,raw)
        ids=expand(raw,EN)
        parts=[]
        for segment in raw.split(';'):
            name=next(n for n in sorted(EN+['Psalm'],key=len,reverse=True) if segment.strip()==n or segment.strip().startswith(n+' '))
            code='PSA' if name=='Psalm' else CODES[EN.index(name)]
            suffix=segment.strip()[len(name):].strip() or f'1–{len(books[code]["chapters"])}'
            parts.append(HU[CODES.index(code)]+' '+suffix.replace('-','–'))
        days.append(['; '.join(parts),sum(weights[x] for x in ids),ids])
    covered={x for p in days for x in p[2]}
    assert covered==set(weights), ('Missing',set(weights)-covered)
    assert sum(len(p[2]) for p in days)==len(covered), 'Duplicate chapters'
    legacy=json.loads(re.search(r'const PLAN = (\[.*?\]);', (ROOT/'dashboard.html').read_text())[1])
    legacy_ids=[expand(p[0],HU) for p in legacy]
    data={'version':'blb-chronological-v1','source':'https://www.blueletterbible.org/assets-v3/pdf/dbrp/1Yr_ChronologicalPlan.pdf','note':'A chronological approach per chapter based on the Blue Letter Bible. The Gospels are moving parallel; events within each chapter and the dates of certain books cannot be established everywhere.','days':days,'chapter_weights':weights,'legacy_chapters':legacy_ids}
    (ROOT/'reading_plan.json').write_text(json.dumps(data,ensure_ascii=False,indent=2))
    print(f'{len(days)} nap; {len(covered)} fejezet; minden fejezet pontosan egyszer; teljes Biblia.')
