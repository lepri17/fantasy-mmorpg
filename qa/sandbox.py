"""Sandboxing for the QA bots: they can read the game but never write to it.

How it is enforced (real operating-system permissions, not a promise in code):

* Windows: each bot runs at **Low integrity level** (the same mechanism that
  sandboxes browser tabs). A Low process cannot write to any normal file of
  the user, including the project and the real game saves. Only the bot's own
  output and user-data folders are labelled Low, so it can write there.
* Linux as root: each bot runs as the unprivileged user ``nobody`` (setpriv).
  The project is owned by root and not writable for others; only the bot's
  folders are given to ``nobody``.
* Linux as a normal user: each bot runs inside ``bwrap`` (bubblewrap) with the
  whole filesystem mounted read-only, except the bot's own folders.

Each bot also proves it at start: it tries to write into the game copy and
into the original project, and refuses to play if either write works.
"""

from __future__ import annotations

import os
import shutil
import signal
import stat
import subprocess
import sys
import time
from pathlib import Path

IS_WINDOWS = os.name == "nt"
NOBODY_UID = 65534
NOBODY_GID = 65534


class SandboxError(RuntimeError):
    pass


def describe() -> str:
    if IS_WINDOWS:
        return "windows-low-integrity"
    if hasattr(os, "geteuid") and os.geteuid() == 0:
        return "linux-setpriv-nobody" if shutil.which("setpriv") else "unavailable"
    return "linux-bwrap-readonly" if shutil.which("bwrap") else "unavailable"


# --- preparing folders -----------------------------------------------------------


def lock_snapshot(snapshot: Path) -> None:
    """Make the game copy read-only for everyone (an extra layer)."""
    for path in [snapshot, *snapshot.rglob("*")]:
        try:
            mode = path.stat().st_mode
            path.chmod(mode & ~(stat.S_IWUSR | stat.S_IWGRP | stat.S_IWOTH))
        except OSError:
            pass


def unlock_snapshot(snapshot: Path) -> None:
    for path in [snapshot, *snapshot.rglob("*")]:
        try:
            path.chmod(path.stat().st_mode | stat.S_IWUSR)
        except OSError:
            pass


def grant_bot_folder(folder: Path) -> None:
    """Let a sandboxed bot write here (and only here)."""
    folder.mkdir(parents=True, exist_ok=True)
    if IS_WINDOWS:
        result = subprocess.run(
            ["icacls", str(folder), "/setintegritylevel", "(OI)(CI)low"],
            capture_output=True,
            text=True,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        if result.returncode != 0:
            raise SandboxError(f"icacls failed on {folder}: {result.stdout} {result.stderr}")
    elif describe() == "linux-setpriv-nobody":
        for path in [folder, *folder.rglob("*")]:
            os.chown(path, NOBODY_UID, NOBODY_GID)


def take_back_folder(folder: Path) -> None:
    """After the run, the orchestrator owns the bot's output again."""
    if not IS_WINDOWS and describe() == "linux-setpriv-nobody" and folder.exists():
        uid, gid = os.getuid(), os.getgid()
        for path in [folder, *folder.rglob("*")]:
            try:
                os.chown(path, uid, gid)
            except OSError:
                pass


def bot_environment(home: Path) -> dict:
    """Everything the game calls user:// goes to the bot's own folder."""
    env = dict(os.environ)
    if IS_WINDOWS:
        env["APPDATA"] = str(home / "AppData" / "Roaming")
        env["LOCALAPPDATA"] = str(home / "AppData" / "Local")
        env["TEMP"] = env["TMP"] = str(home / "Temp")
        for key in ("APPDATA", "LOCALAPPDATA", "TEMP"):
            Path(env[key]).mkdir(parents=True, exist_ok=True)
    else:
        env["HOME"] = str(home)
        env["XDG_DATA_HOME"] = str(home / "data")
        env["XDG_CONFIG_HOME"] = str(home / "config")
        env["XDG_CACHE_HOME"] = str(home / "cache")
        for key in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
            Path(env[key]).mkdir(parents=True, exist_ok=True)
    return env


# --- launching ---------------------------------------------------------------------


class BotProcess:
    """A running bot (one Godot), whatever the sandbox."""

    def __init__(self, popen=None, win=None):
        self._popen = popen
        self._win = win

    @property
    def pid(self) -> int:
        return self._popen.pid if self._popen else self._win.pid

    def poll(self):
        return self._popen.poll() if self._popen else self._win.poll()

    def kill(self) -> None:
        if self._popen:
            try:
                os.killpg(self._popen.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError, AttributeError):
                self._popen.kill()
            try:
                self._popen.wait(timeout=10)
            except subprocess.TimeoutExpired:
                pass
        else:
            self._win.kill()

    def usage(self) -> tuple[float, float]:
        """(resident memory MB, CPU seconds) of the bot and its children."""
        if self._win:
            return self._win.usage()
        return _linux_group_usage(self._popen.pid)


def process_alive(pid: int) -> bool:
    """True while that process runs (the game the bots started with)."""
    if pid <= 0:
        return False
    if IS_WINDOWS:  # pragma: no cover
        import ctypes

        handle = ctypes.windll.kernel32.OpenProcess(0x1000, False, pid)  # query limited information
        if not handle:
            return False
        code = ctypes.c_ulong()
        ctypes.windll.kernel32.GetExitCodeProcess(handle, ctypes.byref(code))
        ctypes.windll.kernel32.CloseHandle(handle)
        return code.value == 259  # STILL_ACTIVE
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def launch(command: list[str], env: dict, writable: list[Path], console_log: Path,
           low_priority: bool = True) -> BotProcess:
    mode = describe()
    if mode == "unavailable":
        raise SandboxError(
            "No sandbox available: on Linux run as root with setpriv, or install bubblewrap (bwrap)."
        )
    if IS_WINDOWS:
        return BotProcess(win=_WindowsLowProcess(command, env, low_priority))
    if mode == "linux-setpriv-nobody":
        wrapped = [
            "setpriv",
            f"--reuid={NOBODY_UID}",
            f"--regid={NOBODY_GID}",
            "--clear-groups",
            *command,
        ]
    else:
        wrapped = ["bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--bind", "/tmp", "/tmp"]
        for folder in writable:
            wrapped += ["--bind", str(folder), str(folder)]
        wrapped += ["--die-with-parent", *command]
    if low_priority and shutil.which("nice"):
        wrapped = ["nice", "-n", "10", *wrapped]  # the player's game comes first
    handle = open(console_log, "ab")
    popen = subprocess.Popen(
        wrapped,
        env=env,
        stdout=handle,
        stderr=subprocess.STDOUT,
        stdin=subprocess.DEVNULL,
        start_new_session=True,
    )
    handle.close()
    return BotProcess(popen=popen)


_CLOCK_TICKS = os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100


def _linux_group_usage(pgid: int) -> tuple[float, float]:
    rss_kb = 0
    cpu_ticks = 0
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            fields = (entry / "stat").read_text().rsplit(")", 1)[1].split()
            if int(fields[2]) != pgid:  # field 5 of /proc/pid/stat: process group
                continue
            cpu_ticks += int(fields[11]) + int(fields[12])
            for line in (entry / "status").read_text().splitlines():
                if line.startswith("VmRSS:"):
                    rss_kb += int(line.split()[1])
        except (OSError, IndexError, ValueError):
            continue
    return rss_kb / 1024.0, cpu_ticks / _CLOCK_TICKS


# --- Windows: Low integrity process via the Win32 API (ctypes, no extra packages) ---

if IS_WINDOWS:  # pragma: no cover - only runs on Windows
    import ctypes
    from ctypes import wintypes

    _advapi32 = ctypes.WinDLL("advapi32", use_last_error=True)
    _kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    _psapi = ctypes.WinDLL("psapi", use_last_error=True)

    class _SID_AND_ATTRIBUTES(ctypes.Structure):
        _fields_ = [("Sid", ctypes.c_void_p), ("Attributes", wintypes.DWORD)]

    class _TOKEN_MANDATORY_LABEL(ctypes.Structure):
        _fields_ = [("Label", _SID_AND_ATTRIBUTES)]

    class _STARTUPINFOW(ctypes.Structure):
        _fields_ = [
            ("cb", wintypes.DWORD), ("lpReserved", wintypes.LPWSTR), ("lpDesktop", wintypes.LPWSTR),
            ("lpTitle", wintypes.LPWSTR), ("dwX", wintypes.DWORD), ("dwY", wintypes.DWORD),
            ("dwXSize", wintypes.DWORD), ("dwYSize", wintypes.DWORD), ("dwXCountChars", wintypes.DWORD),
            ("dwYCountChars", wintypes.DWORD), ("dwFillAttribute", wintypes.DWORD),
            ("dwFlags", wintypes.DWORD), ("wShowWindow", wintypes.WORD), ("cbReserved2", wintypes.WORD),
            ("lpReserved2", ctypes.c_void_p), ("hStdInput", wintypes.HANDLE),
            ("hStdOutput", wintypes.HANDLE), ("hStdError", wintypes.HANDLE),
        ]

    class _PROCESS_INFORMATION(ctypes.Structure):
        _fields_ = [
            ("hProcess", wintypes.HANDLE), ("hThread", wintypes.HANDLE),
            ("dwProcessId", wintypes.DWORD), ("dwThreadId", wintypes.DWORD),
        ]

    class _PROCESS_MEMORY_COUNTERS(ctypes.Structure):
        _fields_ = [
            ("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD),
            ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    _H = wintypes.HANDLE
    _P = ctypes.c_void_p
    _kernel32.GetCurrentProcess.restype = _H
    _kernel32.GetCurrentProcess.argtypes = []
    _advapi32.OpenProcessToken.argtypes = [_H, wintypes.DWORD, ctypes.POINTER(_H)]
    _advapi32.DuplicateTokenEx.argtypes = [_H, wintypes.DWORD, _P, ctypes.c_int, ctypes.c_int, ctypes.POINTER(_H)]
    _advapi32.ConvertStringSidToSidW.argtypes = [wintypes.LPCWSTR, ctypes.POINTER(_P)]
    _advapi32.GetLengthSid.argtypes = [_P]
    _advapi32.GetLengthSid.restype = wintypes.DWORD
    _advapi32.SetTokenInformation.argtypes = [_H, ctypes.c_int, _P, wintypes.DWORD]
    _advapi32.CreateProcessAsUserW.argtypes = [
        _H, wintypes.LPCWSTR, wintypes.LPWSTR, _P, _P, wintypes.BOOL, wintypes.DWORD,
        _P, wintypes.LPCWSTR, _P, _P,
    ]
    _kernel32.CloseHandle.argtypes = [_H]
    _kernel32.LocalFree.argtypes = [_P]
    _kernel32.LocalFree.restype = _P
    _kernel32.WaitForSingleObject.argtypes = [_H, wintypes.DWORD]
    _kernel32.WaitForSingleObject.restype = wintypes.DWORD
    _kernel32.GetExitCodeProcess.argtypes = [_H, ctypes.POINTER(wintypes.DWORD)]
    _kernel32.TerminateProcess.argtypes = [_H, wintypes.UINT]
    _kernel32.GetProcessTimes.argtypes = [_H] + [ctypes.POINTER(wintypes.FILETIME)] * 4
    _psapi.GetProcessMemoryInfo.argtypes = [_H, _P, wintypes.DWORD]

    _TOKEN_ALL = 0x0001 | 0x0002 | 0x0008 | 0x0080 | 0x0100  # assign, duplicate, query, adjust
    _LOW_SID = "S-1-16-4096"
    _TOKEN_INTEGRITY_LEVEL = 25
    _SE_GROUP_INTEGRITY = 0x20
    _CREATE_UNICODE_ENVIRONMENT = 0x00000400
    _CREATE_NEW_PROCESS_GROUP = 0x00000200
    _BELOW_NORMAL_PRIORITY = 0x00004000

    def _check(ok, what):
        if not ok:
            raise SandboxError(f"{what} failed (Windows error {ctypes.get_last_error()})")

    class _WindowsLowProcess:
        def __init__(self, command: list[str], env: dict, low_priority: bool = True):
            token = wintypes.HANDLE()
            _check(
                _advapi32.OpenProcessToken(_kernel32.GetCurrentProcess(), _TOKEN_ALL, ctypes.byref(token)),
                "OpenProcessToken",
            )
            low_token = wintypes.HANDLE()
            _check(
                _advapi32.DuplicateTokenEx(token, 0, None, 2, 1, ctypes.byref(low_token)),
                "DuplicateTokenEx",
            )
            sid = ctypes.c_void_p()
            _check(_advapi32.ConvertStringSidToSidW(_LOW_SID, ctypes.byref(sid)), "ConvertStringSidToSid")
            label = _TOKEN_MANDATORY_LABEL()
            label.Label.Sid = sid
            label.Label.Attributes = _SE_GROUP_INTEGRITY
            size = ctypes.sizeof(label) + _advapi32.GetLengthSid(sid)
            _check(
                _advapi32.SetTokenInformation(
                    low_token, _TOKEN_INTEGRITY_LEVEL, ctypes.addressof(label), size
                ),
                "SetTokenInformation(Low)",
            )
            block = "".join(f"{key}={value}\0" for key, value in env.items()) + "\0"
            env_buffer = ctypes.create_unicode_buffer(block, len(block))
            command_line = ctypes.create_unicode_buffer(subprocess.list2cmdline(command))
            startup = _STARTUPINFOW()
            startup.cb = ctypes.sizeof(startup)
            info = _PROCESS_INFORMATION()
            _check(
                _advapi32.CreateProcessAsUserW(
                    low_token, None, command_line, None, None, False,
                    _CREATE_UNICODE_ENVIRONMENT | _CREATE_NEW_PROCESS_GROUP
                    | (_BELOW_NORMAL_PRIORITY if low_priority else 0),
                    ctypes.addressof(env_buffer), None, ctypes.addressof(startup), ctypes.addressof(info),
                ),
                "CreateProcessAsUser (Low integrity)",
            )
            _kernel32.CloseHandle(info.hThread)
            _kernel32.CloseHandle(token)
            _kernel32.CloseHandle(low_token)
            _kernel32.LocalFree(sid)
            self._handle = info.hProcess
            self.pid = int(info.dwProcessId)

        def poll(self):
            if _kernel32.WaitForSingleObject(self._handle, 0) != 0:
                return None
            code = wintypes.DWORD()
            _kernel32.GetExitCodeProcess(self._handle, ctypes.byref(code))
            return int(code.value)

        def kill(self):
            _kernel32.TerminateProcess(self._handle, 9)
            _kernel32.WaitForSingleObject(self._handle, 10000)

        def usage(self):
            counters = _PROCESS_MEMORY_COUNTERS()
            counters.cb = ctypes.sizeof(counters)
            _psapi.GetProcessMemoryInfo(self._handle, ctypes.addressof(counters), counters.cb)
            times = [wintypes.FILETIME() for _ in range(4)]
            _kernel32.GetProcessTimes(self._handle, *[ctypes.byref(t) for t in times])

            def seconds(ft):
                return ((ft.dwHighDateTime << 32) | ft.dwLowDateTime) / 1e7

            return counters.WorkingSetSize / 1048576.0, seconds(times[2]) + seconds(times[3])


# --- resources -------------------------------------------------------------------------


def system_memory_mb() -> tuple[float, float]:
    """(total, available) memory in MB."""
    if IS_WINDOWS:  # pragma: no cover
        import ctypes

        class _MEMORYSTATUSEX(ctypes.Structure):
            _fields_ = [
                ("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong),
                ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
            ]

        status = _MEMORYSTATUSEX()
        status.dwLength = ctypes.sizeof(status)
        ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status))
        return status.ullTotalPhys / 1048576.0, status.ullAvailPhys / 1048576.0
    values = {}
    for line in Path("/proc/meminfo").read_text().splitlines():
        key, rest = line.split(":", 1)
        values[key] = int(rest.split()[0]) / 1024.0
    return values.get("MemTotal", 0.0), values.get("MemAvailable", 0.0)


def now() -> float:
    return time.time()


if __name__ == "__main__":
    print(describe(), file=sys.stderr)
