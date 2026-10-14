"""One guarded r12 board pass of the five frozen C09 DDR/cache applications."""
from pathlib import Path
import json,msvcrt,re,traceback
import serial
from serial.tools import list_ports
import run_board_coremark as cpu
import run_board_smoke as programming

ROOT=Path(__file__).resolve().parent
OUT=ROOT/'board_cache'
IMAGES=[('APP.XBI',b'DDR_APP_PASS'),('L2_MAINT_DIAG.XBI',b'L2_DIAG_PASS'),
        ('RELIABILITY.XBI',b'CACHE_RELIABILITY_PASS'),('CACHE.XBI',b'CACHE_BENCH_PASS'),
        ('BENEFIT.XBI',b'L2_BENEFIT_PASS')]

def run():
    OUT.mkdir(exist_ok=False)
    result=dict(passed=False,records=[],bitstream_sha256=cpu.sha(ROOT/'candidate.sbit'),
                flash_written=False,sd_written=False,source_runner_sha256=cpu.sha(Path(__file__)))
    try:
        assert result['bitstream_sha256']==programming.EXPECTED_SHA256
        frozen=json.loads((ROOT/'cache_firmware/INPUTS_SHA256.json').read_text(encoding='utf-8'))
        assert all(cpu.sha(ROOT/'cache_firmware'/n)==h for n,h in frozen.items())
        ports=[p for p in list_ports.comports() if p.vid==0x10c4 and p.pid==0xea60 and p.serial_number=='0001']
        assert len(ports)==1
        with programming.LOCK.open('r+b') as lock:
            lock.seek(0);msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1)
            result['shared_lock_acquired']=True
            try:
                assert not programming.downloaders(), 'External downloader active'
                assert programming.listening(), 'Config service unavailable'
                port=serial.Serial(port=None,baudrate=921600,timeout=.02,write_timeout=5)
                port.dtr=False;port.rts=False;port.port=ports[0].device
                with port:
                    result['uart_port']=ports[0].device
                    programming.OUT=OUT/'program_start';programming.OUT.mkdir()
                    code,scan=programming.config_script('scan','cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\ncfg_disconnect\nexit 0\n',30)
                    assert code==0 and re.findall(r'(?m)^(PG[A-Z0-9]+)\s*$',scan)==['PG2L200H']
                    port.reset_input_buffer()
                    code,log=programming.config_script('program','cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\ncfg_assign_file -file {'+(ROOT/'candidate.sbit').as_posix()+'} -device_index 0\ncfg_reset_fpga -device_index 0\ncfg_program -device_index 0\ncfg_disconnect\nputs "R12_CACHE_VOLATILE_DONE"\nexit 0\n',120)
                    result['done_bit_1']=code==0 and bool(re.search(r'The done bit is\s+1',log,re.I))
                    assert result['done_bit_1'] and 'R12_CACHE_VOLATILE_DONE' in log
                    cpu.receive(port,b'DDR_APP_PASS',30,OUT/'fresh_program_boot.uart')
                    for filename,marker in IMAGES:
                        name=filename.split('.')[0];folder=OUT/name;folder.mkdir()
                        image=(ROOT/'cache_firmware'/filename).read_bytes()
                        print('CACHE_BOARD_START',name,flush=True)
                        cpu.ddr_load(port,image,folder/'boot.uart')
                        data=cpu.receive(port,marker,60,folder/'run.uart')
                        record=dict(application=name,passed=True,image_sha256=frozen[filename],
                                    uart_sha256=cpu.sha(folder/'run.uart'),marker=marker.decode())
                        cpu.dump(folder/'RESULT.json',record);result['records'].append(record)
                        cpu.dump(OUT/'PROGRESS.json',result)
                        print('CACHE_BOARD_PASS',name,flush=True)
                    cpu.restore(port,OUT/'final_boot.uart')
                    cpu.receive(port,b'DDR_APP_PASS',30,OUT/'final_sd_app.uart')
                    result['final_state']='r12 FPGA configuration; stock Boot software and SD auto APP'
            finally:
                lock.seek(0);msvcrt.locking(lock.fileno(),msvcrt.LK_UNLCK,1)
                result['shared_lock_released']=True
        result['passed']=len(result['records'])==5
    except Exception as exc:
        result['error']=repr(exc);result['traceback']=traceback.format_exc()
    finally:
        cpu.dump(OUT/'RESULT.json',result)
        print('R12_CACHE_COMPLETE',json.dumps({'passed':result['passed'],'applications':len(result['records']),'error':result.get('error')}),flush=True)
    return 0 if result['passed'] else 1

if __name__=='__main__':raise SystemExit(run())
