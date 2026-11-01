"""Bounded SSH evidence; the optional first-byte lock probe releases immediately.

Never starts PDS, scans JTAG, opens a UART, or configures the FPGA.
"""
import argparse
import base64
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time


OUT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/remote_recovery_20261102')
HOST = 'xj_desktop@xiaojun.tail1d9244.ts.net'
RUNTIME = r'C:\Users\xj_desktop\d750_v06_runtime_20261022'
LOCK = r'E:\PDS_CPU\handoff_20261009\work\soc200_scratch\volatile_board_access.lock'


def query(name, source, print_stdout=True):
    folder = OUT / name
    folder.mkdir(parents=True, exist_ok=False)
    encoded = base64.b64encode((
        "$ErrorActionPreference='Stop';[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false);"
        + source).encode('utf-16le')).decode('ascii')
    ssh = shutil.which('ssh') or str(Path(os.environ['SystemRoot']) / 'Sysnative/OpenSSH/ssh.exe')
    command = [ssh, '-v', '-i', str(Path.home() / '.ssh/id_ed25519_a800'),
               '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes',
               '-o', 'StrictHostKeyChecking=yes', '-o', 'ConnectTimeout=8',
               '-o', 'ConnectionAttempts=1', '-o', 'ServerAliveInterval=5',
               '-o', 'ServerAliveCountMax=2', HOST,
               'powershell -NoProfile -NonInteractive -EncodedCommand ' + encoded]
    if len(command[-1]) > 7800:
        raise RuntimeError('Remote command exceeds Windows bounded command size')
    start = time.monotonic()
    try:
        result = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, timeout=25)
        stdout, stderr, code = result.stdout, result.stderr, result.returncode
    except subprocess.TimeoutExpired as exc:
        stdout, stderr, code = exc.stdout or b'', exc.stderr or b'', 124
    for suffix, content in [('stdout', stdout), ('stderr', stderr)]:
        (folder / suffix).write_bytes(content)
    row = {'recorded_at': datetime.now().astimezone().isoformat(), 'host': HOST,
           'exit_code': code, 'seconds': round(time.monotonic() - start, 3),
           'budget_seconds': 25, 'command': command, 'source': source,
           'stdout_sha256': hashlib.sha256(stdout).hexdigest(),
           'stderr_sha256': hashlib.sha256(stderr).hexdigest(),
           'board_state_changed': False, 'jtag_scan': False, 'uart_open': False}
    (folder / 'RESULT.json').write_text(json.dumps(row, ensure_ascii=True, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'name': name, 'exit_code': code, 'seconds': row['seconds']}, ensure_ascii=True), flush=True)
    if print_stdout:
        print(stdout.decode('utf-8-sig', errors='replace'), flush=True)
    if code:
        print(stderr.decode('utf-8', errors='replace'), flush=True)
    return code


def inventory():
    queries = {
        'identity': "hostname;whoami;Get-Date -Format o;Get-Service sshd,Tailscale | Select-Object Name,Status | ConvertTo-Json -Compress",
        'processes': r"""
Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'pds|cdt|python|openocd|putty|teraterm|serial|quartus|jtag'} |
Select-Object ProcessId,ParentProcessId,Name,CreationDate,ExecutablePath,CommandLine | ConvertTo-Json -Depth 3;
'CONFIG_PORT';netstat -ano | Select-String ':65420';'SESSIONS';quser
""",
        'guard_source': r"""
$roots=@('E:\PDS_CPU\handoff_20261009','C:\Users\xj_desktop\d750_v06_runtime_20261022');
foreach($r in $roots){Get-ChildItem -LiteralPath $r -Filter board_access_guard.py -File -Recurse -Depth 4 -ErrorAction SilentlyContinue |
Select-Object -First 8 | ForEach-Object {'GUARD|'+$_.FullName;Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256;Get-Content -LiteralPath $_.FullName -Raw}}
""",
        'frozen_tools': r"""
$r='C:\Users\xj_desktop\d750_v06_runtime_20261022';
foreach($n in @('soc125-hdmi180-qualified-r1\d750_b044_lcd_touch_integration.sbit','soc125-hdmi180-qualified-r1\selected_build.json','designs\v0.6.0-d750-175-camera-touch-integration\host\run_soc_bringup.py')){
$p=Join-Path $r $n;Get-FileHash -LiteralPath $p -Algorithm SHA256 | Format-List;
if($n -like '*.json'){Get-Content -LiteralPath $p -Raw}};
foreach($n in @('cdt_js.exe','cdt_cfg_shell.exe','pds.exe')){Get-Item -LiteralPath (Join-Path 'D:\pango\PDS_2025.2-ads\bin' $n) | Select-Object FullName,Length,@{n='Version';e={$_.VersionInfo.FileVersion}} | Format-List}
""",
        'devices': r"""
Get-PnpDevice -PresentOnly | Where-Object {$_.FriendlyName -match 'Cable II|JTAG|Blaster|CP210|FTDI|USB Serial' -or $_.InstanceId -match 'VID_0547|VID_09FB|VID_0403|VID_10C4'} |
Select-Object Class,Status,FriendlyName,InstanceId | ConvertTo-Json -Depth 3;
'SERIAL_ENUM_ONLY';[IO.Ports.SerialPort]::GetPortNames()
""",
    }
    failures = 0
    for name, source in queries.items():
        failed = query(name, source)
        failures += bool(failed)
        if failed and name == 'identity':
            break
    return int(bool(failures))


def task_detail():
    return query('task_detail_r2', r"""
$p=Get-CimInstance Win32_Process;
$ids=@(76964,51668,90092,90928,69184,38700);
$rows=@($p | Where-Object {$_.ProcessId -in $ids -or $_.ParentProcessId -in $ids});
$rows | Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Depth 3;
foreach($q in ($rows | Where-Object {$_.ProcessId -in $ids})){
$o=Invoke-CimMethod -InputObject $q -MethodName GetOwner;
'OWNER|{0}|{1}\{2}' -f $q.ProcessId,$o.Domain,$o.User};
foreach($f in @('E:\PDS_CPU\D750_NPU_YOLO_20261018\tools\i10c_p89_frontend_route_local.py',
'E:\PDS_CPU\handoff_20261009\work\soc200_optimization\soc_expansion_20261011\bootstrap.py')){
if(Test-Path -LiteralPath $f){'SOURCE|'+$f;Get-FileHash -LiteralPath $f -Algorithm SHA256;
Get-Content -LiteralPath $f -TotalCount 240}}
""")


def final_check():
    return query('final_readonly', r"""
$root='E:\PDS_CPU\V061_CPU_NPU_INTEGRATION_20261028';
foreach($rel in @('tools\i10c_p89_frontend_route_local.py',
'analysis\I10C_SOC_TIMING_20261031\P89_FRONTEND_ROUTE_LOCAL_R1\read_banks8\run.tcl')){
$f=Join-Path $root $rel;if(Test-Path -LiteralPath $f){'SOURCE|'+$f;
Get-FileHash -LiteralPath $f -Algorithm SHA256 | Select-Object Path,Hash | ConvertTo-Json -Compress;
Get-Content -LiteralPath $f -TotalCount 170}};
$r='C:\Users\xj_desktop\d750_v06_runtime_20261022';
foreach($rel in @('soc125-hdmi180-qualified-r1','designs\v0.6.0-d750-175-camera-touch-integration\artifacts\soc125_field_accepted_20261023')){
$f=Join-Path $r $rel;if(Test-Path -LiteralPath $f){'ARTIFACT_DIR|'+$f;
Get-ChildItem -LiteralPath $f -File | Select-Object Name,Length | ConvertTo-Json -Compress;
foreach($n in @('loader.bin','LOADER_IMAGE.json','gui125_r4.bin')){
$p=Join-Path $f $n;if(Test-Path -LiteralPath $p){Get-FileHash -LiteralPath $p -Algorithm SHA256 | Select-Object Path,Hash | ConvertTo-Json -Compress}}}};
'REALTIME_BOARD_TOOLS';Get-CimInstance Win32_Process |
Where-Object {$_.Name -match 'cdt|openocd|pds_shell|jtagserver|serial|putty|teraterm'} |
Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Depth 3;
'PORT65420';netstat -ano | Select-String ':65420'
""")


def health_scripts():
    return query('health_scripts', r"""
$r='C:\Users\xj_desktop\d750_v06_runtime_20261022';
$rows=foreach($rel in @('soc125-hdmi180-qualified-r1\run_soc_bringup.py',
'designs\v0.6.0-d750-175-camera-touch-integration\host\run_soc_bringup.py')){
$p=Join-Path $r $rel;[PSCustomObject]@{path=$p;sha256=(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash;
content_b64=[Convert]::ToBase64String([IO.File]::ReadAllBytes($p))}};
$rows | ConvertTo-Json -Depth 3
""", print_stdout=False)


def status():
    return query('final_status', r"""
Get-Date -Format o;Get-CimInstance Win32_Process |
Where-Object {$_.Name -match 'pds|cdt|python|openocd|putty|teraterm|jtagserver'} |
Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Depth 3;
'PORT65420';netstat -ano | Select-String ':65420'
""")


def dependencies():
    return query('health_dependencies', r"""
foreach($n in @('board_access_guard.py','uart_download.py','package_firmware.py')){
$p=Join-Path 'C:\Users\xj_desktop\d750_v06_runtime_20261022\designs\v0.5.0-d750-lcd-touch-freertos-o3\tools' $n;
Get-FileHash -LiteralPath $p -Algorithm SHA256 | Select-Object Path,Hash | ConvertTo-Json -Compress};
& 'C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe' -B -c 'import serial; print(serial.__version__)';
exit $LASTEXITCODE
""")


def post_stop():
    return query('authorized_post_stop_r1', r"""
Get-Date -Format o;Get-CimInstance Win32_Process |
Where-Object {$_.Name -match 'cdt|pds|python|openocd'} |
Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Depth 3;
'PORT65420';netstat -ano | Select-String ':65420';
Get-Content -LiteralPath 'C:\Users\xj_desktop\v1_health_scan_20261102_r1\RESULT.json' -Raw;
Get-FileHash -LiteralPath 'C:\Users\xj_desktop\v1_health_scan_20261102_r1\scan.log' -Algorithm SHA256 | Select-Object Path,Hash | ConvertTo-Json -Compress
""")


def lock_probe(label):
    source = r'''
import datetime, errno, json, msvcrt, os, time
path = %r
row = {'recorded_at': datetime.datetime.now().astimezone().isoformat(), 'path': path,
       'pid': os.getpid(), 'locked_byte': 0, 'byte_count': 1, 'mode': 'LK_NBLCK',
       'file_created': False, 'file_written': False, 'released': False}
started = time.monotonic()
fd = None
acquired = False
try:
    fd = os.open(path, os.O_RDWR | os.O_BINARY)
    before = os.fstat(fd)
    row['size_before'] = before.st_size
    os.lseek(fd, 0, os.SEEK_SET)
    try:
        msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
        acquired = True
        row['status'] = 'FREE_AT_PROBE'
    except OSError as exc:
        row.update(status='LOCK_DENIED' if exc.errno in (errno.EACCES, errno.EDEADLK) else 'PROBE_ERROR',
                   errno=exc.errno, winerror=getattr(exc, 'winerror', None), message=str(exc))
finally:
    if fd is not None:
        try:
            if acquired:
                os.lseek(fd, 0, os.SEEK_SET)
                msvcrt.locking(fd, msvcrt.LK_UNLCK, 1)
                row['released'] = True
            after = os.fstat(fd)
            row['file_size_and_mtime_unchanged'] = (before.st_size, before.st_mtime_ns) == (after.st_size, after.st_mtime_ns)
        finally:
            os.close(fd)
    row['seconds'] = round(time.monotonic() - started, 6)
    print(json.dumps(row, sort_keys=True), flush=True)
''' % LOCK
    payload = base64.b64encode(source.encode('utf-8')).decode('ascii')
    return query(label, "& 'C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe' -B -c \"import base64;exec(base64.b64decode('" + payload + "'))\";exit $LASTEXITCODE")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['inventory', 'lock', 'task-detail', 'final-check', 'health-scripts', 'status', 'dependencies', 'post-stop'])
    parser.add_argument('--label', default='byte_lock_probe')
    args = parser.parse_args()
    if args.action == 'inventory':
        raise SystemExit(inventory())
    elif args.action == 'task-detail':
        raise SystemExit(task_detail())
    elif args.action == 'final-check':
        raise SystemExit(final_check())
    elif args.action == 'health-scripts':
        raise SystemExit(health_scripts())
    elif args.action == 'status':
        raise SystemExit(status())
    elif args.action == 'dependencies':
        raise SystemExit(dependencies())
    elif args.action == 'post-stop':
        raise SystemExit(post_stop())
    else:
        raise SystemExit(lock_probe(args.label))
