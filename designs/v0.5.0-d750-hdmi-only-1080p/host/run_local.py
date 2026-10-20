"""Run on the Windows PC physically wired to JTAG/camera/HDMI; no SSH required."""
from pathlib import Path
import argparse
import base64
import datetime as dt
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import time
import uuid
from query_display_paths import query

HOST = Path(__file__).resolve().parent
ROOT = HOST.parent
STOP = HOST / 'hdmi_camera.stop'
STATUS = HOST / 'hdmi_camera_status.json'


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def write(p, obj):
    p.write_text(json.dumps(obj, indent=2) + '\n', encoding='utf-8')


def check_release():
    summary = json.loads((ROOT/'evidence/BUILD_SUMMARY.json').read_text())
    if summary['firmware_id'] != 'D7500003' or summary['timing_status'] != 'PASS':
        raise RuntimeError('Expected the timing-passing D7500003 release')
    bit = ROOT/'artifacts/hdmi_in2out_top.sbit'
    if sha(bit) != summary['bit_sha256']:
        raise RuntimeError('Frozen bit SHA256 mismatch')
    for name, digest in json.loads((ROOT/'SOURCE_HASHES.json').read_text()).items():
        p = (ROOT/name).resolve();p.relative_to(ROOT)
        if sha(p) != digest: raise RuntimeError('Frozen source changed: '+name)
    if shutil.disk_usage(ROOT).free < 15*1024**3:
        raise RuntimeError('Keep at least 15 GiB free before programming/capture')
    return bit, summary


def display_target(config):
    paths = query().get('paths', [])
    choices = [p for p in paths if (p['source_name'] == config['display'] if config.get('display')
                                   else p['monitor_name'] == config['monitor_name'])]
    if len(choices) != 1: raise RuntimeError('Select one FPGA output in config.local.json; run -Probe to list displays')
    target = choices[0]
    if target['signal']['active'] != (1920, 1080) or target['signal']['pixel_rate'] != 148500000:
        raise RuntimeError('Set Windows ACTIVE HDMI signal to 1920x1080 60 Hz / 148.5 MHz')
    if tuple(target['desktop_position']) == (0, 0) or len(paths) < 2:
        raise RuntimeError('Use Extend displays and a separate primary work monitor')
    return target


def processes_busy(config):
    # Established board guard policy, plus all other programmer shells. Never kill.
    port = config.get('uart_port')
    pattern = r'(?i)(capture_uart|JTAG.*(program|scan)|program.*(\.sbit|\.bit|\.tcl))'
    if port: pattern = pattern[:-1] + '|'+re.escape(port)+r'\b)'
    script = f"""$ErrorActionPreference='Stop'
$pattern='{pattern}'
@{{busy=@(Get-CimInstance Win32_Process | Where-Object {{
 $_.ProcessId -ne {os.getpid()} -and ($_.Name -eq 'cdt_cfg_shell.exe' -or
 ($_.Name -in @('pds.exe','pds_shell.exe','python.exe','pythonw.exe','powershell.exe','pwsh.exe') -and
 $_.CommandLine -match $pattern))
}} | Select-Object ProcessId,Name)}} | ConvertTo-Json -Compress -Depth 4
"""
    encoded = base64.b64encode(script.encode('utf-16le')).decode('ascii')
    p = subprocess.run(['powershell.exe','-NoProfile','-EncodedCommand',encoded],
                       capture_output=True,text=True,encoding='utf-8',errors='replace',timeout=25)
    if p.returncode: raise RuntimeError('Board process guard failed: '+p.stderr[-500:])
    return json.loads(p.stdout)['busy']


def acquire(config):
    path = Path(config['lease_path']);path.parent.mkdir(parents=True, exist_ok=True)
    deadline = time.monotonic()+config['wait_seconds']
    token = uuid.uuid4().hex
    while True:
        busy = processes_busy(config)
        now = dt.datetime.now().astimezone()
        if not busy:
            try:
                if path.exists():
                    old = json.loads(path.read_text(encoding='utf-8-sig'))
                    if dt.datetime.fromisoformat(old['expires']) <= now:
                        path.unlink()
                # Same shared filename/JSON contract as the remote guard.
                with path.open('x', encoding='utf-8') as f:
                    json.dump(dict(token=token,owner='hdmi-local',pid=os.getpid(),acquired=now.isoformat(),
                                   expires=(now+dt.timedelta(minutes=15)).isoformat()),f)
                return path, token
            except FileExistsError: pass
            except (ValueError, KeyError): pass  # Malformed lease is busy, never bypass it.
        if time.monotonic() >= deadline: raise RuntimeError('Board/lease busy; no other process was stopped')
        time.sleep(min(5,max(0,deadline-time.monotonic())))


def stop_camera():
    STOP.write_text('cooperative stop\n')
    # The kernel byte lock proves this package preview has exited, including crashes.
    import msvcrt
    lock_path = HOST/'hdmi_camera.lock'
    for _ in range(40):
        with lock_path.open('a+b') as lock:
            if lock.tell()==0: lock.write(b'0');lock.flush()
            lock.seek(0)
            try:
                msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1)
                lock.seek(0);msvcrt.locking(lock.fileno(),msvcrt.LK_UNLCK,1)
                return
            except OSError: pass
        time.sleep(.25)
    raise RuntimeError('This package camera did not stop cooperatively')


def program(config, bit, out):
    cfg = Path(config['programmer'])
    if not cfg.is_file(): raise RuntimeError('Set programmer to your cdt_cfg_shell.exe in config.local.json')
    # Let cfg_connect perform the vendor handshake. A bare TCP probe is not
    # equivalent to the PDS service/driver initialization sequence.
    # Plain Tcl braces are safe for spaces/Unicode; reject brace/control characters.
    bit_text = bit.as_posix()
    if any(c in bit_text for c in '{}\r\n'): raise RuntimeError('Unsupported brace/control character in package path')
    script = out/'program.tcl'
    lines=['puts "FROZEN_D7500003_PROGRAM_START"']
    commands=[f'cfg_connect -ip 127.0.0.1 -port {config["programmer_port"]}',
              f'cfg_set_cable_property -index {config["cable_index"]} -freq 1MHz',
              'cfg_scan_chain',f'cfg_assign_file -file {{{bit_text}}} -device_index {config["device_index"]}',
              f'cfg_reset_fpga -device_index {config["device_index"]}',
              f'cfg_program -device_index {config["device_index"]}','cfg_disconnect']
    for i, command in enumerate(commands,2):
        lines.append(f'if {{[catch {{{command}}} e]}} {{puts "PROGRAM_ERROR=$e"; catch {{cfg_disconnect}}; exit {i}}}')
    lines.append('puts "FROZEN_D7500003_PROGRAM_OK"')
    script.write_text('\n'.join(lines)+'\n',encoding='utf-8')
    with (out/'program.log').open('w',encoding='utf-8') as log:
        p = subprocess.run([str(cfg),'-file',str(script)],stdout=log,stderr=subprocess.STDOUT,
                           timeout=240,creationflags=subprocess.CREATE_NO_WINDOW)
    text = (out/'program.log').read_text(encoding='utf-8',errors='replace')
    result=dict(rc=p.returncode,done_bit='The done bit is 1' in text,
                success_marker='FROZEN_D7500003_PROGRAM_OK' in text,bit_sha256=sha(bit))
    write(out/'program_result.json',result)
    if p.returncode or not result['done_bit'] or not result['success_marker']:
        raise RuntimeError('Programming/Done-bit verification failed; inspect program.log')
    return result


def capture_uart(config,out):
    if not config.get('uart_port'): return dict(status='NOT_REQUESTED',identity_protocol='none')
    import serial
    deadline=time.monotonic()+config['uart_seconds']; data=bytearray()
    with serial.Serial(config['uart_port'],config['uart_baud'],timeout=.1) as uart:
        while time.monotonic()<deadline and len(data)<256*1024:
            data.extend(uart.read(min(4096,256*1024-len(data))))
    (out/'uart_raw.bin').write_bytes(data)
    return dict(status='CAPTURED',bytes=len(data),sha256=sha(out/'uart_raw.bin'),identity_protocol='none')


def camera(config,out):
    target=display_target(config)
    run_id=uuid.uuid4().hex
    STOP.unlink(missing_ok=True)
    pythonw=Path(sys.executable).with_name('pythonw.exe')
    executable=str(pythonw) if pythonw.is_file() else sys.executable
    cmd=[executable,str(HOST/'desktop_hdmi_camera.py'),'--fullscreen-secondary',
         '--camera-index',str(config['camera_index']),'--fps',str(config['camera_fps']),
         '--monitor-name',config['monitor_name'],'--run-id',run_id]
    if config.get('display'): cmd+=['--display',config['display']]
    with (out/'camera.log').open('w',encoding='utf-8') as log:
        child=subprocess.Popen(cmd,stdout=log,stderr=subprocess.STDOUT,creationflags=subprocess.CREATE_NO_WINDOW)
    first=None;deadline=time.monotonic()+30
    while time.monotonic()<deadline:
        if child.poll() is not None: raise RuntimeError('Camera exited; inspect camera.log/status JSON')
        try: s=json.loads(STATUS.read_text())
        except (OSError,ValueError): s={}
        if s.get('run_id')==run_id and s.get('state')=='RUNNING':
            if first is None: first=s
            elif s['frames']>first['frames'] and s.get('measured_fps',0)>=config['camera_fps']*.75:
                if s['capture_size']!=[1920,1080] or s['capture_fourcc']!='MJPG':
                    raise RuntimeError('Unexpected camera format')
                display_target(config)  # Recheck actual signal after startup.
                write(out/'camera_verified.json',s)
                return dict(status='PASS',pid=child.pid,measured_fps=s['measured_fps'],
                            capture_size=s['capture_size'],target=target,frames_advancing=True)
        time.sleep(.5)
    STOP.write_text('camera startup verification timeout\n')
    raise RuntimeError('Camera source did not meet configured FPS/format checks')


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--config',type=Path,default=HOST/'config.local.json')
    modes=ap.add_mutually_exclusive_group()
    for name in ('probe','camera-only','program-only','stop-camera'): modes.add_argument('--'+name,action='store_true')
    args=ap.parse_args()
    if args.stop_camera: stop_camera();print('Camera stopped.');return 0
    config=json.loads((HOST/'config.example.json').read_text(encoding='utf-8-sig'))
    if args.config.is_file(): config.update(json.loads(args.config.read_text(encoding='utf-8-sig')))
    for key,low,high in [('programmer_port',1,65535),('device_index',0,15),('cable_index',0,15),
                         ('camera_index',0,32),('camera_fps',1,60),('uart_seconds',1,15),
                         ('uart_baud',1200,3000000),('wait_seconds',1,900)]:
        if type(config[key]) is not int or not low<=config[key]<=high: raise ValueError('Invalid config '+key)
    if config.get('uart_port') and not re.fullmatch(r'COM\d+',config['uart_port'],re.I):
        raise ValueError('uart_port must be COM number or null')
    bit, summary=check_release()
    if args.probe:
        print(json.dumps(dict(status='FROZEN_FILES_PASS',bit_sha256=sha(bit),displays=query(),
                              programmer_exists=Path(config['programmer']).is_file(),
                              modules={m:importlib.util.find_spec(m) is not None for m in ('cv2','numpy','serial')})))
        return 0
    if not args.program_only:
        display_target(config)
        for module in ('cv2','numpy'):
            if importlib.util.find_spec(module) is None: raise RuntimeError('Install host/requirements.txt first')
    if config.get('uart_port') and importlib.util.find_spec('serial') is None:
        raise RuntimeError('Install pyserial for the requested UART capture')
    out=ROOT/'runs'/dt.datetime.now().strftime('%Y%m%d_%H%M%S');out.mkdir(parents=True)
    record=dict(firmware_id='D7500003',bit_sha256=sha(bit),started=dt.datetime.now().astimezone().isoformat(),
                transport='LOCAL_NO_SSH',physical_hdmi_screen='REQUIRES_HUMAN_OBSERVATION',functional_acceptance=False)
    lease=None
    try:
        print('Waiting for shared board lease...',flush=True)
        lease=acquire(config)
        stop_camera()
        if not args.camera_only:
            print('Programming frozen D7500003...',flush=True)
            record['program']=program(config,bit,out)
            record['uart']=capture_uart(config,out)
        else: record['program']={'status':'SKIPPED_CAMERA_ONLY'}
        if not args.program_only:
            print('Starting native 1080p camera on secondary HDMI...',flush=True)
            record['camera']=camera(config,out)
        record['status']='PASS'
    except Exception as exc: record.update(status='FAIL',error=repr(exc))
    finally:
        if lease:
            path,token=lease
            try:
                if json.loads(path.read_text())['token']!=token: raise RuntimeError('Not lease owner')
                path.unlink();record['lease_release']='RELEASED'
            except Exception as exc: record.update(status='FAIL',lease_error=repr(exc))
        record['ended']=dt.datetime.now().astimezone().isoformat();write(out/'RESULT.json',record)
        print(json.dumps(dict(status=record['status'],evidence=str(out/'RESULT.json'),error=record.get('error'))))
    return 0 if record['status']=='PASS' else 1


if __name__=='__main__': raise SystemExit(main())
