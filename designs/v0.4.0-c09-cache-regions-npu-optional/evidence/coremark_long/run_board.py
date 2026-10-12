from pathlib import Path
import hashlib,json,re,time,statistics,sys,traceback,shutil,datetime
import serial,uart_download as hw,ddr_boot as host,program_capture,run_suite as suite
sys.path.insert(0,'E:/PDS_CPU/handoff_20261009/work/soc200_optimization/soc_expansion_20261011')
import board_access_guard
O=Path(__file__).parent;R=O.parent
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
dump=lambda p,d:p.write_text(json.dumps(d,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
golden=json.loads((O/'native_crc/GOLDEN.json').read_text())
builds=json.loads((O/'BUILD_RESULT.json').read_text());assert builds['passed']
frozen={p.relative_to(O).as_posix():sha(p) for p in O.rglob('*') if p.is_file() and p.suffix in ['.c','.h','.ld','.S','.bin','.elf','.XBI','.py','.json']}
dump(O/'INPUTS_SHA256.json',frozen)
dump(O/'SCOPE.json',dict(bitstream_sha256=builds['bitstream_sha256'],iterations=10000,repetitions_per_location_and_seed=3,locations=['boot','ddr'],modes=['performance','validation'],source_rules='Pinned unmodified six EEMBC sources; 2000 bytes; same options for all units; prescribed volatile seeds',timer_bits=64,actual_clock_witness='Four UART-triggered snapshots over three 10-second host-QPC intervals',official_submission=False,estimated_score_used=False,flash_written=False,sd_written=False))
def receive(port,marker,seconds,path):
    data=bytearray();deadline=time.monotonic()+seconds
    while time.monotonic()<deadline:
        data.extend(port.read(port.in_waiting or 1))
        if marker in data:break
        if b'BOOT_TRAP' in data:break
    path.write_bytes(data)
    assert marker in data,f'missing {marker!r}: {bytes(data[-1200:])!r}'
    return bytes(data)
def raw_load(port,blob):
    assert 0<len(blob)<=0xe000
    hw.transact(port,hw.frame(hw.CMD_PING),'PING',before_attempt=hw.arm_loader_entry);time.sleep(.02)
    hw.transact(port,hw.frame(hw.CMD_HALT),'HALT')
    for offset in range(0,len(blob),1024):hw.transact(port,hw.frame(hw.CMD_WRITE,0x2000+offset,blob[offset:offset+1024]),'WRITE',timeout=3)
    begin=time.perf_counter_ns();hw.transact(port,hw.frame(hw.CMD_RUN),'RUN')
    return begin
def ddr_load(port,image,out):
    suite.restore(port,out)
    host.parse_image(image);host.transact(port,host.frame(1,payload=image[:32]))
    for offset in range(0,len(image)-32,1024):host.transact(port,host.frame(2,offset,image[32+offset:32+offset+1024]))
    begin=time.perf_counter_ns();host.transact(port,host.frame(3,len(image)-32),timeout=60,retries=1)
    return begin
def clock_probe(port):
    d=O/'clock_board';d.mkdir(exist_ok=False)
    raw_load(port,(O/'clock_probe/clock.bin').read_bytes());receive(port,b'CLK_PROBE_READY',10,d/'ready.uart')
    samples=[];bounds=[]
    for i in range(4):
        if i:
            end=time.monotonic()+10
            while time.monotonic()<end:time.sleep(min(.02,max(0,end-time.monotonic())))
        port.reset_input_buffer();before=time.perf_counter_ns();port.write(b'S')
        data=receive(port,b'\r\n',5,d/f'sample_{i}.uart');after=time.perf_counter_ns()
        m=re.search(rb'CLK_SAMPLE sequence=([0-9a-f]{8}) cycles=([0-9a-f]{16})\r\n',data);assert m and int(m[1],16)==i+1
        sample=dict(sequence=i+1,cycles=int(m[2],16),before_ns=before,after_ns=after);samples.append(sample)
        if i:
            prev=samples[-2];delta=sample['cycles']-prev['cycles']
            lower=delta*1e9/(after-prev['before_ns']);upper=delta*1e9/(before-prev['after_ns'])
            bounds.append(dict(min_hz=lower,max_hz=upper,delta_cycles=delta))
            print('CLOCK_INTERVAL',i,lower,upper,flush=True)
    low=max(x['min_hz'] for x in bounds);high=min(x['max_hz'] for x in bounds)
    assert 198e6<low<=high<202e6 and (high-low)/low<.005
    assert samples[-1]['cycles']-samples[0]['cycles']>0xffffffff
    result=dict(passed=True,min_hz=low,max_hz=high,mid_hz=(low+high)/2,relative_half_width=(high-low)/(high+low),samples=samples,bounds=bounds,counter_span_exceeds_32bit=True,independent_timebase='Windows QPC; UART/OS latency included in bounds; not lab oscillator calibration')
    dump(d/'RESULT.json',result);return result
records=[];error=None;clock=None;started=datetime.datetime.now(datetime.timezone.utc).isoformat()
try:
    for b in builds['builds']:
        d=O/(b['location']+'_'+b['mode'])
        assert sha(d/'coremark.bin')==b['binary_sha256'] and sha(d/'coremark.elf')==b['elf_sha256']
        for n,h in b['source_sha256'].items():assert sha(d/n)==h,n
    with board_access_guard.exclusive():
        program_capture.run('program_start')
        port=serial.Serial(port=None,baudrate=921600,timeout=.02,write_timeout=5);port.dtr=False;port.rts=False;port.port='COM7'
        with port:
            clock=clock_probe(port)
            for rep in range(3):
                for location in ['boot','ddr']:
                    for mode in ['performance','validation']:
                        name=f'{location}_{mode}';b=O/name;out=O/f'board_{name}_{rep}';out.mkdir(exist_ok=False)
                        print('COREMARK_LONG_START',name,rep,'iterations=10000',flush=True)
                        before=raw_load(port,(b/'coremark.bin').read_bytes()) if location=='boot' else ddr_load(port,(b/'COREMARK.XBI').read_bytes(),out/'boot.uart')
                        data=receive(port,b'CM_DONE\r\n',100,out/'run.uart');after=time.perf_counter_ns();text=data.decode(errors='replace')
                        print(text,flush=True)
                        assert 'Correct operation validated.' in text and 'ERROR!' not in text and 'Errors detected' not in text
                        assert re.search(r'Iterations\s*:\s*10000\b',text)
                        assert '2K '+mode+' run parameters' in text
                        crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',text) for k in ['seedcrc','crclist','crcmatrix','crcstate','crcfinal']}
                        assert crc==golden[mode]['crc'],(crc,golden[mode]['crc'])
                        m=re.findall(r'CM_COUNTERS cycles=([0-9a-f]+) retired_bracket=([0-9a-f]+) cycle_begin=([0-9a-f]+) cycle_end=([0-9a-f]+) retired_begin=([0-9a-f]+) retired_end=([0-9a-f]+)',text);assert len(m)==1
                        cycles,retired,cb,ce,rb,re_=map(lambda x:int(x,16),m[0]);assert ce-cb==cycles>0 and re_-rb==retired>0
                        duration=cycles/clock['mid_hz'];lower_duration=cycles/clock['max_hz'];assert lower_duration>=10
                        printed_seconds=float(re.search(r'Total time \(secs\):\s*([\d.]+)',text)[1])
                        printed_ips=float(re.search(r'Iterations/Sec\s*:\s*([\d.]+)',text)[1])
                        assert abs(printed_seconds-cycles/200000000)<1.1e-6
                        assert abs(printed_ips-10000/(cycles/200000000))<1.1e-6
                        host_duration=(after-before)/1e9
                        assert lower_duration-.05<=host_duration<=duration+3,(host_duration,duration)
                        if mode=='performance':assert re.search(r'CoreMark 1\.0\s*:',text)
                        record=dict(passed=True,location=location,mode=mode,repetition=rep,iterations=10000,cycles=cycles,retired_wider_bracket=retired,same_window_retired='not_collected',IPC='not_collected',cycle_begin=cb,cycle_end=ce,retired_begin=rb,retired_end=re_,counter_window_crosses_32bit=(cb>>32)!=(ce>>32),duration_seconds=duration,duration_lower_bound_seconds=lower_duration,nominal_duration_seconds=cycles/200000000,host_launch_to_complete_seconds=host_duration,cm_per_mhz=1e6*10000/cycles,iterations_per_second=10000/duration,crc=crc,binary_sha256=sha(b/'coremark.bin'),elf_sha256=sha(b/'coremark.elf'),uart_sha256=sha(out/'run.uart'),build_sha256=sha(b/'BUILD.json'),bitstream_sha256=builds['bitstream_sha256'],clock_result_sha256=sha(O/'clock_board/RESULT.json'),score_kind='performance' if mode=='performance' else 'validation diagnostic; not the reported CoreMark score')
                        dump(out/'RESULT.json',record);records.append(record)
                        dump(O/'PROGRESS.json',dict(records=records,passed=False,completed_runs=len(records)))
                        print('COREMARK_LONG_PASS',name,rep,cycles,record['cm_per_mhz'],duration,flush=True)
            suite.restore(port,O/'final_boot.uart');receive(port,b'DDR_APP_PASS',30,O/'final_sd_app.uart')
except Exception as e:
    error=repr(e);dump(O/'FAILURE.json',dict(error=error,traceback=traceback.format_exc()));raise
finally:
    unchanged=all(sha(O/n)==h for n,h in frozen.items())
    dump(O/'RESULT.json',dict(passed=error is None and len(records)==12 and unchanged,error=error,started_utc=started,finished_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),records=records,actual_clock=clock,inputs_unchanged=unchanged,bitstream_sha256=builds['bitstream_sha256'],estimated_score_used=False,official_submission=False,flash_written=False,sd_written=False,final_state='stock Boot software and SD auto APP' if error is None else 'see failure and last UART log'))
print('C09_COREMARK_LONG_BOARD_PASS',len(records),flush=True)
