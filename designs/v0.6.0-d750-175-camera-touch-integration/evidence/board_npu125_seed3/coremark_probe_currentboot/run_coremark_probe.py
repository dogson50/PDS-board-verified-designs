from pathlib import Path
import serial,time,json,hashlib,msvcrt,sys,re
ROOT=Path(__file__).resolve().parent; sys.path.insert(0,str(ROOT))
import uart_download as hw, ddr_boot as host
LOCK=Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock')
def recv(port,marker,seconds):
 data=bytearray(); end=time.monotonic()+seconds
 while time.monotonic()<end:
  data.extend(port.read(port.in_waiting or 1))
  if marker in data or b'BOOT_TRAP' in data or b'ERROR!' in data: break
 return bytes(data)
def load_boot(port):
 hw.transact(port,hw.frame(hw.CMD_PING),'PING',before_attempt=hw.arm_loader_entry); time.sleep(.02); hw.transact(port,hw.frame(hw.CMD_HALT),'HALT')
 blob=(ROOT/'boot_current.bin').read_bytes()
 for off in range(0,len(blob),1024): hw.transact(port,hw.frame(hw.CMD_WRITE,0x2000+off,blob[off:off+1024]),'WRITE',timeout=3)
 hw.transact(port,hw.frame(hw.CMD_RUN),'RUN'); return recv(port,b'XINGSHU_BOOT_V1 READY',10)
def load_ddr(port,image):
 host.parse_image(image); host.transact(port,host.frame(1,payload=image[:32]));
 for off in range(0,len(image)-32,1024): host.transact(port,host.frame(2,off,image[32+off:32+off+1024]))
 host.transact(port,host.frame(3,len(image)-32),timeout=60,retries=1)
result={'volatile_only':True,'flash_written':False,'sd_modified':False,'status':'PENDING','image_sha256':hashlib.sha256((ROOT/'COREMARK.XBI').read_bytes()).hexdigest()}; data=b''
try:
 with LOCK.open('r+b') as lock:
  lock.seek(0); msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1); result['shared_lock_acquired']=True
  try:
   with serial.Serial('COM7',921600,timeout=.02,write_timeout=5) as port:
    port.dtr=False;port.rts=False; result['uart_port']='COM7'; port.reset_input_buffer(); boot=load_boot(port); result['boot_ready']=b'XINGSHU_BOOT_V1 READY' in boot
    if result['boot_ready']:
     image=(ROOT/'COREMARK.XBI').read_bytes(); load_ddr(port,image); data=recv(port,b'CM_DONE\r\n',120); result['cm_done']=b'CM_DONE\r\n' in data; result['status']='COREMARK_PASS' if result['cm_done'] else 'COREMARK_NO_DONE'
  finally:
   lock.seek(0); msvcrt.locking(lock.fileno(),msvcrt.LK_UNLCK,1); result['shared_lock_released']=True
except Exception as e: result['status']='ERROR';result['error']=repr(e)
(ROOT/'coremark.uart').write_bytes(data); result['uart_bytes']=len(data); result['uart_tail']=data[-1000:].decode('utf-8','replace'); (ROOT/'RESULT.json').write_text(json.dumps(result,indent=2),encoding='utf-8'); print(json.dumps(result))
