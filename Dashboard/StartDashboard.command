#!/bin/bash
cd -- "$(dirname -- "$0")" || exit 1
if [ ! -x .calendar-venv/bin/python ]; then
  echo 'Run SetupCalendar.command first.'
  read -r -p 'Press Enter to close…'
  exit 1
fi
if lsof -iTCP:8765 -sTCP:LISTEN -t >/dev/null 2>&1; then
  echo 'Port 8765 is already in use. Stop the previous server with Ctrl+C and try again.'
  read -r -p 'Press Enter to close…'
  exit 1
fi
export LOCAL_AI_URL="${LOCAL_AI_URL:-http://127.0.0.1:8770}"
(sleep 2; open 'http://127.0.0.1:8765/dashboard.html') &
.calendar-venv/bin/python train_server.py
read -r -p 'Press Enter to close…'
