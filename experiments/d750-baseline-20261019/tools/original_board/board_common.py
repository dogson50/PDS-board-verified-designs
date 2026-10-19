from pathlib import Path
import serial,time
import uart_download as hw
def open_uart():
    p=serial.Serial(port=None,baudrate=921600,timeout=.02,write_timeout=5)
    p.dtr=False;p.rts=False;p.port='COM7';return p
def receive(p,marker,seconds,path):
    data=bytearray();end=time.monotonic()+seconds
    while time.monotonic()<end:
        data.extend(p.read(p.in_waiting or 1))
        if marker in data or b'BOOT_TRAP' in data or b'DDR_STRESS_FAIL' in data:break
    path.write_bytes(data)
    assert marker in data,repr(data[-1600:])
    return bytes(data)
def raw_load(p,blob):
    assert 0<len(blob)<=0xe000
    hw.transact(p,hw.frame(hw.CMD_PING),'PING',before_attempt=hw.arm_loader_entry);time.sleep(.02)
    hw.transact(p,hw.frame(hw.CMD_HALT),'HALT')
    for off in range(0,len(blob),1024):hw.transact(p,hw.frame(hw.CMD_WRITE,0x2000+off,blob[off:off+1024]),'WRITE',timeout=3)
    begin=time.perf_counter_ns();hw.transact(p,hw.frame(hw.CMD_RUN),'RUN');return begin
