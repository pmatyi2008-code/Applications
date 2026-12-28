"""Windows display schedule: 23:00 off; first alarm or 08:00 on.

The controller runs in the interactive desktop session, never the SSH session.
"""
from datetime import datetime, timedelta
import math
import threading
import time


class DisplaySchedule:
    def __init__(self):
        self.lock = threading.Lock()
        self.alarms = []
        self.awake_night = None
        self.phone_wake_until = 0.0

    def update(self, values):
        if not isinstance(values, list) or len(values) > 30:
            raise ValueError('Invalid alarm schedule')
        if any(isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(v) or v < 0 for v in values):
            raise ValueError('Invalid alarm timestamp')
        with self.lock:
            self.alarms = [v / 1000 for v in values]

    def should_show(self, now=None):
        now = now or datetime.now()
        if 8 <= now.hour < 23:
            return True
        start = now.replace(hour=23, minute=0, second=0, microsecond=0)
        if now.hour < 8:
            start -= timedelta(days=1)
        key = start.date()
        with self.lock:
            if any(start.timestamp() <= alarm <= now.timestamp() for alarm in self.alarms):
                self.awake_night = key
            return self.awake_night == key

    def wake_for_alarm(self, timestamp):
        # Preserve a just-fired alarm even if the browser has already advanced
        # a recurring alarm to tomorrow before the controller's next tick.
        now = datetime.now()
        start = now.replace(hour=23, minute=0, second=0, microsecond=0)
        if now.hour < 8:
            start -= timedelta(days=1)
        if not isinstance(timestamp, bool) and isinstance(timestamp, (int, float)) and math.isfinite(timestamp):
            if now.timestamp() - 300 <= timestamp / 1000 <= now.timestamp() + 5:
                with self.lock:
                    self.phone_wake_until = now.timestamp() + 300
            if start.timestamp() <= timestamp / 1000 <= now.timestamp() + 5 and (now.hour >= 23 or now.hour < 8):
                with self.lock:
                    self.awake_night = start.date()

    def recent_alarm(self, now=None):
        now = now or datetime.now()
        stamp = now.timestamp()
        with self.lock:
            return stamp < self.phone_wake_until or any(stamp - 300 <= alarm <= stamp for alarm in self.alarms)


class PhonePresence:
    def __init__(self, off_after=300, now=None):
        self.lock = threading.Lock()
        self.off_after = off_after
        self.last_seen = time.monotonic() if now is None else now
        self.detected = None
        self.last_check = None

    def observe(self, detected, now=None):
        stamp = time.monotonic() if now is None else now
        with self.lock:
            self.detected = bool(detected)
            self.last_check = stamp
            if detected:
                self.last_seen = stamp

    def snapshot(self, now=None):
        stamp = time.monotonic() if now is None else now
        with self.lock:
            missing = max(0, stamp - self.last_seen)
            return {'phone_detected': self.detected, 'seconds_since_seen': round(missing, 1),
                    'seconds_until_off': max(0, round(self.off_after - missing, 1)),
                    'presence_allows_screen': missing < self.off_after}


def requested_display(controller, presence=None, now=None, stamp=None):
    now = now or datetime.now()
    scheduled = controller.should_show(now)
    alarm = controller.recent_alarm(now) or (scheduled and not 8 <= now.hour < 23)
    return scheduled and (presence is None or presence.snapshot(stamp)['presence_allows_screen'] or alarm)


_status_lock = threading.Lock()
_status = {'running': False}


def status():
    with _status_lock:
        return dict(_status)


schedule = DisplaySchedule()


def run(display, presence=None, check_every=15, off_after=300):
    import ctypes
    kernel = ctypes.windll.kernel32
    kernel.SetThreadExecutionState.argtypes = [ctypes.c_uint]
    kernel.SetThreadExecutionState.restype = ctypes.c_uint
    tracker = PhonePresence(off_after) if presence is not None else None
    if tracker is not None:
        def watch():
            previous_detected = None
            while True:
                try:
                    detected = bool(presence())
                except Exception as error:
                    print('Phone probe failed:', type(error).__name__, flush=True)
                    detected = False
                tracker.observe(detected)
                if detected != previous_detected:
                    print('Phone reachable:' if detected else 'Phone not reachable; absence timer active:', detected, flush=True)
                    previous_detected = detected
                time.sleep(check_every)
        threading.Thread(target=watch, daemon=True).start()
    previous = None
    last_command = 0.0
    try:
        while True:
            now = datetime.now()
            stamp = time.monotonic()
            shown = requested_display(schedule, tracker, now, stamp)
            # Keep the PC running for alarms, but release the display-on request when absent.
            flags = 0x80000001 | (0x2 if shown else 0)
            if not kernel.SetThreadExecutionState(flags):
                raise OSError('SetThreadExecutionState failed')
            if shown != previous or (not shown and stamp - last_command >= 30):
                display(shown)
                last_command = stamp
                if shown != previous:
                    print('Display requested:', 'ON' if shown else 'OFF', flush=True)
                previous = shown
            state = tracker.snapshot(stamp) if tracker else {}
            with _status_lock:
                _status.update(state, running=True, presence_enabled=tracker is not None,
                               screen_requested_on=shown, off_after_seconds=off_after,
                               checked_at=now.isoformat(timespec='seconds'))
            time.sleep(1)
    finally:
        with _status_lock:
            _status['running'] = False
        kernel.SetThreadExecutionState(0x80000000)
