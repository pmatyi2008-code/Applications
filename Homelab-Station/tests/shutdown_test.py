import importlib.util
import pathlib
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('shutdown', pathlib.Path(__file__).resolve().parents[1] / 'electron/shutdown.py')
s = importlib.util.module_from_spec(spec)
spec.loader.exec_module(s)
ORIGINAL = '# Existing jobs\nMAILTO="root"\n5 2 * * * /root/backup.sh\n30 0 * * * /root/scheduled-shutdown.sh\n17 6 * * 1 /root/report.sh\n'
SCHEDULE = {'enabled': True, 'time': '23:15', 'days': [1, 2, 3, 4, 5]}


class ShutdownTests(unittest.TestCase):
    def test_existing_daily_and_disabled_jobs(self):
        _, value, _ = s.parse_cron(ORIGINAL)
        self.assertEqual(value, {'enabled': True, 'time': '00:30', 'days': list(range(7))})
        for prefix in ['#', '# ', '  #  ']:
            self.assertFalse(s.parse_cron(prefix + '30 0 * * * /root/scheduled-shutdown.sh\n')[1]['enabled'])

    def test_preserves_unrelated_jobs_and_inline_comment(self):
        raw = ORIGINAL.replace('/root/scheduled-shutdown.sh\n', '/root/scheduled-shutdown.sh # nightly\n')
        expected = raw.replace('30 0 * * * /root/scheduled-shutdown.sh', '15 23 * * 1,2,3,4,5 /root/scheduled-shutdown.sh')
        self.assertEqual(s.replace_schedule(raw, SCHEDULE), expected)
        disabled = s.replace_schedule(expected, {**SCHEDULE, 'enabled': False})
        self.assertIn('# 15 23 * * 1,2,3,4,5 /root/scheduled-shutdown.sh # nightly', disabled)
        self.assertEqual(s.replace_schedule(disabled, SCHEDULE), expected)

    def test_weekdays_and_sunday_alias(self):
        self.assertEqual(s.parse_days('1-5,7'), [0, 1, 2, 3, 4, 5])
        for value in ['1;id', '5-1', '8', '*/2', '']:
            with self.assertRaises(ValueError): s.parse_days(value)

    def test_rejects_ambiguous_or_custom_existing_entries(self):
        for raw in [ORIGINAL + '0 1 * * * /root/scheduled-shutdown.sh\n', '# explanation\n',
                    ORIGINAL.replace('* * * /root', '1 * * /root'),
                    ORIGINAL.replace('/root/scheduled-shutdown.sh', '/root/scheduled-shutdown.sh && echo done'),
                    'CRON_TZ=UTC\n' + ORIGINAL, ORIGINAL.replace('30 0', '*/5 0')]:
            with self.assertRaises(ValueError): s.parse_cron(raw)

    def test_validates_all_untrusted_fields(self):
        for change in [{'time': '24:00'}, {'time': '12:01\n* * * * * poweroff'}, {'enabled': 'true'},
                       {'days': []}, {'days': [True]}, {'days': [0, 0]}, {'days': [7]}, {'days': '1'}]:
            with self.assertRaises(ValueError): s.validate_schedule({**SCHEDULE, **change})

    def fake_inspect(self):
        return ({'revision': s.revision(self.raw, b'original script'), 'canEdit': True, 'reason': '',
                 'cronActive': True, 'schedule': s.parse_cron(self.raw)[1]}, self.raw, b'original script')

    def fake_run(self, args, **kwargs):
        self.commands.append(args)
        if args == ['crontab', '-']: self.raw = kwargs['input']
        else: self.fail('Unexpected server command: ' + str(args))

    def test_save_backup_and_readback_without_running_shutdown(self):
        self.raw, self.commands = ORIGINAL, []
        with tempfile.TemporaryDirectory() as tmp:
            script = pathlib.Path(tmp) / 'script'
            script.write_bytes(b'original script')
            # Keep SCRIPT constant during rendering; mock the filesystem read only.
            with patch.object(s.os, 'geteuid', return_value=0), patch.object(s, 'LOCK', tmp + '/lock'), \
                 patch.object(s, 'BACKUPS', pathlib.Path(tmp) / 'backups'), patch.object(s, 'inspect', self.fake_inspect), \
                 patch.object(s, 'read_cron', lambda: self.raw), patch.object(pathlib.Path, 'read_bytes', return_value=b'original script'), \
                 patch.object(s, 'run', self.fake_run):
                result = s.save({'schedule': SCHEDULE, 'revision': s.revision(ORIGINAL, b'original script')})
                self.assertEqual(pathlib.Path(result['backupPath']).read_text(), ORIGINAL)
                self.assertEqual(pathlib.Path(result['backupPath']).stat().st_mode & 0o777, 0o600)
                self.assertEqual(result['schedule'], SCHEDULE)
                self.assertEqual(self.commands, [['crontab', '-']])
                with self.assertRaisesRegex(ValueError, 'in the meantime'):
                    s.save({'schedule': SCHEDULE, 'revision': s.revision(ORIGINAL, b'original script')})
                self.assertEqual(len(self.commands), 1)

    def test_concurrent_edit_prevents_install(self):
        self.raw, self.commands = ORIGINAL, []
        with tempfile.TemporaryDirectory() as tmp, patch.object(s.os, 'geteuid', return_value=0), \
             patch.object(s, 'LOCK', tmp + '/lock'), patch.object(s, 'BACKUPS', pathlib.Path(tmp) / 'backups'), \
             patch.object(s, 'inspect', self.fake_inspect), patch.object(s, 'read_cron', return_value=ORIGINAL + '# concurrent edit\n'), \
             patch.object(pathlib.Path, 'read_bytes', return_value=b'original script'), patch.object(s, 'run', self.fake_run):
            with self.assertRaisesRegex(ValueError, 'changed while saving'):
                s.save({'schedule': SCHEDULE, 'revision': s.revision(ORIGINAL, b'original script')})
            self.assertEqual(self.commands, [])


if __name__ == '__main__': unittest.main()
