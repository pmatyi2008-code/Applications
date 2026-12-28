#!/bin/bash
cd -- "$(dirname -- "$0")" || exit 1
if ! command -v python3 >/dev/null 2>&1; then
  echo 'Python 3 is missing. Install it from python.org.'
  read -r -p 'Press Enter to close…'
  exit 1
fi
if [ ! -x .calendar-venv/bin/python ]; then
  python3 -m venv .calendar-venv || exit 1
fi
.calendar-venv/bin/python -m pip install -r calendar/requirements.txt || exit 1
.calendar-venv/bin/python icloud_calendar.py
read -r -p 'Press Enter to close…'
