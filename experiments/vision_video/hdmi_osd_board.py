"""Prepare/run a firmware-only HDMI boundary probe on the retained RC2 bitstream."""
from datetime import datetime
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import time

FIRMWARE_HEX = ''
FIRMWARE_SHA = '3c78818fe7c115e947222bca34036b7d09b1035832c977009d06af12942b7f1f'
BIT_SHA = 'fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d'


def prepare():
    base = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/hdmi_osd_diagnostic_r1')
    result = json.loads((base/'RESULT.json').read_text())
    assert result['status'] == 'PASS_UNCHANGED_RC2_MMIO_CDC_RASTER_OSD_DIAGNOSTIC_PIXELS'
    image = (base/'diagnostic.bin').read_bytes()
    assert hashlib.sha256(image).hexdigest() == result['firmware']['sha256'] == FIRMWARE_SHA
    target = base/'board_remote.py'
    assert not target.exists(), 'Preserve prior generated action'
    source = Path(__file__).read_text().replace("FIRMWARE_HEX = ''", 'FIRMWARE_HEX = '+repr(image.hex()), 1)
    target.write_text(source, encoding='utf-8')
    print(target)


def remote():
    import serial
    from serial.tools import list_ports
    package = Path('C:/Users/xj_desktop/c10_rc2_first_board_20261102')
    sys.path.insert(0, str(package/'tools'))
    import board_access_guard as guard
    import uart_download as uart
    out = Path('C:/Users/xj_desktop/rc2_hdmi_osd_20261102_r1')
    out.mkdir(exist_ok=False)
    image = bytes.fromhex(FIRMWARE_HEX)
    assert hashlib.sha256(image).hexdigest() == FIRMWARE_SHA
    (out/'diagnostic.bin').write_bytes(image)
    row = dict(status='STARTED',at=datetime.now().astimezone().isoformat(),
               firmware_sha256=FIRMWARE_SHA,bitstream_sha256=BIT_SHA,
               fpga_reconfigured=False,fpga_reset=False,cpu_uart_loader_halt_run=False,
               flash_written=False,sd_written=False,shared_lock_acquired=False,
               shared_lock_released=False,physical_picture='NOT_YET_CONFIRMED')
    try:
        prior = json.loads(Path('C:/Users/xj_desktop/rc2_smoke_20261102_morning_r1/RESULT.json').read_text())
        assert prior['bit_sha256']==BIT_SHA and prior['done_bit_1'] and prior['status'].startswith('PASS_')
        with guard.exclusive():
            row['shared_lock_acquired']=True
            peers = subprocess.run(['powershell','-NoProfile','-NonInteractive','-Command',
                "Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'cdt_js|cdt_cfg_shell|openocd|native_winsock|putty|teraterm'} | Select-Object ProcessId,Name,CommandLine | ConvertTo-Json"],
                capture_output=True,text=True,timeout=20,creationflags=subprocess.CREATE_NO_WINDOW)
            assert peers.returncode==0 and not peers.stdout.strip(), 'Other board client: '+peers.stdout+peers.stderr
            ports=[p for p in list_ports.comports() if p.device=='COM7' and p.vid==0x10c4 and p.pid==0xea60 and p.serial_number=='0001']
            assert len(ports)==1, 'COM7 identity mismatch'
            original=uart.transact
            def single_attempt(*args,**kwargs):
                kwargs['retries']=1
                return original(*args,**kwargs)
            uart.transact=single_attempt
            port=serial.Serial(port=None,baudrate=921600,timeout=.05,write_timeout=2,
                               bytesize=8,parity='N',stopbits=1,xonxoff=False,rtscts=False,dsrdtr=False)
            port.port='COM7';port.dtr=False;port.rts=False
            capture=bytearray()
            with port:
                row['download']=uart.download_image(port,image,address=0x2000,chunk=256)
                row['cpu_uart_loader_halt_run']=True
                deadline=time.monotonic()+10
                while time.monotonic()<deadline:
                    capture.extend(port.read(port.in_waiting or 1))
                    if any(mark in capture for mark in [b'RC2_HDMI_OSD_EXPECT_GREEN_FRAME\r\n',b'RC2_HDMI_OSD_FAIL',b'RC2_HDMI_OSD_TRAP']):break
            (out/'diagnostic.uart').write_bytes(capture)
            text=capture.decode('ascii',errors='replace')
            print(text,flush=True)
            row['uart']=text
            assert b'RC2_HDMI_OSD_ENDPOINT=50313704\r\n' in capture,'Actual endpoint ID missing'
            assert b'RC2_HDMI_OSD_COMMITTED id=48444d31 gen=00000001 stat=00000000 video=00000001\r\n' in capture,'Pixel-domain commit/ACK missing or unexpected video state'
            assert b'RC2_HDMI_OSD_EXPECT_GREEN_FRAME\r\n' in capture,'Completion marker missing'
            assert b'FAIL' not in capture and b'TRAP' not in capture,'Firmware error'
            row['status']='PASS_REAL_CPU_MMIO_PIXEL_FRAME_COMMIT_ACK_ONLY_PICTURE_PENDING'
        row['shared_lock_released']=True
    except Exception as exc:
        row.update(status='FAIL_STOP_NO_RETRY',error=type(exc).__name__+': '+str(exc))
    finally:
        if row['shared_lock_acquired']:row['shared_lock_released']=True
        row['ended_at']=datetime.now().astimezone().isoformat()
        row['files']=[dict(path=p.name,bytes=p.stat().st_size,sha256=hashlib.sha256(p.read_bytes()).hexdigest())
                      for p in sorted(out.iterdir()) if p.is_file()]
        (out/'RESULT.json').write_text(json.dumps(row,indent=2)+'\n',encoding='utf-8')
        print(json.dumps(row,indent=2),flush=True)
    raise SystemExit(0 if row['status'].startswith('PASS_') else 1)


if __name__=='__main__':
    if sys.argv[1:]==['prepare']:prepare()
    else:remote()
