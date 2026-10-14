"""Guarded r12 programming plus C09-identical 10,000-iteration board tests."""
from pathlib import Path
import hashlib,json,msvcrt,re,sys,time,traceback
import serial
from serial.tools import list_ports
import run_board_smoke as programming

ROOT=Path(__file__).resolve().parent
INPUT=ROOT/'coremark_inputs'
OUT=ROOT/'board_coremark'
sys.path.insert(0,str(INPUT))
import uart_download as hw
import ddr_boot as host
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()

def dump(path,value):path.write_text(json.dumps(value,indent=2),encoding='utf-8')

def receive(port,marker,seconds,path):
    data=bytearray();deadline=time.monotonic()+seconds
    while time.monotonic()<deadline:
        data.extend(port.read(port.in_waiting or 1))
        if marker in data or b'BOOT_TRAP' in data or b'_FAIL' in data:break
    path.write_bytes(data)
    assert marker in data, 'Missing '+repr(marker)+': '+repr(bytes(data[-500:]))
    return bytes(data)

def raw_load(port,blob):
    assert 0<len(blob)<=0xe000
    hw.transact(port,hw.frame(hw.CMD_PING),'PING',before_attempt=hw.arm_loader_entry)
    time.sleep(.02);hw.transact(port,hw.frame(hw.CMD_HALT),'HALT')
    for off in range(0,len(blob),1024):
        hw.transact(port,hw.frame(hw.CMD_WRITE,0x2000+off,blob[off:off+1024]),'WRITE',timeout=3)
    begin=time.perf_counter_ns();hw.transact(port,hw.frame(hw.CMD_RUN),'RUN')
    return begin

def restore(port,path):
    raw_load(port,(INPUT/'boot_exact.bin').read_bytes())
    receive(port,b'XINGSHU_BOOT_V1 READY',10,path)

def ddr_load(port,image,path):
    restore(port,path);host.parse_image(image)
    host.transact(port,host.frame(1,payload=image[:32]))
    for off in range(0,len(image)-32,1024):
        host.transact(port,host.frame(2,off,image[32+off:32+off+1024]))
    begin=time.perf_counter_ns()
    host.transact(port,host.frame(3,len(image)-32),timeout=60,retries=1)
    return begin

def clock_probe(port):
    folder=OUT/'clock';folder.mkdir()
    raw_load(port,(INPUT/'clock_probe/clock.bin').read_bytes())
    receive(port,b'CLK_PROBE_READY',10,folder/'ready.uart')
    samples=[];bounds=[]
    for i in range(4):
        if i:
            deadline=time.monotonic()+10
            while time.monotonic()<deadline:time.sleep(.02)
        port.reset_input_buffer();before=time.perf_counter_ns();port.write(b'S')
        data=receive(port,b'\r\n',5,folder/('sample_%d.uart'%i));after=time.perf_counter_ns()
        m=re.search(rb'CLK_SAMPLE sequence=([0-9a-f]{8}) cycles=([0-9a-f]{16})\r\n',data)
        assert m and int(m[1],16)==i+1
        sample=dict(sequence=i+1,cycles=int(m[2],16),before_ns=before,after_ns=after)
        samples.append(sample)
        if i:
            prev=samples[-2];delta=sample['cycles']-prev['cycles']
            bounds.append(dict(min_hz=delta*1e9/(after-prev['before_ns']),max_hz=delta*1e9/(before-prev['after_ns'])))
            print('CLOCK_INTERVAL',i,json.dumps(bounds[-1]),flush=True)
    low=max(x['min_hz'] for x in bounds);high=min(x['max_hz'] for x in bounds)
    assert 198e6<low<=high<202e6 and (high-low)/low<.005
    assert samples[-1]['cycles']-samples[0]['cycles']>0xffffffff
    result=dict(passed=True,min_hz=low,max_hz=high,mid_hz=(low+high)/2,samples=samples,bounds=bounds,
                timebase='Windows QPC with UART/OS latency bounds; not laboratory calibration')
    dump(folder/'RESULT.json',result);return result

def run():
    OUT.mkdir(exist_ok=False)
    result=dict(passed=False,bitstream_sha256=sha(ROOT/'candidate.sbit'),records=[],
                source_runner_sha256=sha(Path(__file__)),flash_written=False,sd_written=False,
                official_submission=False,repetitions_per_location_and_seed=1,
                camera_hdmi_video_board_acceptance='PENDING')
    frozen=json.loads((INPUT/'INPUTS_SHA256.json').read_text(encoding='utf-8'))
    try:
        assert result['bitstream_sha256']==programming.EXPECTED_SHA256
        assert all(sha(INPUT/name)==digest for name,digest in frozen.items())
        builds=json.loads((INPUT/'BUILD_RESULT.json').read_text(encoding='utf-8'))
        golden=json.loads((INPUT/'native_crc/GOLDEN.json').read_text(encoding='utf-8'))
        assert builds['passed']
        for build in builds['builds']:
            folder=INPUT/(build['location']+'_'+build['mode'])
            assert sha(folder/'coremark.bin')==build['binary_sha256']
            assert sha(folder/'coremark.elf')==build['elf_sha256']
            for name,digest in build['source_sha256'].items():assert sha(folder/name)==digest
        ports=[p for p in list_ports.comports() if p.vid==0x10c4 and p.pid==0xea60 and p.serial_number=='0001']
        assert len(ports)==1
        with programming.LOCK.open('r+b') as lock:
            lock.seek(0);msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1)
            result['shared_lock_acquired']=True
            try:
                assert not programming.downloaders(), 'External downloader active'
                assert programming.listening(), 'Existing config service unavailable'
                port=serial.Serial(port=None,baudrate=921600,timeout=.02,write_timeout=5)
                port.dtr=False;port.rts=False;port.port=ports[0].device
                with port:
                    result['uart_port']=ports[0].device
                    programming.OUT=OUT/'program_start';programming.OUT.mkdir()
                    code,scan=programming.config_script('scan','cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\ncfg_disconnect\nexit 0\n',30)
                    assert code==0 and re.findall(r'(?m)^(PG[A-Z0-9]+)\s*$',scan)==['PG2L200H']
                    port.reset_input_buffer()
                    code,log=programming.config_script('program','cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\ncfg_assign_file -file {'+(ROOT/'candidate.sbit').as_posix()+'} -device_index 0\ncfg_reset_fpga -device_index 0\ncfg_program -device_index 0\ncfg_disconnect\nputs "R12_COREMARK_VOLATILE_DONE"\nexit 0\n',120)
                    result['done_bit_1']=code==0 and bool(re.search(r'The done bit is\s+1',log,re.I))
                    assert result['done_bit_1'] and 'R12_COREMARK_VOLATILE_DONE' in log
                    receive(port,b'DDR_APP_PASS',30,OUT/'fresh_program_boot.uart')
                    print('R12_REPROGRAM_AND_SD_BOOT_PASS',flush=True)
                    clock=clock_probe(port);result['actual_clock']=clock
                    for location in ['boot','ddr']:
                        for mode in ['performance','validation']:
                            name=location+'_'+mode;source=INPUT/name;folder=OUT/name;folder.mkdir()
                            print('COREMARK_START',name,'iterations=10000',flush=True)
                            before=raw_load(port,(source/'coremark.bin').read_bytes()) if location=='boot' else ddr_load(port,(source/'COREMARK.XBI').read_bytes(),folder/'boot.uart')
                            data=receive(port,b'CM_DONE\r\n',100,folder/'run.uart');after=time.perf_counter_ns()
                            text=data.decode(errors='replace')
                            assert 'Correct operation validated.' in text and 'ERROR!' not in text and 'Errors detected' not in text
                            assert re.search(r'Iterations\s*:\s*10000\b',text) and '2K '+mode+' run parameters' in text
                            crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',text) for k in ['seedcrc','crclist','crcmatrix','crcstate','crcfinal']}
                            assert crc==golden[mode]['crc'],(crc,golden[mode]['crc'])
                            m=re.findall(r'CM_COUNTERS cycles=([0-9a-f]+) retired_bracket=([0-9a-f]+) cycle_begin=([0-9a-f]+) cycle_end=([0-9a-f]+) retired_begin=([0-9a-f]+) retired_end=([0-9a-f]+)',text)
                            assert len(m)==1
                            cycles,retired,cb,ce,rb,re_=map(lambda x:int(x,16),m[0])
                            assert ce-cb==cycles>0 and re_-rb==retired>0
                            duration=cycles/clock['mid_hz'];lower_duration=cycles/clock['max_hz']
                            assert lower_duration>=10
                            seconds=float(re.search(r'Total time \(secs\):\s*([\d.]+)',text)[1])
                            ips=float(re.search(r'Iterations/Sec\s*:\s*([\d.]+)',text)[1])
                            assert abs(seconds-cycles/200000000)<1.1e-6
                            assert abs(ips-10000/(cycles/200000000))<1.1e-6
                            host_duration=(after-before)/1e9
                            assert lower_duration-.05<=host_duration<=duration+3
                            record=dict(passed=True,location=location,mode=mode,iterations=10000,cycles=cycles,
                                retired_wider_bracket=retired,IPC='not_collected',duration_seconds=duration,
                                duration_lower_bound_seconds=lower_duration,host_duration_seconds=host_duration,
                                cm_per_mhz=1e10/cycles,crc=crc,binary_sha256=sha(source/'coremark.bin'),
                                elf_sha256=sha(source/'coremark.elf'),uart_sha256=sha(folder/'run.uart'),
                                bitstream_sha256=result['bitstream_sha256'],score_kind='performance' if mode=='performance' else 'validation diagnostic')
                            dump(folder/'RESULT.json',record);result['records'].append(record)
                            dump(OUT/'PROGRESS.json',result)
                            print('COREMARK_PASS',name,cycles,record['cm_per_mhz'],duration,flush=True)
                    restore(port,OUT/'final_boot.uart')
                    receive(port,b'DDR_APP_PASS',30,OUT/'final_sd_app.uart')
                    result['final_state']='r12 FPGA configuration; stock Boot software and SD auto APP'
            finally:
                lock.seek(0);msvcrt.locking(lock.fileno(),msvcrt.LK_UNLCK,1)
                result['shared_lock_released']=True
        result['inputs_unchanged']=all(sha(INPUT/name)==digest for name,digest in frozen.items())
        result['passed']=len(result['records'])==4 and result['inputs_unchanged']
    except Exception as exc:
        result['error']=repr(exc);result['traceback']=traceback.format_exc()
    finally:
        dump(OUT/'RESULT.json',result)
        print('R12_COREMARK_COMPLETE',json.dumps({'passed':result['passed'],'runs':len(result['records']),'error':result.get('error')}),flush=True)
    return 0 if result['passed'] else 1

if __name__=='__main__':raise SystemExit(run())
