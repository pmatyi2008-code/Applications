"""Build public Scripture-reference schedules; no account data or devotional prose."""
from concurrent.futures import ThreadPoolExecutor, as_completed
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import time
import urllib.request

ROOT = Path(__file__).resolve().parent.parent
PLANS = [('53240-bible-in-90-days-b90', 'Bible in 90 Days (B90)', 90),
         ('1-robert-roberts', 'Robert Roberts', 365)]


class ScriptureLinks(HTMLParser):
    def __init__(self):
        super().__init__()
        self.refs, self.text, self.hidden = [], [], 0

    def handle_starttag(self, tag, attrs):
        if tag in ('script', 'style'):
            self.hidden += 1
        if tag != 'a' or self.hidden:
            return
        href = dict(attrs).get('href', '')
        match = re.fullmatch(r'/bible/\d+/([A-Z0-9.,+\-]+)\.[A-Z0-9]+', href)
        if match and match[1] not in self.refs:
            self.refs.append(match[1])

    def handle_endtag(self, tag):
        if tag in ('script', 'style'):
            self.hidden = max(0, self.hidden - 1)

    def handle_data(self, data):
        if not self.hidden:
            self.text.append(data)


def read_day(slug, day, total):
    cache = Path('/private/tmp/dashboard-public-plan-pages')
    cache.mkdir(exist_ok=True)
    path = cache / f'{slug}-{day}.html'
    url = f'https://www.bible.com/reading-plans/{slug}/day/{day}'
    if not path.exists():
        for attempt in range(4):
            try:
                with urllib.request.urlopen(url, timeout=45) as response:
                    html = response.read(4_000_000).decode('utf-8')
                path.write_text(html)
                break
            except Exception:
                if attempt == 3:
                    raise
                time.sleep(2 * (attempt + 1))
    parser = ScriptureLinks()
    parser.feed(path.read_text())
    text = ' '.join(' '.join(parser.text).split())
    if not re.search(rf'DAY\s*{day}\s*OF\s*{total}\b', text, re.I):
        raise ValueError(f'Unexpected public day page: {url}')
    if not parser.refs and not re.search(r'grace|catch.?up|rest day', text, re.I):
        raise ValueError(f'No readings and no rest-day label: {url}')
    return parser.refs


def main():
    catalog = {slug: {'name': name, 'source': f'https://www.bible.com/reading-plans/{slug}',
                      'days': [None] * total} for slug, name, total in PLANS}
    with ThreadPoolExecutor(max_workers=4) as pool:
        futures = {pool.submit(read_day, slug, day, total): (slug, day)
                   for slug, _, total in PLANS for day in range(1, total + 1)}
        done = 0
        for future in as_completed(futures):
            slug, day = futures[future]
            catalog[slug]['days'][day - 1] = future.result()
            done += 1
            if done % 50 == 0:
                print(f'{done}/455 public days', flush=True)
    (ROOT / 'bible_plan_catalog.json').write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + '\n')
    print('Public schedules saved: 455 days', flush=True)


if __name__ == '__main__':
    main()
