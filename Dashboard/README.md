# Dashboard

A local browser dashboard for a shared display. It combines time, weather, public transport, a reading plan, daily verses and an optional calendar. The sample train panel covers Gödöllő to Budapest-Keleti. The bundled timetable is a snapshot. Check a current journey planner before travel.

## Quick start

From this directory, use Python 3.11 or newer.

```sh
python3 train_server.py
```

Open [Dashboard](http://127.0.0.1:8765/dashboard.html) on the same computer. Stop the process with Ctrl+C. Local reading uses the King James Version. Weather and live updates depend on external providers. You can set `YVP_APP_KEY` in your own shell for the optional daily reference service.

## Calendar and packaging

On macOS, run `bash SetupCalendar.command` followed by `bash StartDashboard.command`. On Windows, use `SetupCalendar.cmd` followed by `StartDashboard.cmd`. Calendar dependencies are listed in `calendar/requirements.txt`. Connect only your own calendar and keep credentials out of the project.

Optional Bible.com plan pairing is described in the [extension guide](bible_extension/). Local voice services need separate models. Always keep the local server on the loopback interface.

For desktop builds, use `bash packaging/build-macos.sh` on a Mac or `BuildWindows.cmd` on Windows. The build uses PyInstaller and the specification in `windows/`. A release-signing private key is unnecessary for ordinary local use.

Run `python3 -m unittest discover -s tests -p 'test_bible.py'` to check passage lookup and the reading plan.
