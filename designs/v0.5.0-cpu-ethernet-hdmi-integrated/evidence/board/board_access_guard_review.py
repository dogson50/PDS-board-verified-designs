"""Coordinate this workspace's volatile JTAG runs and detect active downloaders."""
from contextlib import contextmanager
import json
import msvcrt
import os
import subprocess
import threading
import bootstrap as flow

_mutex=threading.RLock()
_depth=0
_stream=None


def active_downloaders():
    query="Get-CimInstance Win32_Process | Where-Object {$_.Name -eq 'cdt_cfg_shell.exe' -or $_.Name -eq 'openocd.exe'} | Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Compress"
    p=subprocess.run(['powershell','-NoProfile','-Command',query],capture_output=True,text=True,
        timeout=15,creationflags=subprocess.CREATE_NO_WINDOW)
    assert p.returncode==0,p.stderr
    value=json.loads(p.stdout) if p.stdout.strip() else []
    return [value] if isinstance(value,dict) else value


@contextmanager
def exclusive():
    global _depth,_stream
    with _mutex:
        outer=_depth==0
        if outer:
            path=flow.ROOT/'work/soc200_scratch/volatile_board_access.lock'
            path.parent.mkdir(parents=True,exist_ok=True)
            try:
                with path.open('xb') as f:f.write(b'0')
            except FileExistsError:pass
            _stream=path.open('r+b');_stream.seek(0)
            try:msvcrt.locking(_stream.fileno(),msvcrt.LK_NBLCK,1)
            except OSError:
                _stream.close();_stream=None
                raise RuntimeError('Another cooperating board task holds the workspace JTAG/board lock.')
        _depth+=1
        try:
            active=active_downloaders()
            assert not active,'An external JTAG downloader is active; no configuration started: '+str(active)
            yield dict(pid=os.getpid(),workspace_lock_held=True,active_downloaders_before=[])
        finally:
            _depth-=1
            if outer:
                _stream.seek(0);msvcrt.locking(_stream.fileno(),msvcrt.LK_UNLCK,1)
                _stream.close();_stream=None

