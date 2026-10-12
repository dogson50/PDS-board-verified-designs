from pathlib import Path
import sys,json,time,struct,zlib,hashlib,traceback,serial
import uart_download as hw,ddr_boot as host,program_capture
sys.path.insert(0,'E:/PDS_CPU/handoff_20261009/work/soc200_optimization/soc_expansion_20261011')
import board_access_guard
p=Path(__file__).parent
images=[('APP.XBI',b'DDR_APP_PASS'),('L2_MAINT_DIAG.XBI',b'L2_DIAG_PASS'),('RELIABILITY.XBI',b'CACHE_RELIABILITY_PASS'),('CACHE.XBI',b'CACHE_BENCH_PASS'),('BENEFIT.XBI',b'L2_BENEFIT_PASS')]
def receive(port,marker,timeout,out):
 data=bytearray();end=time.monotonic()+timeout
 while time.monotonic()<end:
  data.extend(port.read(port.in_waiting or 1))
  if marker in data:break
  if b'BOOT_TRAP' in data or b'_FAIL' in data:break
 out.write_bytes(data);print(data.decode(errors='replace'),flush=True)
 assert marker in data,'missing '+repr(marker)+' '+repr(data[-500:])
 return bytes(data)
def restore(port,out):
 hw.transact(port,hw.frame(hw.CMD_PING),'PING',before_attempt=hw.arm_loader_entry);time.sleep(.02)
 hw.transact(port,hw.frame(hw.CMD_HALT),'HALT');boot=(p/'boot_exact.bin').read_bytes()
 for off in range(0,len(boot),1024):hw.transact(port,hw.frame(hw.CMD_WRITE,0x2000+off,boot[off:off+1024]),'WRITE_BOOT',timeout=3)
 hw.transact(port,hw.frame(hw.CMD_RUN),'RUN_BOOT');receive(port,b'XINGSHU_BOOT_V1 READY',10,out)
def run(rep):
 d=p/('repeat_'+str(rep));d.mkdir(exist_ok=False);records=[]
 with board_access_guard.exclusive():
  port=serial.Serial(port=None,baudrate=921600,timeout=.02,write_timeout=5);port.dtr=False;port.rts=False;port.port='COM7'
  with port:
   def reply(label,packet,ack=True,timeout=10):
    port.write(packet);port.flush();end=time.monotonic()+timeout;data=bytearray()
    while time.monotonic()<end:
     v=port.read(1);data.extend(v)
     if v in [b'\x79',b'\x1f']:break
    ok=data[-1:]==(b'\x79' if ack else b'\x1f');records.append(dict(label=label,passed=ok,response_hex=data.hex()));(d/'transactions.json').write_text(json.dumps(records,indent=2));assert ok,label+' '+data.hex()
   for filename,marker in images:
    label=filename.split('.')[0];print('START',rep,label,flush=True);restore(port,d/(label+'_boot.uart'));image=(p/'firmware'/filename).read_bytes();meta=host.parse_image(image)
    if rep==0 and filename=='APP.XBI':
     bad=bytearray(image[:32]);bad[28]^=1;reply('bad_header_crc',host.frame(1,payload=bad),False)
     bad=bytearray(image[:32]);struct.pack_into('<I',bad,8,0x80000000);struct.pack_into('<I',bad,28,zlib.crc32(bad[:28]));reply('unsafe_address',host.frame(1,payload=bad),False)
     reply('begin_negative',host.frame(1,payload=image[:32]));reply('truncated_exec',host.frame(3),False)
     reply('out_of_order',host.frame(2,1024,image[32:1056]),False)
     first=host.frame(2,0,image[32:1056]);reply('bad_packet_crc',first[:-1]+bytes([first[-1]^1]),False)
     damaged=bytearray(image[32:]);damaged[0]^=1
     for off in range(0,len(damaged),1024):reply('damaged_'+str(off),host.frame(2,off,damaged[off:off+1024]))
     reply('whole_image_crc',host.frame(3,len(damaged)),False,60)
    reply(label+'_begin',host.frame(1,payload=image[:32]))
    for off in range(0,len(image)-32,1024):
     packet=host.frame(2,off,image[32+off:32+off+1024]);reply(label+'_data_'+str(off),packet)
     if off==0:reply(label+'_duplicate_first',packet)
    reply(label+'_exec',host.frame(3,len(image)-32),True,60);data=receive(port,marker,60,d/(label+'.uart'))
    (d/(label+'.json')).write_text(json.dumps(dict(passed=True,image_sha256=hashlib.sha256(image).hexdigest(),metadata=meta,marker=marker.decode()),indent=2))
   (d/'RESULT.json').write_text(json.dumps(dict(passed=True,applications=len(images),transactions=len(records)),indent=2))
if __name__=='__main__':
 try:
  for rep in range(3):
   if rep:program_capture.run('program_'+str(rep))
   run(rep)
  (p/'SUITE_RESULT.json').write_text(json.dumps(dict(passed=True,repetitions=3,applications_per_repeat=5),indent=2));print('C09_NPU0_BOARD_SUITE_PASS',flush=True)
 except Exception as e:
  (p/'SUITE_RESULT.json').write_text(json.dumps(dict(passed=False,error=repr(e),traceback=traceback.format_exc()),indent=2));raise
