"""Default is offline precheck. Actual volatile diagnostic run requires an explicit flag."""
import argparse
import ast
from datetime import datetime
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT=Path(__file__).resolve().parent
RUNTIME=Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102')
NATIVE=Path('C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.2.0-r0-ethernet-camera-720p/tools/native_winsock_wirepaced_v2_sender.exe')
EXE_SHA='e906ecf11ad2c30fc20ccca411efee33f75605c9d87b0398f3ad48feb84b6ff7'
LINK=Path('C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.6.0-d750-175-camera-touch-integration/host/board_link_v06.py')


def require(value,message):
    if not value:raise RuntimeError(message)


def sha(path):return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read(path):return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def write(path,value):Path(path).write_text(json.dumps(value,indent=2)+'\n',encoding='utf-8')


def load(name,path):
    spec=importlib.util.spec_from_file_location(name,path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    return module


def ready_state(record):
    words=record['words'];phy=words[0xa60];delays=words[0xa64]
    require(not phy&0x20,'PHY MDIO reported an error before stimulus')
    require(not words[0xc20]&0x20,'HDMI initialization failed before stimulus')
    # status_low={00,mdio_error,rx_delay_ok,tx_delay_ok,link_up,phy_found,init_done}
    return (phy&0x1f==0x1f and delays&(1<<24)!=0 and delays&8!=0 and
            words[0xc20]&0x10!=0)


def geometry_ok(delta,record,before):
    # CAM0 carries a host frame ID. RFIFO_VIDEO independently numbers clean
    # commits from one; it does not transport that CAM0 header into descriptors.
    # This runner requires a fresh reset and exactly one frame, so both identities
    # can be checked independently instead of incorrectly equating them.
    return (delta['a00.parser_packets']==1317 and delta['a00.parser_pixels']==921600 and
            delta['b00.w0_descriptors']==1440 and
            before['words'][0xb0c]==0 and before['words'][0xb10]==0 and
            before['words'][0xa40]==0 and before['words'][0xc0c]==0 and
            before['words'][0xc20]&0x40==0 and
            record['words'][0xa4c]==0 and record['words'][0xb0c]==1 and
            record['words'][0xc1c]==1 and record['words'][0xc20]&0x40!=0)


def precheck():
    manifest=read(ROOT/'PACKAGE.json')
    require(manifest['status']=='PASS_OFFLINE_READY_REQUEST_CONFIGURATION','Package gates incomplete')
    for item in manifest['files']:
        p=ROOT/item['path']
        require(p.resolve().parent==ROOT.resolve(),'Unexpected package path')
        require(p.is_file() and sha(p)==item['sha256'],'Missing/changed file: '+str(p))
        if p.suffix=='.py':ast.parse(p.read_text(encoding='utf-8-sig'))
    require(manifest['cpu_hz']==125000000 and manifest['npu_hz']==50000000,'Wrong clocks')
    return manifest


def run(args):
    require(args.authorize_volatile,'Explicit new diagnostic SRAM configuration authorization required')
    require(args.output is not None and not args.output.exists(),'Fresh explicit output directory required')
    m=precheck()
    for relative,digest in m['qualified_runtime'].items():
        require(sha(RUNTIME/relative)==digest,'Qualified runtime changed: '+relative)
    require(sha(NATIVE)==EXE_SHA,'Native sender changed')
    require(sha(LINK)==m['board_link_sha256'],'Read-only NIC guard changed')
    hand=load('qualified_handoff',RUNTIME/'board_handoff.py')
    guard,uart,runner=hand.load_runtime()
    import serial
    from serial.tools import list_ports
    decoder=load('saved_diag_decode',ROOT/'video_diag_decode.py')
    link=load('saved_board_link',LINK)
    out=args.output;out.mkdir(parents=True)
    row=dict(status='STARTED',started=datetime.now().astimezone().isoformat(),
        bitstream_sha256=m['bitstream_sha256'],firmware_sha256=sha(ROOT/'video_diag.bin'),
        shared_lock_acquired=False,shared_lock_released=False,board_programmed=False,
        flash_written=False,sd_written=False,automatic_retry=False,automatic_rollback=False,
        visual_acceptance='NOT_OBSERVED',rollback='Frozen priorRC2 retained as file; never automatically programmed')
    capture=bytearray()
    try:
        with guard.exclusive():
            row['shared_lock_acquired']=True
            peers=subprocess.run(['powershell','-NoProfile','-NonInteractive','-Command',
                "Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'cdt_js|cdt_cfg_shell|openocd|native_winsock|putty|teraterm'} | Select-Object ProcessId,Name,CommandLine | ConvertTo-Json"],
                capture_output=True,text=True,timeout=20,creationflags=subprocess.CREATE_NO_WINDOW)
            require(peers.returncode==0 and not peers.stdout.strip(),'Other board client: '+peers.stdout+peers.stderr)
            hand.idle_service()
            ports=[p for p in list_ports.comports() if p.device=='COM7' and p.vid==0x10c4 and p.pid==0xea60 and p.serial_number=='0001']
            require(len(ports)==1,'COM7 identity changed')
            port=serial.Serial(port=None,baudrate=921600,timeout=.05,write_timeout=3,
                bytesize=8,parity='N',stopbits=1,xonxoff=False,rtscts=False,dsrdtr=False)
            port.port='COM7';port.dtr=False;port.rts=False
            with port:
                # Open exclusive COM first; an occupied port stops before configuration.
                runner.volatile_program(ROOT/'rc2_video_diag.sbit',args.pds_bin,out,row)
                row['download']=uart.download_image(port,(ROOT/'video_diag.bin').read_bytes(),address=0x2000,chunk=256)
                def receive(label,marker,budget):
                    data=bytearray();deadline=time.monotonic()+budget
                    try:
                        while time.monotonic()<deadline:
                            data.extend(port.read(port.in_waiting or 1))
                            require(b'TRAP' not in data and b'RC2_VIDEO_DIAG_FAIL' not in data,'Firmware trap/failure')
                            if marker in data:
                                capture.extend(data)
                                return data.decode('ascii')
                        raise RuntimeError('UART timeout: '+label)
                    finally:
                        (out/(label+'.uart')).write_bytes(data)
                receive('initial',b'VDG_READY send_s_or_once_d\r\n',15)
                records=decoder.parse(capture.decode('ascii'))
                require(set(records)=={0},'Missing initial complete snapshot')
                index=0;deadline=time.monotonic()+20
                while not ready_state(records[index]):
                    require(time.monotonic()<deadline,'PHY/HDMI startup timeout; no frame sent')
                    time.sleep(.25);port.write(b's')
                    receive('startup_'+str(index+1),b'VDG_END\r\n',5)
                    index+=1;records=decoder.parse(capture.decode('ascii'))
                    require(set(records)==set(range(index+1)),'Startup snapshot generation incomplete')
                row['ready_baseline_snapshot']=index
                row['link']=link.require_board_link('169.254.188.46','169.254.82.2','A4-0C-66-16-EE-E1')
                before=records[index]
                command=[str(NATIVE),'--target-ip','169.254.82.2','--target-port','5000',
                    '--bind-ip','169.254.188.46','--width','1280','--height','720','--fps','10',
                    '--frames','1','--payload-size','1400','--send-buffer-bytes','262144',
                    '--packet-gap-us','0','--packet-period-us','20','--wait-mode','high-res']
                row['sender_command']=command
                with (out/'sender.stdout').open('wb') as stdout,(out/'sender.stderr').open('wb') as stderr:
                    sender=subprocess.run(command,stdout=stdout,stderr=stderr,timeout=10,creationflags=subprocess.CREATE_NO_WINDOW)
                text=(out/'sender.stdout').read_text(errors='replace')
                require(sender.returncode==0 and re.search(r'DONE frames=1\b.*datagrams=1317\b',text) and 'source=colorbar' in text,'Incomplete/wrong single-frame stimulus')
                row['submitted_frames']=1
                time.sleep(.2);port.write(b's');receive('after_frame',b'VDG_END\r\n',10)
                time.sleep(.1);port.write(b's');receive('quiescent',b'VDG_END\r\n',10)
                records=decoder.parse(capture.decode('ascii'))
                require(set(records)==set(range(index+3)),'Snapshot generation/order incomplete')
                after,quiet=records[index+1],records[index+2]
                for address in [0xa18,0xb18,0xb1c,0xb20]:
                    require(after['words'][address]==quiet['words'][address],'Video writes still active; noDDR readback')
                require(quiet['words'][0xb38]&4==0,'W0 native still busy; noDDR readback')
                row['counter_chain']=decoder.compare(before,quiet)
                delta=row['counter_chain']['counter_delta']
                row['frame_geometry_counts']=geometry_ok(delta,quiet,before)
                # First DDR access since fresh FPGA reset, after input stops. Never repeat d.
                port.write(b'd');ddr=receive('cold_ddr',b'VDG_END\r\n',120)
                matches=re.findall(r'VDG_DDR BANK=([0-9a-f]{8}) MATCHES=([0-9a-f]{8}) FIRST_BAD=([0-9a-f]{8}) ACTUAL=([0-9a-f]{8}) EXPECTED=([0-9a-f]{8}) CRC=([0-9a-f]{8})',ddr)
                require(len(matches)==3 and 'VDG_DDR_END\r\n' in ddr,'Incomplete cold DDR scan')
                row['ddr']=[dict(zip(['bank','matches','first_bad','actual','expected','crc'],[int(v,16) for v in values])) for values in matches]
                committed_bank=(quiet['words'][0xb38]>>8)&255
                require(committed_bank<3,'Invalid W0 bank')
                selected=next(v for v in row['ddr'] if v['bank']==committed_bank)
                row['selected_bank']=committed_bank
                row['ddr_complete']=selected['matches']==921600 and selected['first_bad']==921600 and selected['crc']==int(m['expected_frame_crc32'],16)
                row['status']=('PASS_DATA_CHAIN_PENDING_VISIBLE_HDMI' if row['counter_chain']['complete_counter_chain'] and row['frame_geometry_counts'] and row['ddr_complete']
                               else 'FAIL_VIDEO_CHAIN_CAPTURED_NO_RETRY')
                (out/'combined.uart').write_bytes(capture)
        row['shared_lock_released']=True
    except Exception as exc:
        row.update(status='FAIL_STOP_NO_RETRY_NO_AUTOMATIC_ROLLBACK',error=type(exc).__name__+': '+str(exc))
    finally:
        (out/'combined.uart').write_bytes(capture)
        if row['shared_lock_acquired']:row['shared_lock_released']=True
        row['ended']=datetime.now().astimezone().isoformat()
        row['files']=[dict(path=p.name,bytes=p.stat().st_size,sha256=sha(p)) for p in sorted(out.iterdir()) if p.is_file()]
        write(out/'RESULT.json',row);print(json.dumps(row,indent=2),flush=True)
    return 0 if row['status'].startswith('PASS_DATA') else 1


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('action',choices=['precheck','run'],nargs='?',default='precheck')
    p.add_argument('--authorize-volatile',action='store_true')
    p.add_argument('--output',type=Path)
    p.add_argument('--pds-bin',type=Path,default=Path('D:/pango/PDS_2025.2-ads/bin'))
    args=p.parse_args()
    if args.action=='precheck':
        m=precheck();print('PASS_OFFLINE_PRECHECK_NO_BOARD_ACCESS',len(m['files']));return 0
    return run(args)


if __name__=='__main__':
    try:raise SystemExit(main())
    except Exception as exc:print('STOP:',exc,file=sys.stderr);raise SystemExit(1)
