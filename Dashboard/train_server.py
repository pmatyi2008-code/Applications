#!/usr/bin/env python3
"""Local dashboard server. The train panel uses a bundled timetable and live delays when available."""
import gzip
import secrets
import json
import ssl
import os
import re
import subprocess
import sys
import threading
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta
from pathlib import Path
from functools import lru_cache
from html import unescape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

# Unofficial, undocumented endpoints can change any time!
URL = "https://vonatinfo.mav.hu/map.aspx/getData"
PAYLOAD = {"a": "TRAINS", "jo": {"history": False, "id": False}}
HEADERS = {
    "Content-Type": "application/json; charset=UTF-8",
    "Accept": "application/json, text/javascript, */*; q=0.01",
    "X-Requested-With": "XMLHttpRequest",
    "User-Agent": "Mozilla/5.0",
}
INTERVAL = 30   # seconds
PORT = 8765
# Presence-controlled display. The phone’s IP (iPhone: Settings > Wi-Fi > (i) > IP address).
# It’s worth giving him a fixed IP in the router = function is off.
PHONE_IPS = tuple(ip.strip() for ip in os.getenv("DASHBOARD_PHONE_IPS", "").split(",") if ip.strip())
CHECK_EVERY = 15        # Check every second
OFF_AFTER = 300         # so many seconds after inaccessible, turn off the display
# Daily ververs from your Version Bible app (Verse of the Day). You need a development account and app key:
# The API returns a reference. The verse text is read locally.
YVP_APP_KEY = os.environ.get("YVP_APP_KEY", "").strip()
YVP_BIBLE_ID = 84  # only for --bibles auxiliary command; daily text is local
BIBLE_FILES = {"kjv": Path(__file__).resolve().with_name("king_james.json")}
BIBLE_NAMES = {"kjv": "King James Version"}
# Night period: when the display is switched off regardless of phone. "" = nincs ilyen.
QUIET_FROM = "23:00"
QUIET_TO = "06:00"
# True: at the beginning of the night period, the machine will also fall asleep (you need a wake-up call, see description).
NIGHT_SLEEP = False
GODOLLO_LON = 19.355   # Longitude threshold west of the station
ARRIVAL_AT = {"S80": "Akadémiaújtelep", "IR85": "Keleti", "IR87": "Keleti"}

# Example schedule, 31 August to 12 December 2026.
# 80a Hatvan, Budapest signs). S80, IR85 and IR87 trains from Gödöllő to Budapest-Keleti:
#   (line, train number, "Departure from the pit", "arrival"[, "place of arrival"])
# Arrival at S80 to Akadémiaújtelep, IR85 / IR87 to Budapest-Keleti.
# The line is given by the timetable mark (S80 / IR85 / IR87), which corresponds to the rule:
# stop at Akadémiaújtelep -> S80, otherwise of Eger IR87, Gyöngyös IR85.
# A new schedule will come after 12 December, these two lists should be updated.
# On holidays the weekend list is valid, this program does not recognize from itself.
TIMETABLE = [   # Monday to Friday (working days)
    ("S80", "3019", "03:46", "04:08"),
    ("S80", "3029", "04:16", "04:38"),
    ("S80", "3119", "04:46", "05:08"),
    ("IR85", "3039", "05:06", "05:35"),
    ("S80", "3129", "05:16", "05:38"),
    ("S80", "3139", "05:46", "06:08"),
    ("IR85", "3049", "06:06", "06:35"),
    ("S80", "3149", "06:16", "06:38"),
    ("IR87", "5509", "06:36", "07:05"),
    ("S80", "3159", "06:46", "07:08"),
    ("IR85", "3017", "07:06", "07:35"),
    ("S80", "3117", "07:16", "07:38"),
    ("IR87", "559", "07:36", "08:05"),
    ("S80", "3127", "07:46", "08:08"),
    ("IR85", "3027", "08:06", "08:35"),
    ("S80", "3137", "08:16", "08:38"),
    ("IR87", "549", "08:36", "09:05"),
    ("S80", "3147", "08:46", "09:08"),
    ("IR85", "3037", "09:06", "09:35"),
    ("S80", "3157", "09:16", "09:38"),
    ("IR87", "547", "09:36", "10:05"),
    ("S80", "3167", "09:46", "10:08"),
    ("IR85", "3047", "10:06", "10:35"),
    ("S80", "3115", "10:16", "10:38"),
    ("IR87", "557", "10:36", "11:05"),
    ("S80", "3125", "10:46", "11:08"),
    ("IR85", "3015", "11:06", "11:35"),
    ("S80", "3135", "11:16", "11:38"),
    ("IR87", "5507", "11:36", "12:05"),
    ("S80", "3145", "11:46", "12:08"),
    ("IR85", "3025", "12:06", "12:35"),
    ("IR87", "545", "12:36", "13:05"),
    ("S80", "3165", "12:46", "13:08"),
    ("IR85", "3035", "13:06", "13:35"),
    ("S80", "3175", "13:16", "13:38"),
    ("IR87", "5505", "13:36", "14:05"),
    ("S80", "3185", "13:46", "14:08"),
    ("IR85", "3045", "14:06", "14:35"),
    ("S80", "3113", "14:16", "14:38"),
    ("IR87", "555", "14:36", "15:05"),
    ("S80", "3123", "14:46", "15:08"),
    ("IR85", "3013", "15:06", "15:35"),
    ("S80", "3133", "15:16", "15:38"),
    ("IR87", "5503", "15:36", "16:05"),
    ("S80", "3143", "15:46", "16:08"),
    ("IR85", "3023", "16:06", "16:35"),
    ("S80", "3153", "16:16", "16:38"),
    ("IR87", "543", "16:36", "17:05"),
    ("S80", "3163", "16:46", "17:08"),
    ("IR85", "3033", "17:06", "17:35"),
    ("S80", "3173", "17:16", "17:38"),
    ("IR87", "5513", "17:36", "18:05"),
    ("S80", "3183", "17:46", "18:08"),
    ("S80", "3111", "18:16", "18:38"),
    ("IR87", "553", "18:36", "19:05"),
    ("S80", "3121", "18:46", "19:08"),
    ("IR85", "3011", "19:06", "19:35"),
    ("S80", "3131", "19:16", "19:38"),
    ("IR87", "551", "19:36", "20:05"),
    ("S80", "3141", "19:46", "20:08"),
    ("IR85", "3021", "20:06", "20:35"),
    ("IR87", "541", "20:36", "21:05"),
    ("S80", "3161", "20:46", "21:08"),
    ("IR85", "3031", "21:06", "21:35"),
    ("S80", "3171", "21:16", "21:38"),
    ("IR87", "5501", "21:36", "22:05"),
    ("S80", "3181", "21:46", "22:08"),
    ("IR85", "3041", "22:06", "22:35"),
    ("S80", "3191", "22:16", "22:55", "Keleti"),
    # MAV 80a official table, page 457: late passenger services to Keleti.
    ("Person", "5011", "22:51", "23:30", "Keleti"),
    ("Person", "3061", "23:26", "00:05", "Keleti"),
]

TIMETABLE_WEEKEND = [   # Saturday, Sunday
    ("S80", "3029", "04:16", "04:38"),
    ("S80", "3119", "04:46", "05:08"),
    ("IR85", "3039", "05:06", "05:35"),
    ("S80", "3129", "05:16", "05:38"),
    ("S80", "3139", "05:46", "06:08"),
    ("IR85", "3049", "06:06", "06:35"),
    ("S80", "3149", "06:16", "06:38"),
    ("IR87", "5509", "06:36", "07:05"),
    ("S80", "3159", "06:46", "07:08"),
    ("IR85", "3017", "07:06", "07:35"),
    ("S80", "3117", "07:16", "07:38"),
    ("IR87", "559", "07:36", "08:05"),
    ("IR85", "3027", "08:06", "08:35"),
    ("S80", "3137", "08:16", "08:38"),
    ("IR87", "549", "08:36", "09:05"),
    ("S80", "3147", "08:46", "09:08"),
    ("IR85", "3037", "09:06", "09:35"),
    ("S80", "3157", "09:16", "09:38"),
    ("IR87", "547", "09:36", "10:05"),
    ("S80", "3167", "09:46", "10:08"),
    ("IR85", "3047", "10:06", "10:35"),
    ("S80", "3115", "10:16", "10:38"),
    ("IR87", "557", "10:36", "11:05"),
    ("S80", "3125", "10:46", "11:08"),
    ("IR85", "3015", "11:06", "11:35"),
    ("S80", "3135", "11:16", "11:38"),
    ("IR87", "5507", "11:36", "12:05"),
    ("S80", "3145", "11:46", "12:08"),
    ("IR85", "3025", "12:06", "12:35"),
    ("IR87", "545", "12:36", "13:05"),
    ("S80", "3165", "12:46", "13:08"),
    ("IR85", "3035", "13:06", "13:35"),
    ("S80", "3175", "13:16", "13:38"),
    ("IR87", "5505", "13:36", "14:05"),
    ("S80", "3185", "13:46", "14:08"),
    ("IR85", "3045", "14:06", "14:35"),
    ("S80", "3113", "14:16", "14:38"),
    ("IR87", "555", "14:36", "15:05"),
    ("S80", "3123", "14:46", "15:08"),
    ("IR85", "3013", "15:06", "15:35"),
    ("S80", "3133", "15:16", "15:38"),
    ("IR87", "5503", "15:36", "16:05"),
    ("S80", "3143", "15:46", "16:08"),
    ("IR85", "3023", "16:06", "16:35"),
    ("S80", "3153", "16:16", "16:38"),
    ("IR87", "543", "16:36", "17:05"),
    ("S80", "3163", "16:46", "17:08"),
    ("IR85", "3033", "17:06", "17:35"),
    ("S80", "3173", "17:16", "17:38"),
    ("IR87", "5513", "17:36", "18:05"),
    ("S80", "3183", "17:46", "18:08"),
    ("S80", "3111", "18:16", "18:38"),
    ("IR87", "553", "18:36", "19:05"),
    ("S80", "3121", "18:46", "19:08"),
    ("IR85", "3011", "19:06", "19:35"),
    ("S80", "3131", "19:16", "19:38"),
    ("IR87", "551", "19:36", "20:05"),
    ("S80", "3141", "19:46", "20:08"),
    ("IR85", "3021", "20:06", "20:35"),
    ("IR87", "541", "20:36", "21:05"),
    ("S80", "3161", "20:46", "21:08"),
    ("IR85", "3031", "21:06", "21:35"),
    ("S80", "3171", "21:16", "21:38"),
    ("IR87", "5501", "21:36", "22:05"),
    ("S80", "3181", "21:46", "22:08"),
    ("IR85", "3041", "22:06", "22:35"),
    ("S80", "3191", "22:16", "22:55", "Keleti"),
    # MAV 80a official table, page 457: late passenger services to Keleti.
    ("Person", "5011", "22:51", "23:30", "Keleti"),
    ("Person", "3061", "23:26", "00:05", "Keleti"),
]

state = {"items": [], "live": 0, "updated": None, "error": None, "verse": None, "verses": {}, "verse_error": None}


def fetch():
    req = urllib.request.Request(URL, data=json.dumps(PAYLOAD).encode(), headers=HEADERS, method="POST")
    with urllib.request.urlopen(req, timeout=20) as r:
        raw = r.read()
    if raw[:2] == b"\x1f\x8b":   # the server can also send a response compressed (gzip)
        raw = gzip.decompress(raw)
    text = raw.decode("utf-8", errors="replace")
    try:
        trains = json.loads(text)["d"]["result"]["Trains"]["Train"]
    except (ValueError, KeyError, TypeError):
        raise RuntimeError("Unexpected response, the beginning: " + text[:300])
    return trains if isinstance(trains, list) else [trains]


def get(t, name):
    return t.get("@" + name, t.get(name))


def num(x):
    try:
        return float(str(x).replace(",", "."))
    except (TypeError, ValueError):
        return None


def norm(s):
    s = unicodedata.normalize("NFKD", s)
    return "".join(c for c in s if not unicodedata.combining(c)).lower()


def classify(rec, relation):
    n = norm(relation)
    k = n.find("keleti")
    if k < 0:
        return None
    if "akademiaujtelep" in norm(json.dumps(rec, ensure_ascii=False)):
        return "S80"   # the feed itself mentions the station

    def origin(name):
        m = re.search(r"\b" + name + r"\b", n)
        return bool(m and m.start() < k)

    if any(origin(o) for o in ("godollo", "aszod", "fuzesabony")):
        return "S80"
    if origin("gyongyos"):
        return "IR85?"
    if origin("eger"):
        return "IR87?"
    return None


def at(hm, base):
    h, m = map(int, hm.split(":"))
    return base.replace(hour=h, minute=m, second=0, microsecond=0)


def find(feed, number):
    if number in feed:
        return feed[number]
    for k, v in feed.items():
        if k.endswith(number):   # pl. 3159 -> 553159
            return v
    return None


def build(feed, now=None):
    now = now or datetime.now()
    grace = now - timedelta(minutes=2)
    items = []
    today_table = TIMETABLE if now.weekday() < 5 else TIMETABLE_WEEKEND
    if today_table:
        # Include yesterday for heavily delayed night trains and tomorrow for rollover.
        for offset in (-1, 0, 1):
            service_day = now + timedelta(days=offset)
            table = TIMETABLE if service_day.weekday() < 5 else TIMETABLE_WEEKEND
            for row in table:
                line, nr, dep, arr = row[:4]
                name = row[4] if len(row) > 4 else ARRIVAL_AT[line]
                planned = at(dep, service_day)
                # Live feed has no service date. Never apply today's delay to tomorrow.
                eligible = offset <= 0 and abs((planned - now).total_seconds()) <= 6 * 3600
                t = find(feed, nr) if eligible else None
                delay = t["delay"] if t else None
                shift = timedelta(minutes=delay or 0)
                d = planned + shift
                if d < grace:
                    continue
                a = at(arr, service_day)
                if a < planned:
                    a += timedelta(days=1)
                a += shift
                days = (d.date() - now.date()).days
                label = "Tomorrow" if days == 1 else d.strftime("%m.%d.") if days > 1 else ""
                items.append({"line": line, "number": nr, "dep": f"{d:%H:%M}", "arr": f"{a:%H:%M}",
                              "departure_date": d.date().isoformat(), "arrival_date": a.date().isoformat(),
                              "day_label": label, "arr_name": name, "delay": delay,
                              "text": t["relation"] if t else "", "_k": d.timestamp()})
    else:
        mine = sorted((f for f in feed.values()
                       if f["line"] and (f["lon"] is None or f["lon"] >= GODOLLO_LON - 0.004)),
                      key=lambda f: 99 if f["lon"] is None else f["lon"])
        for i, f in enumerate(mine):
            items.append({"line": f["line"], "dep": None, "arr": None,
                          "arr_name": ARRIVAL_AT[f["line"].rstrip("?")], "delay": f["delay"],
                          "text": f["relation"], "_k": now.timestamp() + i})
    items.sort(key=lambda x: x["_k"])
    for x in items:
        del x["_k"]
    return items[:8]


def poll():
    try:
        feed = {}
        for t in fetch():
            rel = str(get(t, "Relation") or "")
            feed[str(get(t, "TrainNumber") or "")] = {
                "delay": int(num(get(t, "Delay")) or 0), "lon": num(get(t, "Lon")),
                "relation": rel, "line": classify(t, rel),
            }
        state.update(items=build(feed), live=sum(1 for f in feed.values() if f["line"]),
                     updated=datetime.now().strftime("%H:%M:%S"), error=None)
    except Exception as e:   # old data remains, the error goes out in a separate field
        if not state['items']:
            state['items'] = build({})  # Offline should be scheduled on departure
        state["error"] = f"{type(e).__name__}: {e}"[:300]


def show():
    print(f"\n[{datetime.now():%H:%M:%S}] ", end="")
    if state["error"]:
        print("HIBA:", state["error"])
        return
    print(f"{len(state['items'])} train on list")
    for it in state["items"]:
        d = it["delay"]
        late = "menetrend" if d is None else (f"+{d} p" if d > 0 else "in time")
        what = f"Gödöllő {it['dep']} -> {it['arr_name']} {it['arr']}" if it["dep"] else it["text"]
        print(f"  {it['line']:<5} {late:>9}  {what}")


def ping(ip):
    if sys.platform == "win32":
        cmd = ["ping", "-n", "1", "-w", "1500", ip]
    elif sys.platform == "darwin":
        cmd = ["ping", "-c", "1", "-W", "1500", ip]
    else:
        cmd = ["ping", "-c", "1", "-W", "2", ip]
    try:
        kw = {"creationflags": 0x08000000} if sys.platform == "win32" else {}   # nincs konzolablak
        r = subprocess.run(cmd, capture_output=True, timeout=8, **kw)
    except Exception:
        return False
    out = r.stdout.decode(errors="replace").upper()
    return r.returncode == 0 and (sys.platform != "win32" or "TTL=" in out)


def phone_home():
    for ip in PHONE_IPS:
        for _ in range(3):
            if ping(ip):
                return True
    return False


def display(on):
    try:
        if sys.platform == "win32":
            import ctypes
            from ctypes import wintypes
            u = ctypes.windll.user32
            u.SendMessageTimeoutW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM,
                                              wintypes.LPARAM, wintypes.UINT, wintypes.UINT, ctypes.c_void_p]
            if on:
                u.mouse_event(0x0001, 1, 0, 0, 0)    # 1 pixel mouse move wakes the screen
                u.mouse_event(0x0001, -1, 0, 0, 0)
            # WM_SYSCOMMAND / SC_MONITORPOWER: -1 = be, 2 = ki
            u.SendMessageTimeoutW(0xFFFF, 0x0112, 0xF170, -1 if on else 2, 2, 1000, None)
        elif sys.platform == "darwin":
            subprocess.run(["caffeinate", "-u", "-t", "3"] if on else ["pmset", "displaysleepnow"], timeout=10)
        else:
            print("  (display control is not implemented on this system)")
    except Exception as e:
        print("  Display Control Error:", e)


def in_quiet(now=None):
    if not (QUIET_FROM and QUIET_TO):
        return False
    n = (now or datetime.now()).strftime("%H:%M")
    if QUIET_FROM < QUIET_TO:
        return QUIET_FROM <= n < QUIET_TO
    return n >= QUIET_FROM or n < QUIET_TO      # cross-border period of midnight


def sleep_pc():
    try:
        if sys.platform == "win32":
            subprocess.run(["rundll32.exe", "powrprof.dll,SetSuspendState", "0", "1", "0"], timeout=30)
        elif sys.platform == "darwin":
            subprocess.run(["pmset", "sleepnow"], timeout=30)
    except Exception as e:
        print("  Malfunction:", e)


def presence_loop(dry=False):
    off_after = 45 if dry else OFF_AFTER
    last_seen = time.time()   # Do not switch off immediately on departure
    shown = None
    while True:
        stamp = f"[{datetime.now():%H:%M:%S}]"
        if in_quiet():   # night: once it turns off (and if you ask, it falls asleep), then leave it alone
            if shown is not False:
                print(f"{stamp} Night period ({QUIET_FROM}-{QUIET_TO}) -> display" + (" (teszt)" if dry else ""), flush=True)
                shown = False
                if not dry:
                    display(False)
                    if NIGHT_SLEEP:
                        print(f"{stamp} The machine falls asleep, awakening {QUIET_TO}-kor", flush=True)
                        sleep_pc()
            time.sleep(CHECK_EVERY)
            continue
        here = phone_home()
        now = time.time()
        stamp = f"[{datetime.now():%H:%M:%S}]"
        gone = int(now - last_seen)
        if here:
            last_seen = now
            gone = 0
            if shown is not True:
                print(f"{stamp} Telephone on the network -> Display BE" + (" (teszt)" if dry else ""), flush=True)
                if not dry:
                    display(True)
                shown = True
        elif now - last_seen >= off_after and shown is not False:
            print(f"{stamp} A telefon {gone} mp-e not responding -> display" + (" (teszt)" if dry else ""), flush=True)
            if not dry:
                display(False)
            shown = False
        if here:
            print(f"{stamp} Telephone: available", flush=True)
        else:
            left = max(0, int(off_after - gone))
            print(f"{stamp} Telephone: not responding ({gone} mp-e), "
                  + ("the display is off" if shown is False else f"off {left} seconds after"), flush=True)
        time.sleep(CHECK_EVERY)


YVP = "https://api.youversion.com/v1"
verse_try = {"day": None, "at": 0.0}


@lru_cache(maxsize=1)
def yvp_ssl_context():
    # Keep certificate and hostname validation enabled; extend Windows CA roots.
    context = ssl.create_default_context()
    try:
        import certifi
    except ImportError:
        pass
    else:
        context.load_verify_locations(certifi.where())
    return context


def yvp(path, params=None):
    url = YVP + path + ("?" + urllib.parse.urlencode(params, doseq=True) if params else "")
    req = urllib.request.Request(url, headers={"X-YVP-App-Key": YVP_APP_KEY, "Accept": "application/json",
                                               "User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=15, context=yvp_ssl_context()) as r:
        raw = r.read()
    if raw[:2] == b"\x1f\x8b":
        raw = gzip.decompress(raw)
    return json.loads(raw.decode("utf-8"))


# JSON’s books are in the usual order of 66 books of the Protestant Bible.
USFM_BOOKS = """GEN EXO LEV NUM DEU JOS JDG RUT 1SA 2SA 1KI 2KI 1CH 2CH
EZR NEH EST JOB PSA PRO ECC SNG ISA JER LAM EZK DAN HOS JOL AMO OBA JON
MIC NAM HAB ZEP HAG ZEC MAL MAT MRK LUK JHN ACT ROM 1CO 2CO GAL EPH PHP
COL 1TH 2TH 1TI 2TI TIT PHM HEB JAS 1PE 2PE 1JN 2JN 3JN JUD REV""".split()


@lru_cache(maxsize=2)
def bible_books(version="kjv"):
    if version not in BIBLE_FILES:
        raise ValueError("Unknown translation")
    books = json.loads(BIBLE_FILES[version].read_text(encoding="utf-8-sig"))
    if len(books) != len(USFM_BOOKS):
        raise ValueError("Incomplete Bible database. Expected 66 books.")
    return dict(zip(USFM_BOOKS, books))


def local_passage(passage_id, version="kjv"):
    books = bible_books(version)
    texts, refs, sections = [], [], []
    previous_book = previous_chapter = None

    def endpoint(value, default_book, default_chapter):
        m = re.fullmatch(r"(?:(?P<book>[A-Z0-9]{3})\.)?(?:(?P<chapter>\d+)\.)?(?P<verse>\d+)", value)
        if not m:
            raise ValueError(f"Invalid passage format: {value}")
        book = m['book'] or default_book
        chapter = int(m['chapter']) if m['chapter'] else default_chapter
        if book not in books or chapter is None:
            raise ValueError(f"Unknown book or chapter: {value}")
        verse = int(m['verse'])
        chapters = books[book]['chapters']
        if not (1 <= chapter <= len(chapters) and 1 <= verse <= len(chapters[chapter - 1])):
            raise ValueError(f"Verse not found: {book}.{chapter}.{verse}")
        return book, chapter, verse

    for part in re.split(r"[+,;]", passage_id.upper()):
        bounds = part.strip().split('-')
        if len(bounds) > 2:
            raise ValueError(f"Unknown range of vertigo: {part}")
        book, chapter, verse = endpoint(bounds[0], previous_book, previous_chapter)
        end_book, end_chapter, end_verse = endpoint(bounds[-1], book, chapter)
        if end_book != book or (end_chapter, end_verse) < (chapter, verse):
            raise ValueError(f"Invalid range of vermouth: {part}")
        for c in range(chapter, end_chapter + 1):
            chapter_text = books[book]['chapters'][c - 1]
            first = verse if c == chapter else 1
            last = end_verse if c == end_chapter else len(chapter_text)
            verses = []
            for number, v in enumerate(chapter_text[first - 1:last], first):
                text = unescape(re.sub(r"<[^>]+>", "", v))
                text = re.sub(r"\s+", " ", text).strip()
                if not text:
                    raise ValueError(f"Missing Vertical Text: {part}")
                texts.append(text)
                verses.append({"number": number, "text": text})
            sections.append({"book": book, "chapter": c, "title": f"{books[book]['name']} {c}", "verses": verses})
        label = f"{books[book]['name']} {chapter}:{verse}"
        if (chapter, verse) != (end_chapter, end_verse):
            label += f"–{end_verse}" if chapter == end_chapter else f"–{end_chapter}:{end_verse}"
        refs.append(label)
        previous_book, previous_chapter = end_book, end_chapter
    return {"text": " ".join(texts), "ref": "; ".join(refs),
            "version": BIBLE_NAMES[version], "copyright": "", "passage_id": passage_id, "sections": sections}


def daily_verse(version="kjv"):
    day = datetime.now().timetuple().tm_yday
    usfm = yvp(f"/verse-of-the-days/{day}")["passage_id"]
    return local_passage(usfm, version)


def update_verse():
    if not YVP_APP_KEY:
        return
    now = datetime.now()
    key = (now.year, now.timetuple().tm_yday)
    if verse_try["day"] == key and state["verse"]:
        return                                  # I’ve got it now
    if time.time() - verse_try["at"] < 300:
        return                                  # try again every 5 minutes after error
    verse_try["at"] = time.time()
    try:
        verse = daily_verse("kjv")
        english = local_passage(verse["passage_id"], "kjv")
        # One day API search; The same spell in both translations.
        state["verses"] = {"kjv": english}
        state["verse"] = verse
        state["verse_error"] = None
        verse_try["day"] = key
    except Exception as e:
        state["verse_error"] = f"{type(e).__name__}: {e}"[:200]


def reading_passage(chapter_ids, version="kjv"):
    books = bible_books(version)
    sections, refs = [], []
    if not chapter_ids or len(chapter_ids) > 200:
        raise ValueError("1 - Chapter 200 may be provided")
    for chapter_id in chapter_ids:
        code, c = chapter_id.split('.')
        c = int(c)
        if code not in books or not 1 <= c <= len(books[code]['chapters']):
            raise ValueError("No chapter found")
        chapter = books[code]['chapters'][c - 1]
        title = f"{books[code]['name']} {c}"
        refs.append(title)
        sections.append({"book": code, "chapter": c, "title": title,
                         "verses": [{"number": i, "text": unescape(re.sub(r"<[^>]+>", "", text)).strip()}
                                    for i, text in enumerate(chapter, 1)]})
    return {"ref": "; ".join(refs), "version": BIBLE_NAMES[version], "sections": sections}


def plan_reading_passage(references, version="kjv"):
    if not references or len(references) > 200:
        raise ValueError("May be used for 1 - 200")
    sections, labels = [], []
    for reference in references:
        if re.fullmatch(r"[A-Z0-9]{3}\.\d+", reference):
            passage = reading_passage([reference], version)
        elif re.fullmatch(r"[A-Z0-9]{3}\.\d+\.\d+(?:-(?:[A-Z0-9]{3}\.\d+\.)?\d+)?", reference):
            passage = local_passage(reference, version)
        else:
            raise ValueError("Invalid design goggles")
        sections.extend(passage['sections'])
        labels.append(passage['ref'])
    return {"ref": "; ".join(labels), "version": BIBLE_NAMES[version], "sections": sections}


CALENDAR_TOKEN = secrets.token_urlsafe(32)


def calendar_same_origin(handler):
    host = handler.headers.get("Host", "")
    try:
        if urllib.parse.urlsplit("http://" + host).hostname not in ("127.0.0.1", "localhost", "::1"):
            return False
    except ValueError:
        return False
    origin = handler.headers.get("Origin")
    return not origin or origin == "http://" + host


class Handler(BaseHTTPRequestHandler):
    def do_OPTIONS(self):
        if self.path.startswith('/bible/bridge/'):
            import bible_bridge
            origin = self.headers.get('Origin', '')
            if not bible_bridge.extension_origin(origin):
                return self.send_private({'error': 'Unauthorized origin.'}, 403)
            self.send_response(204)
            self.send_header('Access-Control-Allow-Origin', origin)
            self.send_header('Access-Control-Allow-Methods', 'POST, OPTIONS')
            self.send_header('Access-Control-Allow-Headers', 'Content-Type, X-Bible-Bridge-Token')
            self.send_header('Access-Control-Allow-Private-Network', 'true')
            self.send_header('Vary', 'Origin')
            self.send_header('Content-Length', '0')
            self.end_headers()
            return
        self.send_error(404)

    def bible_request(self, method, path):
        import bible_bridge
        origin = self.headers.get('Origin', '')
        extension = path.startswith('/bible/bridge/')
        host = self.headers.get('Host', '').split(':')[0]
        if host not in ('127.0.0.1', 'localhost'):
            return self.send_private({'error': 'Only local access allowed.'}, 403)
        if extension:
            if method != 'POST' or not bible_bridge.extension_origin(origin):
                return self.send_private({'error': 'Unauthorized origin.'}, 403)
        elif not calendar_same_origin(self) or not secrets.compare_digest(self.headers.get('X-Dashboard-Token', ''), CALENDAR_TOKEN):
            return self.send_private({'error': 'Available only from the local dashboard.'}, 403)
        cors = origin if extension else None
        try:
            data = None
            if method == 'POST':
                length = int(self.headers.get('Content-Length', '0'))
                if not 0 < length <= 24000:
                    raise ValueError('Wrong request size.')
                data = json.loads(self.rfile.read(length))
            if method == 'GET' and path == '/bible/plans':
                return self.send_private(bible_bridge.snapshot())
            if method == 'GET' and path == '/bible/extension.zip':
                return self.send_private(bible_bridge.extension_zip(), content_type='application/zip')
            if method == 'POST' and path == '/bible/pairing':
                return self.send_private(bible_bridge.make_pairing())
            if method == 'POST' and path == '/bible/complete':
                return self.send_private(bible_bridge.request_completion(data.get('plan_id'), data.get('day')))
            if method == 'POST' and path == '/bible/disconnect':
                bible_bridge.disconnect()
                return self.send_private({'ok': True})
            if extension and path == '/bible/bridge/pair':
                return self.send_private(bible_bridge.pair(data.get('code'), origin), cors_origin=cors)
            if extension and path == '/bible/bridge/claim':
                return self.send_private(bible_bridge.claim_completion(self.headers.get('X-Bible-Bridge-Token', ''), origin), cors_origin=cors)
            if extension and path == '/bible/bridge/active':
                return self.send_private(bible_bridge.completion_active(data, self.headers.get('X-Bible-Bridge-Token', ''), origin), cors_origin=cors)
            if extension and path == '/bible/bridge/finish':
                return self.send_private(bible_bridge.finish_completion(data, self.headers.get('X-Bible-Bridge-Token', ''), origin), cors_origin=cors)
            if extension and path == '/bible/bridge/sync':
                return self.send_private(bible_bridge.receive(data, self.headers.get('X-Bible-Bridge-Token', ''), origin), cors_origin=cors)
            return self.send_private({'error': 'Unknown endpoint.'}, 404, cors_origin=cors)
        except PermissionError as error:
            return self.send_private({'error': str(error)}, 403, cors_origin=cors)
        except (ValueError, TypeError, AttributeError) as error:
            return self.send_private({'error': str(error)}, 400, cors_origin=cors)

    def send_body(self, body, status=200, content_type="application/json; charset=utf-8"):
        if not isinstance(body, bytes):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if self.path.startswith('/bible/'):
            return self.bible_request('POST', self.path)
        if self.path == '/desktop/update':
            token = self.headers.get('X-Dashboard-Token', '')
            if not calendar_same_origin(self) or not secrets.compare_digest(token, CALENDAR_TOKEN):
                return self.send_private({'error': 'Available only from the local dashboard.'}, 403)
            try:
                length = int(self.headers.get('Content-Length', '0'))
                if not 0 < length <= 256:
                    raise ValueError('Wrong request size.')
                action = json.loads(self.rfile.read(length))['action']
                import desktop_update
                manager = desktop_update.ACTIVE
                if manager is None:
                    raise ValueError('Update is available in desktop EXE.')
                if action == 'check':
                    manager.check()
                elif action == 'install':
                    manager.install()
                else:
                    raise ValueError('Unknown update operation.')
                return self.send_private(manager.snapshot())
            except (ValueError, TypeError, KeyError) as error:
                return self.send_private({'error': str(error)}, 400)
        if self.path == "/calendar/events":
            token = self.headers.get("X-Dashboard-Token", "")
            if not calendar_same_origin(self) or not secrets.compare_digest(token, CALENDAR_TOKEN):
                return self.send_private({"error":"Available only from the local dashboard."},403)
            try:
                length=int(self.headers.get("Content-Length","0"))
                if not 0<length<=12000:raise ValueError("Wrong request size.")
                payload=json.loads(self.rfile.read(length))
                import calendar_write
                return self.send_private(calendar_write.create_event(payload))
            except (ValueError,TypeError) as error:
                return self.send_private({"error":str(error)},400)
            except Exception as error:
                return self.send_private({"error":str(error) if isinstance(error,RuntimeError) else "Could not save the event."},503)
        if self.path == "/calendar/setup":
            token = self.headers.get("X-Dashboard-Token", "")
            if not calendar_same_origin(self) or not secrets.compare_digest(token, CALENDAR_TOKEN):
                return self.send_private({"error": "Available only from the local dashboard."}, 403)
            try:
                length = int(self.headers.get("Content-Length", "0"))
                if not 0 < length <= 4096:
                    raise ValueError("Invalid application size.")
                payload = json.loads(self.rfile.read(length))
                if not isinstance(payload, dict):
                    raise ValueError("Invalid request.")
                import icloud_calendar
                result = icloud_calendar.configure_account(payload.get("username"), payload.get("password"))
                return self.send_private(result)
            except ValueError:
                return self.send_private({"error": "Invalid iCloud setting."}, 400)
            except Exception:
                return self.send_private({"error": "Could not connect. Check Apple account address and application password."}, 503)
        if self.path == "/display/alarms":
            token = self.headers.get("X-Dashboard-Token", "")
            if not calendar_same_origin(self) or not secrets.compare_digest(token, CALENDAR_TOKEN):
                return self.send_private({"error": "Available only from the local dashboard."}, 403)
            try:
                length = int(self.headers.get("Content-Length", "0"))
                if not 0 < length <= 8192:
                    raise ValueError("Invalid body size")
                payload = json.loads(self.rfile.read(length))
                from windows_display import schedule
                schedule.update(payload["alarms"])
                if "fired" in payload:
                    schedule.wake_for_alarm(payload["fired"])
            except (ValueError, KeyError, TypeError):
                return self.send_private({"error": "Invalid alarm setting."}, 400)
            return self.send_private({"ok": True})
        if self.path not in ("/assistant/talk", "/assistant/speak"):
            return self.send_body({"error": "Unknown endpoint"}, 404)
        origin = self.headers.get("Origin")
        host = self.headers.get("Host", "")
        if origin and origin != "http://" + host:
            return self.send_body({"error": "Unauthorized origin."}, 403)
        endpoint = os.environ.get("LOCAL_AI_URL", "").rstrip("/")
        if not endpoint:
            return self.send_body({"error": "Set the LOCAL _ AI _ URL environment variable and restart dashboard server. See assistant / TELEPITES.md."}, 503)
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if not 0 < length <= 3_000_000:
            return self.send_body({"error": "Too big or empty to record."}, 413)
        try:
            request = urllib.request.Request(endpoint + ("/speak" if self.path == "/assistant/speak" else "/talk"), self.rfile.read(length), {"Content-Type": "application/json"})
            with urllib.request.urlopen(request, timeout=700) as response:
                self.send_body(response.read(), content_type="application/json; charset=utf-8")
        except urllib.error.HTTPError as error:
            self.send_body(error.read(), error.code)
        except (OSError, ValueError):
            self.send_body({"error": "The AI server is not available. Check the virtual machine, LOCAL _ AI _ URL and firewall."}, 503)

    def send_private(self, body, status=200, content_type="application/json; charset=utf-8", cors_origin=None):
        if not isinstance(body, bytes):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "frame-ancestors 'self'")
        self.send_header("Content-Length", str(len(body)))
        if cors_origin:
            self.send_header('Access-Control-Allow-Origin', cors_origin)
            self.send_header('Vary', 'Origin')
        self.end_headers()
        self.wfile.write(body)

    def calendar_request(self, url):
        token = self.headers.get("X-Dashboard-Token", "")
        if not calendar_same_origin(self) or not secrets.compare_digest(token, CALENDAR_TOKEN):
            return self.send_private({"error": "Private calendar is only available from the local dashboard."}, 403)
        if os.environ.get('DASHBOARD_CALENDAR_ENABLED') == '0':
            return self.send_private({'configured': False, 'events': [], 'error': 'Calendar is off.'})
        try:
            import icloud_calendar
            params = urllib.parse.parse_qs(url.query)
            result = icloud_calendar.calendar_data(params.get("start", [""])[0], params.get("end", [""])[0],
                                                   params.get("refresh", [""])[0] == "1")
            self.send_private(result)
        except ValueError:
            self.send_private({"error": "Invalid date range. Up to 62 days may be requested."}, 400)
        except Exception:
            self.send_private({"error": "The calendar cannot be loaded. Run the Naptar _ beallitas.Command file and then start Dashboard _ inctas.Command."}, 503)

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        if url.path.startswith('/bible/'):
            return self.bible_request('GET', url.path)
        if url.path == '/desktop/update':
            token = self.headers.get('X-Dashboard-Token', '')
            if not calendar_same_origin(self) or not secrets.compare_digest(token, CALENDAR_TOKEN):
                return self.send_private({'error': 'Only local access allowed.'}, 403)
            import desktop_update
            return self.send_private(desktop_update.ACTIVE.snapshot() if desktop_update.ACTIVE else {'supported': False})
        if url.path == "/display/status":
            if not calendar_same_origin(self):
                return self.send_private({"error": "Local access required."}, 403)
            from windows_display import status
            return self.send_private(status())
        if url.path == "/health":
            return self.send_private({'app': 'private-dashboard-windows-v1', 'desktop_version': os.environ.get('DASHBOARD_DESKTOP_VERSION', ''), 'version': os.environ.get('DASHBOARD_APP_VERSION', ''), 'ready': os.environ.get('DASHBOARD_READY') == '1'})
        if url.path == "/calendar/options":
            token=self.headers.get("X-Dashboard-Token","")
            if not calendar_same_origin(self) or not secrets.compare_digest(token,CALENDAR_TOKEN):
                return self.send_private({"error":"Available only from the local dashboard."},403)
            import icloud_calendar
            config=icloud_calendar.load_config()
            return self.send_private({"configured":bool(config),"calendars":[c["name"] for c in config["calendars"]] if config else []})
        if url.path == "/calendar":
            return self.calendar_request(url)
        if url.path == "/":
            self.send_body(state)
        elif url.path == "/dashboard.html":
            try:
                if not calendar_same_origin(self):
                    return self.send_private({"error": "Only local access allowed."}, 403)
                html = Path(__file__).with_name("dashboard.html").read_bytes()
                self.send_private(html.replace(b"__CALENDAR_SESSION_TOKEN__", CALENDAR_TOKEN.encode()),
                                  content_type="text/html; charset=utf-8")
            except FileNotFoundError:
                self.send_body({"error": "Dashboard.html is missing"}, 404)
        elif url.path == "/assistant/":
            self.send_body(Path(__file__).with_name("assistant").joinpath("client.html").read_bytes(),
                           content_type="text/html; charset=utf-8")
        elif url.path == "/passage":
            try:
                params = urllib.parse.parse_qs(url.query)
                version = params.get("version", ["kjv"])[0]
                if "readings" in params:
                    result = plan_reading_passage(params["readings"][0].split(','), version)
                elif "chapters" in params:
                    result = reading_passage(params["chapters"][0].split(','), version)
                else:
                    result = local_passage(params.get("ref", [""])[0], version)
                self.send_body(result)
            except (ValueError, KeyError, IndexError, TypeError):
                self.send_body({"error": "Invalid verbs or translations."}, 400)
            except (OSError, json.JSONDecodeError):
                self.send_body({"error": "Missing or erroneous local Bible database near the server."}, 503)
        else:
            self.send_body({"error": "Unknown endpoint"}, 404)

    def log_message(self, *args):
        pass


def prevent_idle_sleep():
    if sys.platform == 'darwin':
        try:
            return subprocess.Popen(['/usr/bin/caffeinate', '-i', '-w', str(os.getpid())],
                                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass


def loop():
    prevent_idle_sleep()
    while True:
        poll()
        update_verse()
        show()
        time.sleep(INTERVAL)


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace", line_buffering=True)
    except Exception:
        pass
    if "--bibles" in sys.argv:
        if not YVP_APP_KEY:
            print("Enter YVP_APP_KEY (platform.youversion.com), then run again.")
            return
        j = yvp("/bibles", {"language_ranges[]": ["en"], "fields[]": ["id", "abbreviation", "localized_title"],
                            "page_size": "*"})
        for b in j.get("data", []):
            print(f"{b.get('id'):>6}  {b.get('abbreviation', ''):<8} {b.get('localized_title', '')}")
        print("\nEnter the desired id in YVP _ BILLE _ ID.")
        return
    if "--verse" in sys.argv:
        if not YVP_APP_KEY:
            print("Enter YVP_APP_KEY, then run it again.")
            return
        v = daily_verse("kjv")
        print(f"{v['ref']} ({v['version']})\n{v['text']}\n{v['copyright']}")
        return
    if "--presence" in sys.argv:
        if not PHONE_IPS:
            print("Enter the phone’s IP in PHONE _ IPS (at the beginning of the file), then run it again.")
            return
        print(f"Presence Test ({PHONE_IPS[0]}); the display is not switched on, indicates after 45 seconds of unavailability \"off\". Stop Ctrl + C")
        presence_loop(dry=True)
        return
    if "--debug" in sys.argv:
        raw = fetch()
        print(f"{len(raw)} vonat a feedben.")
        print("Fields:", sorted({k for t in raw for k in t}))
        with_stop = [t for t in raw if "akademiaujtelep" in norm(json.dumps(t, ensure_ascii=False))]
        print(f"Academic New Plant in Feed Data: {len(with_stop)} for train"
              + (" (feed contains stop information)" if with_stop else " (feed does not contain a stop list)"))
        keleti = [t for t in raw if "keleti" in norm(str(get(t, "Relation") or ""))]
        print(f"\nBudapest-Eastern trains: {len(keleti)}. Total data of the first five:")
        for t in keleti[:5]:
            print(json.dumps(t, ensure_ascii=False, indent=1))
        poll()
        show()
        return
    if sys.platform == "win32":
        from windows_display import run as windows_display_loop
        threading.Thread(target=windows_display_loop, args=(display, phone_home if PHONE_IPS else None, CHECK_EVERY, OFF_AFTER), daemon=True).start()
    elif PHONE_IPS:
        threading.Thread(target=presence_loop, daemon=True).start()
    threading.Thread(target=loop, daemon=True).start()
    print(f"Server: http://127.0.0.1:{PORT}  (shutdown: Ctrl + C)")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
