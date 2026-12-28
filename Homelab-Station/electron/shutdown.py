"""Manage the existing Proxmox shutdown cron entry without executing its script."""
import datetime as dt
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

SCRIPT = Path('/root/scheduled-shutdown.sh')
BACKUPS = Path('/root/.homelab-backups')
LOCK = '/run/lock/homelab-shutdown.lock'


def run(args, check=True, input=None):
    result = subprocess.run(args, input=input, text=True, capture_output=True, timeout=15,
                            env={**os.environ, 'LC_ALL': 'C'})
    if check and result.returncode:
        raise ValueError(result.stderr.strip() or result.stdout.strip() or 'Server command failed.')
    return result


def read_cron():
    result = run(['crontab', '-l'], check=False)
    if result.returncode and 'no crontab for' not in result.stderr:
        raise ValueError(result.stderr.strip() or 'Root crontab not read.')
    return result.stdout


def parse_days(value):
    if value == '*':
        return list(range(7))
    days = set()
    for part in value.split(','):
        if not re.fullmatch(r'[0-7](?:-[0-7])?', part):
            raise ValueError('This existing weekly cronorder cannot be edited in the application.')
        bounds = [int(n) for n in part.split('-')]
        if bounds[0] > bounds[-1]:
            raise ValueError('Invalid solar interval.')
        days.update(n % 7 for n in range(bounds[0], bounds[-1] + 1))
    return sorted(days)


def parse_cron(raw):
    matches = []
    for index, line in enumerate(raw.splitlines(keepends=True)):
        # Ignore explanatory comments; only exact job-shaped entries may be edited.
        job = re.fullmatch(r'\s*(#\s*)?(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(/root/scheduled-shutdown\.sh)(\s*(?:#.*)?)\s*', line)
        if job:
            matches.append((index, job))
        elif re.search(r'(?:^|\s)/root/scheduled-shutdown\.sh(?:\s|$)', line) and not line.lstrip().startswith('#'):
            raise ValueError('The command of the shutdown contains individual arguments or shell operations; manual check required.')
    if len(matches) != 1:
        raise ValueError('Exactly one / root / scheduled-shutdown.sh cron entry required; now% s found.' % len(matches))
    index, job = matches[0]
    disabled, minute, hour, dom, month, dow, _, suffix = job.groups()
    if not minute.isdigit() or not hour.isdigit() or not 0 <= int(minute) <= 59 or not 0 <= int(hour) <= 23 or dom != '*' or month != '*':
        raise ValueError('Only daily or weekly stop can be edited; the existing specific title remains.')
    # CRON_TZ / TZ would make the time shown by the app ambiguous.
    if re.search(r'^\s*(?:CRON_TZ|TZ)\s*=', raw, re.M):
        raise ValueError('Root cron uses a separate time zone; manual check required.')
    return index, {'enabled': not bool(disabled), 'time': '%02d:%02d' % (int(hour), int(minute)), 'days': parse_days(dow)}, suffix.strip()


def validate_schedule(value):
    if not isinstance(value, dict) or type(value.get('enabled')) is not bool:
        raise ValueError('Invalid status of authorisation.')
    if not isinstance(value.get('time'), str) or not re.fullmatch(r'(?:[01][0-9]|2[0-3]):[0-5][0-9]', value['time']):
        raise ValueError('Hour: min format time required.')
    days = value.get('days')
    if not isinstance(days, list) or not days or len(days) > 7 or any(type(d) is not int or not 0 <= d <= 6 for d in days) or len(set(days)) != len(days):
        raise ValueError('Pick at least one day.')
    return {'enabled': value['enabled'], 'time': value['time'], 'days': sorted(days)}


def replace_schedule(raw, value):
    index, _, suffix = parse_cron(raw)
    value = validate_schedule(value)
    hour, minute = map(int, value['time'].split(':'))
    days = '*' if len(value['days']) == 7 else ','.join(map(str, value['days']))
    lines = raw.splitlines(keepends=True)
    lines[index] = '%s%d %d * * %s %s%s\n' % ('' if value['enabled'] else '# ', minute, hour, days, SCRIPT, ' ' + suffix if suffix else '')
    return ''.join(lines)


def revision(raw, script):
    return hashlib.sha256(raw.encode() + b'\0' + script).hexdigest()


def inspect():
    if os.geteuid() != 0:
        raise ValueError('The Proxmox root SSH connection is required or allowed to do sudo without password. With Debian VM connection, the rich machine cannot be treated.')
    if not Path('/etc/pve').is_dir():
        raise ValueError('This is not Proxmox rich. Join the Proxmox server directly.')
    version = run(['pveversion']).stdout.strip()
    raw = read_cron()
    script = SCRIPT.read_bytes() if SCRIPT.is_file() else b''
    result = {'hostname': run(['hostname']).stdout.strip(), 'pveVersion': version,
              'timezone': run(['timedatectl', 'show', '-p', 'Timezone', '--value']).stdout.strip(),
              'serverTime': dt.datetime.now().astimezone().isoformat(),
              'cronActive': run(['systemctl', 'is-active', 'cron'], check=False).stdout.strip() == 'active',
              'scriptPath': str(SCRIPT), 'revision': revision(raw, script), 'schedule': None,
              'canEdit': False, 'reason': '', 'warnings': []}
    try:
        _, schedule, _ = parse_cron(raw)
        result['schedule'] = schedule
        if not script or not os.access(SCRIPT, os.X_OK):
            raise ValueError('The existing shutdown script is missing, empty or not running.')
        result['canEdit'] = True
    except ValueError as error:
        result['reason'] = str(error)
    if not result['cronActive']:
        result['warnings'].append('Cron service is not running, so the timing is not being implemented at this time.')
    # Only report relevant additional jobs; never return the full private crontab.
    other_jobs = [line for line in raw.splitlines() if line.strip() and not line.lstrip().startswith('#') and str(SCRIPT) not in line and re.search(r'\b(shutdown|poweroff|halt)\b', line)]
    if other_jobs:
        result['warnings'].append('There are other shutdown tasks in the root cron; does not change this setting.')
    return result, raw, script


def save(request):
    value = validate_schedule(request.get('schedule'))
    if not re.fullmatch(r'[a-f0-9]{64}', str(request.get('revision', ''))):
        raise ValueError('Missing status identifier. Update the data.')
    if os.geteuid() != 0:
        raise ValueError('Root entitlement required.')
    with open(LOCK, 'a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        state, raw, script = inspect()
        if state['revision'] != request['revision']:
            raise ValueError('Server settings have changed in the meantime. Update data and then check again.')
        if not state['canEdit']:
            raise ValueError(state['reason'])
        if value['enabled'] and not state['cronActive']:
            raise ValueError('Cron service is not running. First check the server; the app does not start other cron tasks.')
        updated = replace_schedule(raw, value)
        if updated == raw:
            return state
        BACKUPS.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd, backup = tempfile.mkstemp(prefix='root-crontab-' + dt.datetime.now().strftime('%Y%m%d-%H%M%S-'), suffix='.bak', dir=BACKUPS)
        with os.fdopen(fd, 'w') as handle:
            handle.write(raw)
        if revision(read_cron(), SCRIPT.read_bytes()) != state['revision']:
            raise ValueError('The cron schedule or script changed while saving. Refresh and retry.')
        run(['crontab', '-'], input=updated)
        after, actual, _ = inspect()
        if actual != updated:
            raise ValueError('The cron check indicated a discrepancy. Update the data; Save original cron: ' + backup)
        after['backupPath'] = backup
        return after


def main():
    request = json.loads(sys.argv[1])
    action = request.get('action')
    if action == 'status':
        result = inspect()[0]
    elif action == 'save':
        result = save(request)
    else:
        raise ValueError('Unknown shutdown operation.')
    print(json.dumps(result, ensure_ascii=False))


if __name__ == '__main__':
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
