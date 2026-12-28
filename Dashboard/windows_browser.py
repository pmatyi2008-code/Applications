"""Reuse the visible dashboard window; Windows fullscreen is verified explicitly."""
import ctypes
from ctypes import wintypes as w
import time


def show_existing(refresh=False):
    user = ctypes.windll.user32
    user.GetWindowTextW.argtypes = [w.HWND, w.LPWSTR, ctypes.c_int]
    user.GetWindowRect.argtypes = [w.HWND, ctypes.POINTER(w.RECT)]
    user.GetForegroundWindow.restype = w.HWND
    user.SetForegroundWindow.argtypes = [w.HWND]
    user.MonitorFromWindow.argtypes = [w.HWND, w.DWORD]
    user.MonitorFromWindow.restype = w.HANDLE
    handles = []
    @ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def collect(hwnd, unused):
        if user.IsWindowVisible(hwnd):
            text = ctypes.create_unicode_buffer(1024)
            user.GetWindowTextW(hwnd, text, len(text))
            if text.value.startswith('Desktop dashboard') and 'Edge' in text.value:
                handles.append(hwnd)
        return True
    user.EnumWindows(collect, 0)
    if not handles:
        return False
    hwnd = handles[0]
    if user.IsIconic(hwnd):
        user.ShowWindow(hwnd, 9)
    # Attach input only for activation, and always release it immediately.
    foreground = user.GetForegroundWindow()
    active_thread = user.GetWindowThreadProcessId(foreground, None)
    our_thread = ctypes.windll.kernel32.GetCurrentThreadId()
    attached = False
    try:
        if active_thread != our_thread:
            attached = bool(user.AttachThreadInput(our_thread, active_thread, True))
        user.SetForegroundWindow(hwnd)
    finally:
        if attached:
            user.AttachThreadInput(our_thread, active_thread, False)
    time.sleep(.2)
    if user.GetForegroundWindow() != hwnd:
        return True  # Never send keys into another application.
    def key(code):
        user.keybd_event(code, 0, 0, 0)
        user.keybd_event(code, 0, 2, 0)
    if refresh:
        user.keybd_event(0x11, 0, 0, 0)
        key(0x52)
        user.keybd_event(0x11, 0, 2, 0)
        time.sleep(.8)  # Edge can change window state while navigating.
    class MONITORINFO(ctypes.Structure):
        _fields_ = [('size', w.DWORD), ('monitor', w.RECT), ('work', w.RECT), ('flags', w.DWORD)]
    user.GetMonitorInfoW.argtypes = [w.HANDLE, ctypes.POINTER(MONITORINFO)]
    monitor, rect = MONITORINFO(), w.RECT()
    monitor.size = ctypes.sizeof(monitor)
    if not user.GetMonitorInfoW(user.MonitorFromWindow(hwnd, 2), ctypes.byref(monitor)):
        return True
    if not user.GetWindowRect(hwnd, ctypes.byref(rect)):
        return True
    if (rect.left, rect.top, rect.right, rect.bottom) != (monitor.monitor.left, monitor.monitor.top, monitor.monitor.right, monitor.monitor.bottom):
        key(0x7A)  # F11, only when the window is not already fullscreen.
        for _ in range(20):
            time.sleep(.1)
            user.GetWindowRect(hwnd, ctypes.byref(rect))
            if (rect.left, rect.top, rect.right, rect.bottom) == (monitor.monitor.left, monitor.monitor.top, monitor.monitor.right, monitor.monitor.bottom):
                break
    return True
