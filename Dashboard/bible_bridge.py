"""Local-only, explicitly paired bridge for the user's rendered YouVersion plan list."""
from datetime import datetime, timezone
import io
import json
import os
from pathlib import Path
import re
import secrets
import threading
import time
from urllib.parse import urlsplit
import zipfile
from app_config import data_home

LOCK = threading.RLock()
PAIR = None
RESOURCES = Path(__file__).resolve().parent
FILES = ('manifest.json', 'background.js', 'content.js', 'extract.js', 'options.html', 'options.js', 'README.md', 'completion.js', 'dashboard.js')


def state_file():
    return data_home() / 'bible-plans.json'


def load():
    try:
        value = json.loads(state_file().read_text(encoding='utf-8'))
        return value if isinstance(value, dict) else {}
    except (OSError, ValueError):
        return {}


def save(value):
    path = state_file()
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix('.tmp')
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, 'w', encoding='utf-8') as stream:
        json.dump(value, stream, ensure_ascii=False)
    os.replace(temporary, path)


def validate(payload):
    if not isinstance(payload, dict) or not isinstance(payload.get('plans'), list) or len(payload['plans']) > 30:
        raise ValueError('Wrong plan list.')
    profile = urlsplit(str(payload.get('profile_url', '')))
    match = re.fullmatch(r'/users/([A-Za-z0-9_.-]{1,80})/reading-plans/?', profile.path)
    if profile.scheme != 'https' or profile.netloc != 'www.bible.com' or not match or profile.query or profile.fragment:
        raise ValueError('Invalid Bible.com Plan List.')
    profile_url = 'https://www.bible.com/users/' + match[1] + '/reading-plans'
    output, ids = [], set()
    for plan in payload['plans']:
        if not isinstance(plan, dict):
            raise ValueError('Wrong plan.')
        name, day, total = plan.get('name'), plan.get('day'), plan.get('total')
        if not isinstance(name, str) or not 1 <= len(name.strip()) <= 200 or type(day) is not int or type(total) is not int or not 1 <= day <= total <= 2000:
            raise ValueError('Wrong design name or number of day.')
        url = urlsplit(str(plan.get('url', '')))
        detail = re.fullmatch(re.escape(profile.path.rstrip('/')) + r'/([0-9]+-[a-z0-9-]+)/subscription/([0-9]{1,20})/day/([0-9]{1,4})/?', url.path)
        if url.scheme != 'https' or url.netloc != 'www.bible.com' or not detail or url.query or url.fragment or int(detail[3]) != day or detail[2] in ids:
            raise ValueError('Invalid design reference.')
        ids.add(detail[2])
        output.append(dict(id=detail[2], name=name.strip(), day=day, total=total, url='https://www.bible.com' + url.path.rstrip('/')))
    return {'profile_url': profile_url, 'plans': output}


def import_snapshot(payload):
    with LOCK:
        value = load()
        value.update(validate(payload), received_at=datetime.now(timezone.utc).isoformat(), source='import')
        save(value)


def snapshot():
    with LOCK:
        value = load()
        expire_job(value)
        return {key: value.get(key) for key in ('profile_url', 'plans', 'received_at', 'source', 'day_states', 'completion_supported')} | {'paired': bool(value.get('token')), 'completion': public_job(value.get('completion'))}


def make_pairing():
    global PAIR
    with LOCK:
        PAIR = {'code': secrets.token_urlsafe(24), 'expires': time.monotonic() + 600, 'tries': 0}
        return {'code': PAIR['code'], 'expires_in': 600}


def extension_origin(origin):
    return bool(isinstance(origin, str) and re.fullmatch(r'chrome-extension://[a-p]{32}', origin))


def pair(code, origin):
    global PAIR
    with LOCK:
        if not extension_origin(origin) or not PAIR or PAIR['expires'] < time.monotonic() or PAIR['tries'] >= 10:
            raise PermissionError('The interface code is expired or invalid.')
        PAIR['tries'] += 1
        if not isinstance(code, str) or not secrets.compare_digest(code, PAIR['code']):
            raise PermissionError('Malfunction interface code.')
        value = load()
        value.update(token=secrets.token_urlsafe(32), origin=origin, bound_profile=None, completion_supported=False)
        value.pop('completion', None)
        save(value)
        PAIR = None
        return {'token': value['token'], 'profile_url': value.get('profile_url')}


def receive(payload, token, origin):
    with LOCK:
        value = load()
        if not extension_origin(origin) or origin != value.get('origin') or not token or not secrets.compare_digest(token, value.get('token', '')):
            raise PermissionError('Plugin not connected.')
        parsed = validate(payload)
        # A change of YouVersion account needs a new, explicit pairing.
        if value.get('bound_profile') and value.get('bound_profile') != parsed['profile_url']:
            raise PermissionError('Another YouVersion account requires a new connection.')
        value.update(completion_supported=payload.get('completion_version') == 1)
        value.update(parsed, received_at=datetime.now(timezone.utc).isoformat(), source='bridge', bound_profile=parsed['profile_url'])
        save(value)
        return {'ok': True, 'count': len(parsed['plans'])}


def disconnect():
    with LOCK:
        value = load()
        value.pop('completion', None)
        value['completion_supported'] = False
        value.pop('token', None)
        value.pop('origin', None)
        save(value)


def extension_zip():
    target = io.BytesIO()
    with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED) as archive:
        for name in FILES:
            archive.write(RESOURCES / 'bible_extension' / name, 'Dashboard-Bible-Bridge/' + name)
    return target.getvalue()


# User intents are deliberately distinct from observations of the Bible website.
def public_job(job):
    if not isinstance(job, dict):
        return None
    return {key: job.get(key) for key in ('id', 'plan_id', 'day', 'status', 'message', 'created_at')}


def authorize_extension(value, token, origin):
    if not extension_origin(origin) or origin != value.get('origin') or not token or not secrets.compare_digest(token, value.get('token', '')):
        raise PermissionError('Plugin not connected.')


def expire_job(value):
    job = value.get('completion')
    if job and job['status'] in ('queued', 'running') and job['expires'] < time.time():
        job.update(status='error', message='The time of the nomination is over. Check the Bible app before retry.')


def request_completion(plan_id, day):
    with LOCK:
        value = load()
        if not value.get('token') or not value.get('completion_supported') or value.get('source') != 'bridge':
            raise PermissionError('The updated Bible connection and check-in are required for smoking.')
        plan = next((p for p in value.get('plans', []) if p['id'] == plan_id), None)
        if not plan or type(day) is not int or not 1 <= day <= plan['total']:
            raise ValueError('Invalid plan or day.')
        expire_job(value)
        previous = value.get('completion')
        if previous and previous['status'] in ('queued', 'running'):
            if previous['plan_id'] == plan_id and previous['day'] == day:
                return public_job(previous)
            raise ValueError('Another day’s nomination is still ongoing.')
        job = dict(id=secrets.token_urlsafe(18), plan_id=plan_id, day=day,
                   url=re.sub(r'/day/\d+$', '/day/' + str(day), plan['url']),
                   profile_url=value['profile_url'], status='queued', message='Waiting for the Bible appra…',
                   created_at=datetime.now(timezone.utc).isoformat(), expires=time.time() + 300)
        value['completion'] = job
        save(value)
        return public_job(job)


def claim_completion(token, origin):
    with LOCK:
        value = load()
        authorize_extension(value, token, origin)
        expire_job(value)
        job = value.get('completion')
        if not job or job['status'] != 'queued':
            save(value)
            return {'job': None}
        job.update(status='running', message='Mark in the Bible app…', receipt=secrets.token_urlsafe(24))
        save(value)
        return {'job': {key: job[key] for key in ('id', 'plan_id', 'day', 'url', 'profile_url', 'receipt', 'expires')}}


def finish_completion(payload, token, origin):
    with LOCK:
        value = load()
        authorize_extension(value, token, origin)
        expire_job(value)
        job = value.get('completion')
        if not job or job['status'] != 'running' or payload.get('id') != job['id'] or not isinstance(payload.get('receipt'), str) or not secrets.compare_digest(payload['receipt'], job.get('receipt', '')):
            raise PermissionError('Unknown or expired marking operation.')
        if payload.get('url') != job['url']:
            raise ValueError('You may not confirm the marking on another day.')
        if payload.get('verified') is True and payload.get('done') is True:
            stamp = datetime.now(timezone.utc).isoformat()
            value.setdefault('day_states', {}).setdefault(job['plan_id'], {})[str(job['day'])] = {'done': True, 'received_at': stamp}
            job.update(status='done', message='Read ✓ · Check in Bible app')
        else:
            job.update(status='error', message='The Bible app has not confirmed the full day. Check the entry and daily reading.')
        job.pop('receipt', None)
        save(value)
        return {'ok': True, 'completion': public_job(job)}


def completion_active(payload, token, origin):
    with LOCK:
        value = load()
        authorize_extension(value, token, origin)
        expire_job(value)
        job = value.get('completion')
        active = bool(job and job['status'] == 'running' and job['id'] == payload.get('id')
                      and isinstance(payload.get('receipt'), str)
                      and secrets.compare_digest(job.get('receipt', ''), payload['receipt']))
        return {'active': active}
