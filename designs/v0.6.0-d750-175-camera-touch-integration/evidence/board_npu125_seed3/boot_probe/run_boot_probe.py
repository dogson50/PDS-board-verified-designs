from pathlib import Path
import serial, time, json, hashlib, msvcrt, sys
ROOT=Path(__file__).resolve().parent
sys.path.insert(0,str(ROOT))
import uart_download as hw
LOCK=Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock')
OUT=ROOT

def receive(port, marker, seconds):
    data=bytearray(); end=time.monotonic()+seconds
    while time.monotonic()<end:
        data.extend(port.read(port.in_waiting or 1))
        if marker in data or b'BOOT_TRAP' in data: break
    return bytes(data)

result={'volatile_only':True,'flash_written':False,'sd_modified':False,'status':'PENDING','boot_sha256':hashlib.sha256((ROOT/'boot_exact.bin').read_bytes()).hexdigest()}
data=b''
try:
    with LOCK.open('r+b') as lock:
        lock.seek(0); msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1); result['shared_lock_acquired']=True
        try:
            with serial.Serial('COM7',921600,timeout=.02,write_timeout=5) as port:
                port.dtr=False; port.rts=False; result['uart_port']='COM7'
                port.reset_input_buffer(); hw.transact(port,hw.frame(hw.CMD_PING),'PING',before_attempt=hw.arm_loader_entry)
                time.sleep(.02); hw.transact(port,hw.frame(hw.CMD_HALT),'HALT')
                blob=(ROOT/'boot_exact.bin').read_bytes()
                for off in range(0,len(blob),1024): hw.transact(port,hw.frame(hw.CMD_WRITE,0x2000+off,blob[off:off+1024]),'WRITE',timeout=3)
                hw.transact(port,hw.frame(hw.CMD_RUN),'RUN')
                data=receive(port,b'XINGSHU_BOOT_V1 READY',15)
                result['boot_ready']=b'XINGSHU_BOOT_V1 READY' in data
                result['ddr_app_pass']=b'DDR_APP_PASS' in data
                result['status']='BOOT_READY' if result['boot_ready'] else 'BOOT_NO_MARKER'
        finally:
            lock.seek(0); msvcrt.locking(lock.fileno(),msvcrt.LK_UNLCK,1); result['shared_lock_released']=True
except Exception as e:
    result['status']='ERROR'; result['error']=repr(e)
(ROOT/'boot_probe.uart').write_bytes(data); result['uart_bytes']=len(data); (ROOT/'RESULT.json').write_text(json.dumps(result,indent=2),encoding='utf-8'); print(json.dumps(result))
