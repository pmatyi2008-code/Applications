"""Windows single-file entry point; resources are relative to bundled modules."""
import json
import os
from pathlib import Path
import subprocess
import sys
import threading
import urllib.request

APP_ID = 'private-dashboard-windows-v1'
URL = 'http://127.0.0.1:8765/dashboard.html?windows=1'
_instance_mutex = None


from app_config import data_home


def configure_tls():
    # A frozen Python cannot rely on the build machine's OpenSSL cert.pem.
    # Use the target machine's trust store for HTTPS and optional downloads.
    if not os.environ.get('SSL_CERT_FILE'):
        import wassima
        home = data_home()
        home.mkdir(parents=True, exist_ok=True)
        bundle = home / 'system-roots.pem'
        bundle.write_text(wassima.generate_ca_bundle(hybrid_store=True), encoding='ascii')
        os.environ['SSL_CERT_FILE'] = str(bundle)


def edge_path():
    for variable in ('ProgramFiles(x86)', 'ProgramFiles', 'LOCALAPPDATA'):
        base = os.environ.get(variable)
        if base:
            path = Path(base) / 'Microsoft/Edge/Application/msedge.exe'
            if path.is_file():
                return path
    raise RuntimeError('Microsoft Edge is not found. Install the Edge browser.')


def open_dashboard(refresh=False):
    if sys.platform == 'darwin':
        import webbrowser
        webbrowser.open('http://127.0.0.1:8765/dashboard.html')
        return
    from windows_browser import show_existing
    if show_existing(refresh=refresh):
        return
    subprocess.Popen([str(edge_path()),
                      '--user-data-dir=' + str(data_home() / 'EdgeProfile'),
                      '--no-first-run', '--start-fullscreen',
                      '--autoplay-policy=no-user-gesture-required',
                      '--disable-background-timer-throttling',
                      '--disable-renderer-backgrounding',
                      '--disable-backgrounding-occluded-windows', URL])
    import time
    for _ in range(30):
        time.sleep(.2)
        if show_existing():
            break


def existing_server():
    try:
        with urllib.request.urlopen('http://127.0.0.1:8765/health', timeout=2) as response:
            info = json.load(response)
            return info.get('app') == APP_ID and info.get('desktop_version') == '2'
    except (OSError, ValueError):
        return False


def claim_instance():
    global _instance_mutex
    if sys.platform != 'win32':
        return True
    import ctypes
    from ctypes import wintypes
    kernel = ctypes.windll.kernel32
    kernel.CreateMutexW.argtypes = [ctypes.c_void_p, wintypes.BOOL, wintypes.LPCWSTR]
    kernel.CreateMutexW.restype = wintypes.HANDLE
    _instance_mutex = kernel.CreateMutexW(None, False, 'Local\\PrivateDashboardDesktop')
    if not _instance_mutex:
        raise OSError('The Dashboard copy lock cannot be created.')
    if kernel.GetLastError() == 183:
        kernel.CloseHandle.argtypes = [wintypes.HANDLE]
        kernel.CloseHandle(_instance_mutex)
        _instance_mutex = None
        return False
    return True


def smoke_test():
    import icloud_calendar
    import train_server
    from zoneinfo import ZoneInfo
    icloud_calendar.dependencies()
    import keyring
    icloud_calendar.native_keyring(keyring)
    ZoneInfo('Europe/Budapest')
    base = Path(train_server.__file__).parent
    for filename in ('dashboard.html', 'assistant/client.html', 
                     'king_james.json', 'reading_plan.json', 'BIBLE_JSON_LICENSE.txt'):
        assert (base / filename).is_file(), filename
    for filename in ( 'king_james.json'):
        json.loads((base / filename).read_text(encoding='utf-8'))
    from cryptography.hazmat.primitives.serialization import load_pem_public_key
    load_pem_public_key((base / 'packaging/release-public.pem').read_bytes())
    assert (base / 'packaging/install-update.ps1').is_file()
    import calendar_write
    import bible_bridge
    import io
    import zipfile
    with zipfile.ZipFile(io.BytesIO(bible_bridge.extension_zip())) as extension:
        assert json.loads(extension.read('Dashboard-Bible-Bridge/manifest.json'))['manifest_version'] == 3


def main():
    if sys.platform == 'win32' and getattr(sys, 'frozen', False):
        import ctypes
        ctypes.windll.kernel32.SetDllDirectoryW(None)
    configure_tls()
    if '--self-test' in sys.argv:
        smoke_test()
        import tkinter as tk
        probe = tk.Tk()
        probe.withdraw()
        probe.destroy()
        Path(sys.argv[sys.argv.index('--self-test') + 1]).write_text('OK', encoding='utf-8')
        return
    if not claim_instance():
        import time
        for _ in range(40):
            if existing_server():
                open_dashboard()
                break
            time.sleep(.25)
        return
    import tkinter as tk
    from tkinter import ttk, messagebox
    import queue
    import app_config
    from ai_runtime import LocalAI
    from setup_ui import Settings
    import desktop_update
    root = tk.Tk()
    root.withdraw()
    ai = LocalAI()
    httpd = None
    try:
        if sys.platform == 'win32':
            edge_path()
        if existing_server():
            open_dashboard()
            root.destroy()
            return
        home = data_home()
        home.mkdir(parents=True, exist_ok=True)
        sys.stdout = sys.stderr = (home / 'dashboard.log').open('a', encoding='utf-8', buffering=1)
        config, configured = app_config.load()
        import icloud_calendar
        icloud_calendar.migrate_legacy()
        import train_server as server
        try:
            httpd = server.ThreadingHTTPServer(('127.0.0.1', server.PORT), server.Handler)
        except OSError:
            raise RuntimeError('The dashboard port (8765) is occupied. Stop the previous dashboard and restart this application.') from None
        if not configured:
            settings = Settings(root, config, first=True)
            if settings.result is None:
                return
            config = settings.result
        os.environ['DASHBOARD_DESKTOP_VERSION'] = '2'
        os.environ['DASHBOARD_APP_VERSION'] = desktop_update.VERSION
        os.environ['LOCAL_AI_URL'] = ''
        os.environ['DASHBOARD_CALENDAR_ENABLED'] = '1' if config['calendar_enabled'] else '0'
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        threading.Thread(target=server.loop, daemon=True).start()
        if sys.platform == 'win32':
            from windows_display import run as display_loop
            threading.Thread(target=display_loop, args=(server.display, server.phone_home if server.PHONE_IPS else None, server.CHECK_EVERY, server.OFF_AFTER), daemon=True).start()
        root.title('Dashboard')
        root.geometry('560x420')
        status = tk.StringVar(value='A Dashboard fut.')
        ttk.Label(root, text='Dashboard', font=('', 22, 'bold')).pack(pady=(20,10))
        ttk.Label(root, textvariable=status, wraplength=470).pack(pady=8)
        events = queue.Queue()
        updates = desktop_update.UpdateManager(config['update_source'], lambda staged, release: events.put(('update_ready', (staged, release))))
        desktop_update.ACTIVE = updates
        busy = [False]
        opened = [False]
        def reopen(refresh=False):
            try:
                open_dashboard(refresh=refresh)
                if refresh and sys.platform == 'win32':
                    from windows_browser import show_existing
                    root.after(2500, show_existing)
            except Exception as error:
                messagebox.showerror('Dashboard', str(error))
        def activate(value):
            busy[0] = True
            settings_button.state(['disabled'])
            os.environ['LOCAL_AI_URL'] = ''
            os.environ['DASHBOARD_CALENDAR_ENABLED'] = '1' if value['calendar_enabled'] else '0'
            status.set('Use Settings…')
            def work():
                try:
                    ai.close()
                    mode = value['ai_mode']
                    endpoint = ai.start(value) if mode == 'local' else value['server_url'] if mode == 'remote' else ''
                    os.environ['LOCAL_AI_URL'] = endpoint
                    events.put(('ok', {'local':'A helyi AI fut.', 'remote':'Use the configured AI server.', 'off':'AI kikapcsolva.'}[mode]))
                except Exception as error:
                    events.put(('error', str(error)))
            threading.Thread(target=work, daemon=True).start()
        def edit():
            nonlocal config
            settings = Settings(root, config)
            if settings.result:
                config = settings.result
                updates.source = config['update_source']
                activate(config)
        def poll():
            try:
                kind, message = events.get_nowait()
                if kind == 'update_ready':
                    desktop_update.launch_installer(*message)
                    root.destroy()
                    return
                busy[0] = False
                os.environ['DASHBOARD_READY'] = '1'
                settings_button.state(['!disabled'])
                status.set(message + ' Leave the browser and program open for alarm.' if kind == 'ok' else 'Az AI nem indult el; dashboard can be used. Open settings.')
                if kind == 'error':
                    messagebox.showerror('Configure AI', message)
                else:
                    if not opened[0]:
                        root.iconify()
                        reopen(refresh=True)
                        opened[0] = True
            except queue.Empty:
                pass
            except Exception as error:
                messagebox.showerror('Refresh', str(error))
            snapshot = updates.snapshot()
            update_status.set('Version: ' + desktop_update.VERSION + ' · ' + snapshot['message'])
            install_button.state(['!disabled'] if snapshot['available'] and not snapshot['busy'] and snapshot['supported'] else ['disabled'])
            root.after(150, poll)
        def close():
            if busy[0]:
                messagebox.showinfo('Dashboard', 'Wait for the AI to go, then close the app.')
            else:
                root.destroy()
        ttk.Button(root, text='Open Dashboard', command=reopen).pack(pady=4)
        settings_button = ttk.Button(root, text='Settings: AI and Calendar', command=edit)
        settings_button.pack(pady=4)
        update_status = tk.StringVar(value='Version: ' + desktop_update.VERSION)
        ttk.Label(root, textvariable=update_status, wraplength=510).pack(pady=(16, 6))
        ttk.Button(root, text='Search for updates', command=updates.check).pack(pady=3)
        install_button = ttk.Button(root, text='Updating and restarting', command=updates.install, state='disabled')
        install_button.pack(pady=3)
        ttk.Button(root, text='Stop Dashboard', command=close).pack(pady=4)
        root.protocol('WM_DELETE_WINDOW', close)
        root.deiconify()
        activate(config)
        def check_updates():
            if sys.platform == 'win32':
                updates.check()
            root.after(6 * 60 * 60 * 1000, check_updates)
        root.after(3000, check_updates)
        root.after(150, poll)
        root.mainloop()
    except Exception as error:
        messagebox.showerror('Dashboard (s)', str(error))
        raise
    finally:
        desktop_update.ACTIVE = None
        ai.close()
        if httpd:
            # Closing the socket also works if first-run setup was cancelled
            # before the serve_forever thread was started.
            httpd.server_close()
        try:
            root.destroy()
        except tk.TclError:
            pass


if __name__ == '__main__':
    main()
