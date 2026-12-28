"""Private iCloud calendar reader. Passwords stay in the OS credential store."""
from datetime import date, datetime, time as dt_time, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo
import getpass
import hashlib
import json
import os
import re
import sys
import subprocess
import threading
import time

BASE = Path(__file__).resolve().parent
INSTANCE = (('macos-app' if sys.platform == 'darwin' else 'windows-app') if getattr(sys, 'frozen', False)
            else hashlib.sha256(str(BASE).encode()).hexdigest()[:12])
SERVICE = 'PrivateDashboard.iCloud.' + INSTANCE
CONFIG_HOME = (Path.home() / 'Library/Application Support/PrivateDashboard' if sys.platform == 'darwin'
               else Path(os.environ.get('LOCALAPPDATA', Path.home() / '.config')) / 'PrivateDashboard')
CONFIG_FILE = Path(os.environ.get('DASHBOARD_CALENDAR_CONFIG', CONFIG_HOME / INSTANCE / 'icloud.json'))
CACHE = {}
CACHE_LOCK = threading.Lock()


def dependencies():
    try:
        import caldav
        import keyring
        import recurring_ical_events
        from icalendar import Calendar
        return caldav, keyring, recurring_ical_events, Calendar
    except ImportError:
        raise RuntimeError('Run SetupCalendar.command once, then launch StartDashboard.command.') from None


def native_keyring(keyring):
    backend = keyring.get_keyring()
    allowed = ('keyring.backends.macOS', 'keyring.backends.Windows', 'keyring.backends.SecretService')
    if not type(backend).__module__.startswith(allowed):
        raise RuntimeError('Unable to access secure system password storage. The password is not saved in a file.')
    return backend


def load_config():
    try:
        config = json.loads(CONFIG_FILE.read_text(encoding='utf-8'))
        if not isinstance(config.get('username'), str) or not config.get('calendars'):
            return None
        return config
    except (OSError, ValueError, TypeError):
        return None


def save_config(config):
    CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    temporary = CONFIG_FILE.with_suffix('.tmp')
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, 'w', encoding='utf-8') as file:
        json.dump(config, file, ensure_ascii=False)
    os.replace(temporary, CONFIG_FILE)
    try:
        CONFIG_FILE.chmod(0o600)
    except OSError:
        pass


def migrate_legacy():
    """Copy the existing source install's account within the same OS user vault."""
    if sys.platform != 'win32' or not getattr(sys, 'frozen', False) or CONFIG_FILE.exists():
        return False
    legacy = Path.home() / 'Dashboard'
    identity = hashlib.sha256(str(legacy.resolve()).encode()).hexdigest()[:12]
    old_file = CONFIG_HOME / identity / 'icloud.json'
    if not old_file.is_file():
        return False
    config = json.loads(old_file.read_text(encoding='utf-8'))
    import keyring
    backend = native_keyring(keyring)
    password = backend.get_password('PrivateDashboard.iCloud.' + identity, config['username'])
    if not password:
        raise RuntimeError('The password of the previous calendar cannot be accessed in the system’s password.')
    backend.set_password(SERVICE, config['username'], password)
    password = None
    save_config(config)
    journal = old_file.with_name('created-events.json')
    if journal.exists():
        import shutil
        shutil.copy2(journal, CONFIG_FILE.with_name(journal.name))
    return True


def validate_calendar_url(url):
    from urllib.parse import urlsplit
    parsed = urlsplit(str(url))
    if parsed.scheme != 'https' or not re.fullmatch(r'(?:p\d+-)?caldav\.icloud\.com', parsed.hostname or '') or parsed.username or parsed.password:
        raise ValueError('Invalid iCloud calendar address.')
    return str(url)


def configure_account(username, password):
    """Connect from the local dashboard; keep the credential in the OS vault."""
    if not isinstance(username, str) or not isinstance(password, str):
        raise ValueError('Enter Apple account address and application password.')
    username, password = username.strip(), password.strip()
    if not username or len(username) > 254 or not password or len(password) > 256:
        raise ValueError('Enter Apple account address and application password.')
    caldav, keyring, _, _ = dependencies()
    backend = native_keyring(keyring)
    try:
        with caldav.DAVClient(url='https://caldav.icloud.com/', username=username, password=password, timeout=20) as client:
            choices = [{'url': validate_calendar_url(c.url), 'name': str(c.name or 'Calendar')}
                       for c in client.principal().calendars()]
        if not choices:
            raise ValueError('No iCloud calendar found in this account.')
        backend.set_password(SERVICE, username, password)
        save_config({'username': username, 'timezone': 'Europe/Budapest', 'calendars': choices})
        with CACHE_LOCK:
            CACHE.clear()
        return {'configured': True, 'calendars': [c['name'] for c in choices]}
    except ValueError:
        raise
    except Exception:
        raise RuntimeError('Could not connect the iCloud calendar. Check access and system password.') from None
    finally:
        password = None


def setup():
    print('\nSet Private Apple iCloud Calendar\nThe password will be placed in the Key Circle of the system. It will not be entered into HTML file.\n')
    caldav, keyring, _, _ = dependencies()
    backend = native_keyring(keyring)
    username = input('Apple Account email address: ').strip()
    if not username:
        raise ValueError('The Apple account address is missing.')
    password = getpass.getpass('App-specific password (not visible while typing): ').strip()
    if not password:
        raise ValueError('Application password missing.')
    print('Connection to iCloud…')
    try:
        with caldav.DAVClient(url='https://caldav.icloud.com/', username=username, password=password, timeout=20) as client:
            calendars = client.principal().calendars()
            choices = []
            for calendar in calendars:
                choices.append({'url': validate_calendar_url(calendar.url), 'name': str(calendar.name or 'Calendar')})
        if not choices:
            raise ValueError('No iCloud calendar found in this account.')
        for i, calendar in enumerate(choices, 1):
            print(f"  {i}. {calendar['name']}")
        selected = input('Which should appear? Serial numbers with comma or Enter = mind: ').strip()
        indices = list(range(len(choices))) if not selected else list(dict.fromkeys(int(v.strip()) - 1 for v in selected.split(',')))
        if not indices or any(i < 0 or i >= len(choices) for i in indices):
            raise ValueError('Invalid number of days.')
        backend.set_password(SERVICE, username, password)
        save_config({'username': username, 'timezone': 'Europe/Budapest', 'calendars': [choices[i] for i in indices]})
        print('\nSet. The calendar remains private. Start Dashboard _ inctas.Command file.\n')
    except ValueError:
        raise
    except Exception:
        raise RuntimeError('Could not connect or save. Check the email address, application password, Internet and Key Circle permission.') from None
    finally:
        password = None


def normalized_events(data, calendar, start, end, tz):
    _, _, recurring, Calendar = dependencies()
    parsed = Calendar.from_ical(data)
    events = []
    for item in recurring.of(parsed).between(start, end):
        if str(item.get('STATUS', '')).upper() == 'CANCELLED' or not item.get('DTSTART'):
            continue
        first = item.decoded('DTSTART')
        last = item.decoded('DTEND') if item.get('DTEND') else None
        all_day = isinstance(first, date) and not isinstance(first, datetime)
        if all_day:
            last = last or first + timedelta(days=1)
            begin_dt = datetime.combine(first, dt_time.min, tzinfo=tz)
            end_dt = datetime.combine(last, dt_time.min, tzinfo=tz)
            first_text, last_text = first.isoformat(), last.isoformat()
        else:
            first = first.replace(tzinfo=tz) if first.tzinfo is None else first
            last = last or first + (item.decoded('DURATION') if item.get('DURATION') else timedelta())
            last = last.replace(tzinfo=tz) if last.tzinfo is None else last
            begin_dt, end_dt = first, last
            first_text, last_text = first.astimezone(tz).isoformat(), last.astimezone(tz).isoformat()
        if begin_dt >= end or (end_dt <= start and begin_dt != end_dt) or end_dt < start:
            continue
        uid = str(item.get('UID', ''))
        events.append({'id': hashlib.sha256((calendar['url'] + uid + first_text).encode()).hexdigest()[:24],
                       'title': str(item.get('SUMMARY', 'Anonymous event'))[:300],
                       'start': first_text, 'end': last_text, 'all_day': all_day,
                       'location': str(item.get('LOCATION', ''))[:500],
                       'description': str(item.get('DESCRIPTION', ''))[:4000],
                       'calendar': calendar['name'][:120]})
    return events


def fetch_events(config, start, end):
    try:
        caldav, keyring, _, _ = dependencies()
    except RuntimeError:
        # The old launch mode can also use the calendar’s own environment.
        environment = BASE / '.calendar-venv'
        python = environment / ('Scripts/python.exe' if sys.platform == 'win32' else 'bin/python')
        if not python.is_file() or Path(sys.prefix) == environment:
            raise
        try:
            result = subprocess.run([str(python), str(Path(__file__).resolve()), '--read-events',
                                     start.date().isoformat(), end.date().isoformat()],
                                    capture_output=True, text=True, timeout=120, check=False)
            data = json.loads(result.stdout)
            if result.returncode == 0 and isinstance(data, list):
                return data
            raise RuntimeError(data.get('error', 'Could not start a private calendar.'))
        except (OSError, ValueError, subprocess.TimeoutExpired):
            raise RuntimeError('The calendar’s own environment cannot be started. Run the Naptar _ beallitas.Command file.') from None
    backend = native_keyring(keyring)
    password = backend.get_password(SERVICE, config['username'])
    if not password:
        raise RuntimeError('There is no application password in the Keycircle. Run Naptar _ beallitas.Command file again.')
    tz = ZoneInfo(config.get('timezone', 'Europe/Budapest'))
    events = []
    try:
        for choice in config['calendars']:
            # iCloud places individual calendars on pNN-caldav.icloud.com.
            # The client’s basic address should therefore be the same address as the calendar.
            calendar_url = validate_calendar_url(choice['url'])
            with caldav.DAVClient(url=calendar_url, username=config['username'], password=password, timeout=15) as client:
                calendar = client.calendar(url=calendar_url)
                for result in calendar.search(start=start, end=end, event=True, expand=True):
                    events.extend(normalized_events(result.data, choice, start, end, tz))
    except RuntimeError:
        raise
    except Exception:
        raise RuntimeError('The iCloud calendar is not available. Check the connection and application password; If necessary, rerun the setting.') from None
    finally:
        password = None
    unique = {event['id']: event for event in events}
    return sorted(unique.values(), key=lambda e: (e['start'][:10], not e['all_day'], e['start'], e['title']))


def calendar_data(start_text, end_text, force=False):
    config = load_config()
    if not config:
        return {'configured': False, 'events': [], 'timezone': 'Europe/Budapest',
                'message': 'The private calendar is not yet connected. Run the Naptar _ beallitas.Command file.'}
    tz = ZoneInfo(config.get('timezone', 'Europe/Budapest'))
    start = datetime.combine(date.fromisoformat(start_text), dt_time.min, tzinfo=tz)
    end = datetime.combine(date.fromisoformat(end_text), dt_time.min, tzinfo=tz)
    if not 0 < (end.date() - start.date()).days <= 62:
        raise ValueError('1 - 62 days may be requested.')
    key = (start_text, end_text)
    with CACHE_LOCK:
        previous = CACHE.get(key)
        if previous and not force and time.time() - previous['cached_at'] < 300:
            return previous['body']
        try:
            events = fetch_events(config, start, end)
            body = {'configured': True, 'timezone': str(tz), 'events': events[:500],
                    'updated': datetime.now(timezone.utc).isoformat(), 'stale': False,
                    'truncated': len(events) > 500, 'calendars': [c['name'] for c in config['calendars']]}
            CACHE[key] = {'cached_at': time.time(), 'body': body}
            while len(CACHE) > 8:
                del CACHE[next(iter(CACHE))]
            return body
        except RuntimeError as error:
            if previous:
                return {**previous['body'], 'stale': True, 'error': str(error)}
            return {'configured': True, 'events': [], 'timezone': str(tz), 'error': str(error)}


if __name__ == '__main__':
    if len(sys.argv) == 4 and sys.argv[1] == '--read-events':
        try:
            config = load_config()
            if not config:
                raise RuntimeError('Private calendar not set yet.')
            tz = ZoneInfo(config.get('timezone', 'Europe/Budapest'))
            start = datetime.combine(date.fromisoformat(sys.argv[2]), dt_time.min, tzinfo=tz)
            end = datetime.combine(date.fromisoformat(sys.argv[3]), dt_time.min, tzinfo=tz)
            if not 0 < (end.date() - start.date()).days <= 62:
                raise ValueError('Invalid period.')
            print(json.dumps(fetch_events(config, start, end), ensure_ascii=False))
        except Exception:
            print(json.dumps({'error': 'Could not get an iCloud calendar. Check the Internet connection and access to Key Circle.'}))
            sys.exit(1)
        sys.exit(0)
    try:
        setup()
    except (RuntimeError, ValueError) as error:
        print('\nError:', error)
        sys.exit(1)
    except (KeyboardInterrupt, EOFError):
        print('\nConfiguration terminated.')
        sys.exit(1)
