"""First-run and reusable native settings dialog."""
import queue
import threading
import tkinter as tk
from tkinter import ttk, filedialog, messagebox
import webbrowser
import app_config
import ai_runtime


class Settings:
    def __init__(self, parent, config, first=False):
        self.result = None
        self.busy = False
        self.events = queue.Queue()
        self.window = tk.Toplevel(parent)
        self.window.title('Dashboard the first start' if first else 'Dashboard - Settings')
        self.window.geometry('880x720')
        self.window.minsize(780, 650)
        self.window.protocol('WM_DELETE_WINDOW', self.cancel)
        self.values = {k: (tk.BooleanVar(value=v) if isinstance(v, bool) else tk.StringVar(value=v)) for k,v in config.items()}
        ttk.Label(self.window, text='Set your own Dashboard', font=('', 19, 'bold')).pack(anchor='w', padx=22, pady=(18, 5))
        ttk.Label(self.window, text='The AI and calendar can be omitted. Options may be modified later.').pack(anchor='w', padx=22, pady=(0, 15))
        tabs = ttk.Notebook(self.window)
        tabs.pack(fill='both', expand=True, padx=20)
        self.ai_tab = ttk.Frame(tabs, padding=14)
        self.calendar_tab = ttk.Frame(tabs, padding=14)
        tabs.add(self.ai_tab, text='AI and models')
        tabs.add(self.calendar_tab, text='iCloud calendar')
        update_tab = ttk.Frame(tabs, padding=14)
        update_tab.columnconfigure(1, weight=1)
        tabs.add(update_tab, text='Updates')
        self.field(update_tab, 0, 'Updated expenditure list', 'update_source')
        ttk.Label(update_tab, text='Windows EXE checks the new release on departure and every six hours.\nThe installation can be started with the Update and Restart button.\nExpenditure will be served by the Mac Documents / Dashboard Updates folder.', wraplength=720).grid(row=1, column=0, columnspan=3, sticky='w', pady=12)
        self.ai_tab.columnconfigure(1, weight=1)
        for row, (label, value) in enumerate((('I don’t want an AI', 'off'), ('I’m connected to an existing AI server', 'remote'), ('I’m running AI on this plane', 'local'))):
            ttk.Radiobutton(self.ai_tab, text=label, value=value, variable=self.values['ai_mode'], command=self.mode_changed).grid(row=row, column=0, columnspan=3, sticky='w', pady=3)
        self.remote = ttk.Frame(self.ai_tab)
        self.remote.grid(row=3, column=0, columnspan=3, sticky='ew', pady=10)
        self.remote.columnconfigure(1, weight=1)
        self.field(self.remote, 0, 'Name of the AI server', 'server_url')
        ttk.Label(self.remote, text='Example: http://127.0.0.1:8770\nYou need to set audio and language models here on the server.', wraplength=720).grid(row=1, column=0, columnspan=3, sticky='w', pady=8)
        self.local = ttk.Frame(self.ai_tab)
        self.local.grid(row=4, column=0, columnspan=3, sticky='nsew')
        self.local.columnconfigure(1, weight=1)
        ttk.Label(self.local, text='Local AI requires Ollama. The homing environment of loud AI is installed by the application.', wraplength=730).grid(row=0, column=0, columnspan=3, sticky='w', pady=5)
        ttk.Button(self.local, text='Download Ollama', command=lambda:webbrowser.open('https://ollama.com/download')).grid(row=1, column=0, sticky='w', pady=4)
        self.field(self.local, 2, 'Ollama program', 'ollama', 'file')
        self.field(self.local, 3, 'Language Models Folder', 'model_dir', 'folder')
        self.field(self.local, 4, 'Ollama-modell neve', 'model')
        self.field(self.local, 5, 'Existing GGUF (optional)', 'gguf', 'file')
        self.field(self.local, 6, 'Whisper Model Folder', 'whisper_dir', 'folder')
        self.field(self.local, 7, 'Piper voice (.onnx)', 'piper_file', 'save')
        ttk.Checkbutton(self.local, text='Download missing models for selected locations', variable=self.values['download_models']).grid(row=8, column=0, columnspan=3, sticky='w', pady=8)
        ttk.Label(self.local, text='Download: specified Ollama model, Whisper Medium and the English Piper voice.\nMore GB storage space and internet is required. We do not overwrite existing audio models.', wraplength=730).grid(row=9, column=0, columnspan=3, sticky='w', pady=5)
        self.prepare_button = ttk.Button(self.local, text='Preparation / verification of Local AI', command=self.prepare)
        self.prepare_button.grid(row=10, column=0, columnspan=3, sticky='w', pady=10)
        self.build_calendar()
        self.status = tk.StringVar(value='Choose which functions you want to use.')
        ttk.Label(self.window, textvariable=self.status, wraplength=820).pack(fill='x', padx=22, pady=12)
        buttons = ttk.Frame(self.window)
        buttons.pack(fill='x', padx=22, pady=(0, 18))
        self.save_button = ttk.Button(buttons, text='Save & Start' if first else 'Save and Apply', command=self.save)
        self.save_button.pack(side='right')
        ttk.Button(buttons, text='Cancel', command=self.cancel).pack(side='right', padx=8)
        self.mode_changed()
        self.window.after(100, self.poll)
        self.window.grab_set()
        parent.wait_window(self.window)

    def field(self, frame, row, label, key, picker=None):
        ttk.Label(frame, text=label).grid(row=row, column=0, sticky='w', padx=(0, 10), pady=5)
        ttk.Entry(frame, textvariable=self.values[key]).grid(row=row, column=1, sticky='ew', pady=5)
        if picker:
            def browse():
                if picker == 'folder':
                    path = filedialog.askdirectory(parent=self.window, mustexist=False)
                elif picker == 'save':
                    path = filedialog.asksaveasfilename(parent=self.window, defaultextension='.onnx', confirmoverwrite=False, filetypes=[('Piper voice', '*.onnx')])
                else:
                    path = filedialog.askopenfilename(parent=self.window)
                if path:
                    self.values[key].set(path)
            ttk.Button(frame, text='Browse…', command=browse).grid(row=row, column=2, padx=(8,0))

    def mode_changed(self):
        self.remote.grid_remove()
        self.local.grid_remove()
        if self.values['ai_mode'].get() == 'local':
            self.local.grid()
        elif self.values['ai_mode'].get() == 'remote':
            self.remote.grid()

    def build_calendar(self):
        frame = self.calendar_tab
        frame.columnconfigure(1, weight=1)
        ttk.Checkbutton(frame, text='I’d like to use my iCloud calendar', variable=self.values['calendar_enabled']).grid(row=0, column=0, columnspan=2, sticky='w', pady=10)
        ttk.Label(frame, text='Enter your Apple account’s e-mail address and separate application password.\nThe password will be placed in the Windows dictionary or Mac’s Keycircle.\nThe application password is not the same as the Apple account entry password.', wraplength=740).grid(row=1, column=0, columnspan=2, sticky='w', pady=10)
        self.account = tk.StringVar()
        self.password = tk.StringVar()
        import icloud_calendar
        current = icloud_calendar.load_config()
        if current:
            self.account.set(current['username'])
        for row, label, variable, show in ((2, 'Apple account e-mail', self.account, ''), (3, 'Application password', self.password, '•')):
            ttk.Label(frame, text=label).grid(row=row, column=0, sticky='w', padx=(0,12), pady=8)
            ttk.Entry(frame, textvariable=variable, show=show).grid(row=row, column=1, sticky='ew')
        ttk.Button(frame, text='Apple Account: Create Application Password', command=lambda:webbrowser.open('https://account.apple.com/')).grid(row=4, column=0, columnspan=2, sticky='w', pady=8)
        self.connect_button = ttk.Button(frame, text='Connect Calendar', command=self.connect_calendar)
        self.connect_button.grid(row=5, column=0, columnspan=2, sticky='w', pady=10)
        self.calendar_status = tk.StringVar(value=('Csatlakoztatva: ' + ', '.join(c['name'] for c in current['calendars'])) if current else 'There’s no calendar connected yet. You can do that later.')
        ttk.Label(frame, textvariable=self.calendar_status, wraplength=740).grid(row=6, column=0, columnspan=2, sticky='w', pady=10)

    def job(self, callback):
        if self.busy:
            return
        self.busy = True
        for b in (self.save_button, self.prepare_button, self.connect_button):
            b.state(['disabled'])
        def work():
            try:
                self.events.put(('done', callback()))
            except Exception as error:
                self.events.put(('error', str(error)))
        threading.Thread(target=work, daemon=True).start()

    def poll(self):
        try:
            while True:
                kind, value = self.events.get_nowait()
                if kind == 'progress':
                    self.status.set(value)
                else:
                    self.busy = False
                    for b in (self.save_button, self.prepare_button, self.connect_button):
                        b.state(['!disabled'])
                    self.status.set(value)
                    if kind == 'error':
                        messagebox.showerror('Dashboard', value, parent=self.window)
                    elif value.startswith('Calendar'):
                        self.calendar_status.set(value)
                        self.values['calendar_enabled'].set(True)
        except queue.Empty:
            pass
        self.window.after(100, self.poll)

    def config(self):
        return app_config.validate({k:v.get() for k,v in self.values.items()})

    def prepare(self):
        try:
            config = self.config()
            self.status.set('The detailed log will begin: ' + str(app_config.data_home() / 'ai-setup.log'))
            def task():
                ai_runtime.prepare(config, lambda text:self.events.put(('progress', text)))
                return 'Local AI is successful in preparing. Now you can save the settings.'
            self.job(task)
        except Exception as error:
            messagebox.showerror('Dashboard', str(error), parent=self.window)

    def connect_calendar(self):
        import icloud_calendar
        username, password = self.account.get(), self.password.get()
        self.password.set('')
        self.status.set('Connection to iCloud…')
        def task():
            result = icloud_calendar.configure_account(username, password)
            return 'Calendar connected: ' + ', '.join(result['calendars'])
        self.job(task)

    def save(self):
        try:
            values = self.config()
            if values['calendar_enabled']:
                import icloud_calendar
                if not icloud_calendar.load_config():
                    raise ValueError('Connect your calendar or turn off using the calendar.')
            self.result = app_config.save(values)
            self.window.destroy()
        except Exception as error:
            messagebox.showerror('Dashboard', str(error), parent=self.window)

    def cancel(self):
        if self.busy:
            messagebox.showinfo('Dashboard', 'The preparations are still running; the detailed status is shown in ai-setup.log.', parent=self.window)
            return
        self.window.destroy()
