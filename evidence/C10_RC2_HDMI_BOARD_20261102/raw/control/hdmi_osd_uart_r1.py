"""Prepare/run a firmware-only HDMI boundary probe on the retained RC2 bitstream."""
from datetime import datetime
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import time

FIRMWARE_HEX = '17e10000130101f0731040309302800073b00230970200009382820373905230970200009382c248170300001303434863f8620023a00200938242006ff05fff97000000e78000146f00000037010100130101f097000000e780800c6ff0dffe8346050063860602370700103706001013074700130515008327070093f71700e38c07fe2320d60083460500e39406fe6780000037070010b72500009306c0019385053db7080010130747001308c0ffb357d50093f7f700b387f50003c607008327070093f71700e38c07fe23a0c8009386c6ffe39e06fd67800000130101ff2324810013040500372500001305453e2326110097000000e780c0f61305040097000000e78040f9372500001305c53f97000000e78000f56f000000130101ff232611002324810023229100f324203473241034372500001305054097000000e78040f21385040097000000e780c0f4372500001305c54197000000e78080f01305040097000000e78000f3372500001305c53f97000000e780c0ee6f00000037250000130101fe13054542232e1100232c8100232a91002328210197000000e78040ec373700108324070037250000b73700101305c54303a9c77297000000e78040ea1385040097000000e780c0ec372400001305c43f97000000e78080e8b7373150938747706390f4123737001083270770232631011307077093f75700639c071093051000375644482320b700b7360010130616d323a2c67037370010b73800103738001037350010b735001037360010930680002324d7709388c8701308087113054571930e802593858571130ec01c1306c6711303800023a0f800138787022320e8001387470b2320e500b386fe403307fe4023a0d5002320e60093871700e39c67fc0f00f00f3737001013070770930720002320f700f32500b0b7340010b7564448b739001037d6dc0193848472938616d39389c97213091900130606656f00c0018327070093f74700639a0704f32700b0b387b740636af60483a70400e392d7fe83a70900e39e27fdb737001003a70770630207041305500097000000e780c0dd130510002326310197000000e780c0dc1305200097000000e78000dc1305300097000000e78040db1305400097000000e78080da372500001305454597000000e780c0d103a5040097000000e78040d4372500001305054797000000e78000d003a5090097000000e78080d2372500001305854797000000e78040ce1305000097000000e780c0d0372500001305054897000000e78080ccb737001003a5070b97000000e780c0ce1305c43f97000000e780c0ca372500001305854897000000e780c0c96f00000030313233343536373839616263646566000000005243325f48444d495f4f53445f4641494c20636f64653d000d0a00005243325f48444d495f4f53445f545241502063617573653d000000002070633d000000005243325f48444d495f4f53445f424547494e0d0a000000005243325f48444d495f4f53445f454e44504f494e543d00005243325f48444d495f4f53445f434f4d4d49545445442069643d00002067656e3d00000020737461743d000020766964656f3d005243325f48444d495f4f53445f4558504543545f475245454e5f4652414d450d0a00'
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
