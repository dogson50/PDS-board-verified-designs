from pathlib import Path
import json,re,hashlib,statistics,time
import serial,run_suite as suite,ddr_boot as host
p=Path(__file__).parent
sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
records=[]
with suite.board_access_guard.exclusive():
    port=serial.Serial(port=None,baudrate=921600,timeout=.02,write_timeout=5)
    port.dtr=False;port.rts=False;port.port='COM7'
    with port:
        for rep in range(3):
            for mode in range(3,7):
                label=f'sd_{rep}_{mode}'
                suite.restore(port,p/(label+'_boot.uart'))
                image=(p/'firmware'/f'mode{mode}.XBI').read_bytes();host.parse_image(image)
                host.transact(port,host.frame(1,payload=image[:32]))
                for off in range(0,len(image)-32,1024):host.transact(port,host.frame(2,off,image[32+off:32+off+1024]))
                host.transact(port,host.frame(3,len(image)-32),timeout=60,retries=1)
                data=suite.receive(port,f'BOARD_TEST_PASS mode={mode:08x}'.encode(),120,p/(label+'.uart'))
                assert b'SD_INIT_PASS' in data and (b'SD_FIFO_READ_PASS' if mode==3 else b'SD_DMA_COMPARE_PASS') in data
                records.append(dict(kind='sd_read_dma',repetition=rep,mode=mode,passed=True,image_sha256=hashlib.sha256(image).hexdigest()))
            for label,marker in [('npu_disabled',b'NPU_DISABLED_PASS'),*[(f'managed_sd_{mode}',f'BOARD_TEST_PASS mode={mode:08x}'.encode()) for mode in [4,5,6]]]:
                suite.restore(port,p/f'{label}_{rep}_boot.uart')
                image=(p/'firmware'/(label+'.XBI')).read_bytes();host.parse_image(image)
                host.transact(port,host.frame(1,payload=image[:32]))
                for off in range(0,len(image)-32,1024):host.transact(port,host.frame(2,off,image[32+off:32+off+1024]))
                host.transact(port,host.frame(3,len(image)-32),timeout=60,retries=1)
                data=suite.receive(port,marker,120,p/f'{label}_{rep}.uart')
                if label.startswith('managed_sd'):assert b'SD_DMA_COMPARE_PASS' in data and b'DEST=9802' in data
                else:assert b'loads=16 stores=16' in data
                records.append(dict(kind=label,repetition=rep,passed=True,image_sha256=hashlib.sha256(image).hexdigest()))
            suite.restore(port,p/f'benefit_{rep}_boot.uart')
            image=(p/'firmware/BENEFIT_STANDARD.XBI').read_bytes();host.parse_image(image)
            host.transact(port,host.frame(1,payload=image[:32]))
            for off in range(0,len(image)-32,1024):host.transact(port,host.frame(2,off,image[32+off:32+off+1024]))
            host.transact(port,host.frame(3,len(image)-32),timeout=60,retries=1)
            text=suite.receive(port,b'L2_BENEFIT_PASS',120,p/f'benefit_{rep}.uart').decode()
            rows=[dict(index=int(a,16),cold=int(c,16),cycles=int(d,16),retired=int(e,16),checksum=f) for a,c,d,e,f in re.findall(r'index=(\w+) cold=(\w+) cycles=(\w+) retired_bracket=(\w+) checksum=(\w+)',text)]
            assert len(rows)==8
            cold=statistics.median(x['cycles'] for x in rows if x['cold']);warm=statistics.median(x['cycles'] for x in rows if not x['cold'])
            assert cold>warm>0
            records.append(dict(kind='l2_standard_benefit',repetition=rep,passed=True,cold_median=cold,warm_median=warm,speedup=cold/warm,samples=rows))
            # Exact same short binary as checks_r1/coremark; hardware UART loader
            # writes SRAM and performs the normal CPU/cache reset and drain.
            hw=suite.hw
            hw.transact(port,hw.frame(hw.CMD_PING),'PING',before_attempt=hw.arm_loader_entry);time.sleep(.02)
            hw.transact(port,hw.frame(hw.CMD_HALT),'HALT')
            blob=(p/'coremark.bin').read_bytes()
            for off in range(0,len(blob),1024):hw.transact(port,hw.frame(hw.CMD_WRITE,0x2000+off,blob[off:off+1024]),'COREMARK_WRITE',timeout=3)
            hw.transact(port,hw.frame(hw.CMD_RUN),'COREMARK_RUN')
            # Capture through the complete metrics line, including its newline.
            text=suite.receive(port,b'cpi_x1000=',30,p/f'coremark_{rep}_partial.uart')
            deadline=time.monotonic()+2
            while not text.endswith(b'\n') and time.monotonic()<deadline:text+=port.read(port.in_waiting or 1)
            (p/f'coremark_{rep}.uart').write_bytes(text);s=text.decode(errors='replace')
            # This is the identical ONE-iteration diagnostic used by the RTL
            # simulation, explicitly not a qualified CoreMark score. The EEMBC
            # program correctly flags its duration. Require exactly that error;
            # all five CRCs, iteration count and retired count are checked below.
            error_lines=[line.strip() for line in s.splitlines() if 'ERROR!' in line]
            assert error_lines==['ERROR! Must execute for at least 10 secs for a valid result!'],error_lines
            assert re.search(r'Iterations\s*:\s*1\b',s)
            assert 'Errors detected' in s
            crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',s) for k in ['seedcrc','crclist','crcmatrix','crcstate','crcfinal']}
            assert list(crc.values())==[[v] for v in ['e9f5','e714','1fd7','8e3a','e714']],crc
            m=re.search(r'COREMARK_METRICS cycles=(\d+) retired=(\d+) cpi_x1000=(\d+)',s);assert m,s
            cycles,retired,cpi=map(int,m.groups());assert retired==248230
            records.append(dict(kind='coremark_short',repetition=rep,passed=True,cycles=cycles,retired=retired,cm_per_mhz=1e6/cycles,crc=crc,binary_sha256=sha(p/'coremark.bin'),official_coremark=False,duration_requirement_met=False,qualification='CRC-valid one-iteration diagnostic; expected EEMBC duration warning; not an official score',source_error_lines=error_lines))
            (p/'EXTRA_RESULT.json').write_text(json.dumps(dict(passed=False,records=records),indent=2))
        suite.restore(port,p/'final_boot.uart')
        suite.receive(port,b'DDR_APP_PASS',30,p/'final_sd_app.uart')
(p/'EXTRA_RESULT.json').write_text(json.dumps(dict(passed=True,records=records,final_state='stock Boot SRAM software; SD auto-loaded APP.XBI'),indent=2))
print('C09_NPU0_EXTRA_BOARD_PASS',flush=True)
