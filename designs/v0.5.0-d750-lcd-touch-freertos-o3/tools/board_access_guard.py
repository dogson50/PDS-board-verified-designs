"""Shared volatile-board lock; compatible with the existing CPU workspace.

The original external helper still takes precedence when installed. This
fallback only removes an import dependency; it never configures the board.
"""
from contextlib import contextmanager
from pathlib import Path
import json, msvcrt, os, subprocess, threading

_mutex = threading.RLock()
_depth = 0
_stream = None
LOCK = Path(os.environ.get('XINGSHU_BOARD_LOCK',
    'E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock'))

def active_downloaders():
    query = "Get-CimInstance Win32_Process | Where-Object {$_.Name -eq 'cdt_cfg_shell.exe' -or $_.Name -eq 'openocd.exe'} | Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Compress"
    p = subprocess.run(['powershell', '-NoProfile', '-Command', query],
        capture_output=True, text=True, timeout=15, creationflags=subprocess.CREATE_NO_WINDOW)
    assert p.returncode == 0, p.stderr
    value = json.loads(p.stdout) if p.stdout.strip() else []
    return [value] if isinstance(value, dict) else value

@contextmanager
def exclusive():
    global _depth, _stream
    with _mutex:
        outer = _depth == 0
        if outer:
            LOCK.parent.mkdir(parents=True, exist_ok=True)
            try:
                with LOCK.open('xb') as f: f.write(b'0')
            except FileExistsError:
                pass
            _stream = LOCK.open('r+b')
            _stream.seek(0)
            try:
                msvcrt.locking(_stream.fileno(), msvcrt.LK_NBLCK, 1)
            except OSError:
                _stream.close(); _stream = None
                raise RuntimeError('Another cooperating board task holds the workspace JTAG/board lock.')
        _depth += 1
        try:
            active = active_downloaders()
            assert not active, 'An external JTAG downloader is active; no configuration started: ' + str(active)
            yield dict(pid=os.getpid(), workspace_lock_held=True, active_downloaders_before=[])
        finally:
            _depth -= 1
            if outer:
                _stream.seek(0)
                msvcrt.locking(_stream.fileno(), msvcrt.LK_UNLCK, 1)
                _stream.close(); _stream = None
