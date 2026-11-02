"""One explicitly authorized learned-weight prefix test; default is offline only."""
import argparse
import ast
from contextlib import ExitStack
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys
import time

import video_three_frame as video

ROOT = Path(__file__).resolve().parent
RUNTIME = Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102')
NATIVE = Path('C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.2.0-r0-ethernet-camera-720p/tools/native_winsock_wirepaced_v2_sender.exe')
LINK = Path('C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.6.0-d750-175-camera-touch-integration/host/board_link_v06.py')


def require(value, message):
    if not value:
        raise RuntimeError(message)


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def precheck():
    m = json.loads((ROOT/'PACKAGE.json').read_text('utf-8-sig'))
    require(m['status'] == 'PASS_OFFLINE_REFERENCE_AND_FIRMWARE_BUILD_NOT_CPU_OR_BOARD', 'Unqualified package')
    require(m['bitstream_sha256'] == video.BIT_SHA and m['real_weights_bytes'] == 5232, 'Wrong image/payload')
    for item in m['files']:
        p = ROOT/item['path']
        require(p.parent == ROOT and p.is_file() and sha(p) == item['sha256'], 'Package changed: '+item['path'])
        if p.suffix == '.py':
            ast.parse(p.read_text('utf-8-sig'))
    require(m['input_contract'] == video.input_contract()[0], 'Input changed')
    return m


def run(args):
    require(args.authorize_prefix, 'Explicit one prefix board session authorization required')
    require(args.output is not None and not args.output.exists(), 'Fresh output directory required')
    m = precheck()
    for name, digest in m['qualified_runtime'].items():
        require(sha(RUNTIME/name) == digest, 'Qualified runtime changed: '+name)
    require(sha(NATIVE) == m['native_sender_sha256'] and sha(LINK) == m['board_link_sha256'], 'Sender/NIC guard changed')
    decoder = video.decoder()
    out = args.output
    out.mkdir(parents=True)
    row = dict(status='STARTED', bitstream_sha256=video.BIT_SHA,
               firmware_sha256=m['firmware_sha256'], shared_lock_acquired=False,
               shared_lock_released=False, board_programmed=False, submitted_frames=0,
               automatic_retry=False, automatic_rollback=False, flash_written=False, sd_written=False,
               actual_clock_source='Frozen same-image CPU125MHz/NPU50MHz; recorded mcycle and NPU cycle counters,not new absolute oscillator metrology',
               golden_comparisons=[])
    capture, pending, control = bytearray(), bytearray(), bytearray()
    child = sender_stdout = sender_stderr = None

    def stop_sender():
        if child is not None and child.poll() is None:
            child.terminate()
            child.wait(timeout=5)
        for stream in [sender_stdout, sender_stderr]:
            if stream is not None:
                stream.close()

    try:
        # Resolve slow Windows network-provider queries before touching the board.
        link=load('prefix_link',LINK)
        row['link']=link.require_board_link('169.254.188.46','169.254.82.2','A4-0C-66-16-EE-E1')
        hand = load('prefix_handoff', RUNTIME/'board_handoff.py')
        guard, uart, programmer = hand.load_runtime()
        import serial
        from serial.tools import list_ports
        startup = load('prefix_startup', ROOT/'video_diag_board_run.py')
        with guard.exclusive(), ExitStack() as session:
            row['shared_lock_acquired'] = True
            session.callback(stop_sender)
            peers = subprocess.run(['powershell','-NoProfile','-NonInteractive','-Command',
                "Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'cdt_js|cdt_cfg_shell|openocd|native_winsock|putty|teraterm'} | Select-Object ProcessId,Name,CommandLine | ConvertTo-Json"],
                capture_output=True,text=True,timeout=20,creationflags=subprocess.CREATE_NO_WINDOW)
            (out/'peers.stdout').write_text(peers.stdout,'utf-8')
            require(peers.returncode == 0 and not peers.stdout.strip(), 'Active board client; stop before programming')
            hand.idle_service()
            ports = [p for p in list_ports.comports() if p.device=='COM7' and p.vid==0x10c4 and p.pid==0xea60 and p.serial_number=='0001']
            require(len(ports)==1, 'COM7 identity changed')
            port = serial.Serial(port=None,baudrate=921600,timeout=.03,write_timeout=3,
                bytesize=8,parity='N',stopbits=1,xonxoff=False,rtscts=False,dsrdtr=False)
            port.port,port.dtr,port.rts = 'COM7',False,False
            with port:
                programmer.volatile_program(ROOT/'rc2_video_diag.sbit',args.pds_bin,out,row)
                row['download'] = uart.download_image(port,(ROOT/'npu_prefix.bin').read_bytes(),address=0x2000,chunk=256)

                def receive(marker, budget=10):
                    deadline = time.monotonic()+budget
                    while True:
                        i = pending.find(marker)
                        if i >= 0:
                            data = bytes(pending[:i+len(marker)])
                            del pending[:i+len(marker)]
                            require(b'TRAP' not in data and b'DIAG_FAIL' not in data, 'Firmware trap/numerical/protocol failure')
                            control.extend(data)
                            return data
                        require(b'TRAP' not in pending and b'DIAG_FAIL' not in pending, 'Firmware trap/numerical/protocol failure')
                        require(time.monotonic()<deadline, 'UART timeout: '+repr(marker))
                        block = port.read(port.in_waiting or 1)
                        capture.extend(block)
                        pending.extend(block)

                def binary(count):
                    data = bytearray(pending[:count])
                    del pending[:len(data)]
                    deadline=time.monotonic()+90
                    while len(data)<count:
                        require(time.monotonic()<deadline, 'Exact output UART timeout')
                        block=port.read(min(4096,count-len(data)))
                        capture.extend(block)
                        data.extend(block)
                    return bytes(data)

                receive(b'NP0_READY send_one_frame_then_g\r\n',30)
                records=decoder.parse(control.decode('ascii'))
                require(set(records)=={0}, 'Missing baseline')
                index=0

                def snapshot():
                    nonlocal index
                    port.write(b's')
                    receive(b'VDG_END\r\n')
                    index+=1
                    records=decoder.parse(control.decode('ascii'))
                    require(set(records)==set(range(index+1)), 'Snapshot generation incomplete')
                    return records[index]

                before=records[0]
                deadline=time.monotonic()+20
                while not startup.ready_state(before):
                    require(time.monotonic()<deadline, 'PHY/HDMI startup failed; no input sent')
                    time.sleep(.2)
                    before=snapshot()
                require(all(before['words'][a]==0 for a in [0xa0c,0xa18,0xa40,0xb0c,0xb10,0xb14]), 'Not a fresh video baseline')
                command=[str(NATIVE),'--target-ip','169.254.82.2','--target-port','5000',
                    '--bind-ip','169.254.188.46','--width','1280','--height','720','--fps','10',
                    '--frames','1','--payload-size','1400','--send-buffer-bytes','262144',
                    '--packet-gap-us','0','--packet-period-us','20','--wait-mode','high-res',
                    '--stdin-rgb565','--frame-idle-us','1000','--frame-timing-log',str(out/'sender_timing.csv')]
                row['sender_command']=command
                sender_stdout=(out/'sender.stdout').open('wb')
                sender_stderr=(out/'sender.stderr').open('wb')
                child=subprocess.Popen(command,stdin=subprocess.PIPE,stdout=sender_stdout,stderr=sender_stderr,
                                       creationflags=subprocess.CREATE_NO_WINDOW)
                child.communicate(video.frame565(0),timeout=5)
                row['submitted_frames']=1
                require(child.returncode==0, 'Sender failed; do not start NPU')
                sender_stdout.close()
                sender_stderr.close()
                require(re.search(r'DONE frames=1\b.*datagrams=1317\b',(out/'sender.stdout').read_text()), 'Wrong submitted frame count')
                deadline=time.monotonic()+3
                while True:
                    after=snapshot()
                    chain=decoder.compare(before,after)
                    require(not chain['fault_deltas'], 'Video failure; no NPU start: '+str(chain['fault_deltas']))
                    if chain['complete_counter_chain'] and after['words'][0xc1c]==1 and not after['words'][0xb38]&4:
                        row['input_chain']=video.committed_frame(before,after,0,0,1)
                        break
                    require(time.monotonic()<deadline,'No clean input commit; no NPU start')
                port.write(b'g')
                row['npu_start_requested']=True
                for golden in m['golden']:
                    op=golden['op']
                    header=('NP0_BINARY_BEGIN op=%08x bytes=%08x\r\n'%(op,golden['bytes'])).encode()
                    receive(header,120)
                    actual=binary(golden['bytes'])
                    (out/('op%d_actual.bin'%op)).write_bytes(actual)
                    expected=(ROOT/('op%d_act.bin'%op)).read_bytes()
                    first=next((i for i,(a,b) in enumerate(zip(actual,expected)) if a!=b),len(expected))
                    comparison=dict(op=op,bytes=len(actual),first_bad=first,
                                    matches=sum(a==b for a,b in zip(actual,expected)),
                                    actual_sha256=hashlib.sha256(actual).hexdigest(),expected_sha256=golden['sha256'])
                    row['golden_comparisons'].append(comparison)
                    require(actual==expected,'Exact CPU output mismatch op%d byte%d'%(op,first))
                    receive(b'\r\nNP0_BINARY_END\r\n')
                receive(b'NP0_PASS ops=2 full74=0 sd=0 face=0\r\n')
                text=control.decode('ascii')
                done=re.findall(r'NP0_DONE cycles=([0-9a-f]{8}) cpu_cycles=([0-9a-f]{8}) p0=([0-9a-f]{8}) p1=([0-9a-f]{8}) peak=([0-9a-f]{8}) source_base=([0-9a-f]{8}) source_id=([0-9a-f]{8})',text)
                require(len(done)==1, 'Missing actual execution counters')
                counters=[int(n,16) for n in done[0]]
                require(counters[2:]==[44236800,117964800,256,0,1], 'Wrong actual products/source')
                require('mode=poll_claim_no_mie' in text,'Missing SoC IRQ arrival/claim evidence')
                row['compute']=dict(npu_cycles=counters[0],cpu_cycles=counters[1],p0_macs=counters[2],p1_macs=counters[3],
                                    seconds_at_configured_50MHz=counters[0]/50000000,
                                    irq='Real endpoint and SoC pending observed/cleared/EOI; MIE disabled,no ISR reentry qualification')
                final_records=decoder.parse(text)
                final=final_records[max(final_records)]
                require(not decoder.compare(after,final)['fault_deltas'], 'Video/AXI error during NPU/HDMI contention')
                row['status']='PASS_REAL_CPU_NPU_PREFIX_OP0_OP1_EXACT_OUTPUT_NOT_FULL74_SD_OR_FACE'
        row['shared_lock_released']=True
    except Exception as exc:
        row.update(status='FAIL_STOP_NO_RETRY',error=type(exc).__name__+': '+str(exc))
    finally:
        if row['shared_lock_acquired']:
            row['shared_lock_released']=True
        (out/'combined.uart').write_bytes(capture)
        (out/'control.uart').write_bytes(control)
        row['files']=[dict(path=p.name,bytes=p.stat().st_size,sha256=sha(p)) for p in sorted(out.iterdir()) if p.is_file()]
        (out/'RESULT.json').write_text(json.dumps(row,indent=2)+'\n','utf-8')
        print(json.dumps(row,indent=2),flush=True)
    return 0 if row['status'].startswith('PASS_') else 1


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('action',choices=['precheck','run'],default='precheck',nargs='?')
    p.add_argument('--authorize-prefix',action='store_true')
    p.add_argument('--output',type=Path)
    p.add_argument('--pds-bin',type=Path,default=Path('D:/pango/PDS_2025.2-ads/bin'))
    args=p.parse_args()
    if args.action=='precheck':
        m=precheck()
        print('PASS_OFFLINE_NO_DEVICE_ACCESS',m['firmware_bytes'])
        return 0
    return run(args)


if __name__=='__main__':
    try:
        raise SystemExit(main())
    except Exception as error:
        print('STOP:',error,file=sys.stderr)
        raise SystemExit(1)
