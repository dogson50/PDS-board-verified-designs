"""Volatile D750/LCD board access, serialized with the CPU conversation."""
from pathlib import Path
import argparse,hashlib,importlib.util,json,re,socket,subprocess,sys,time
import serial

R=Path(__file__).resolve().parents[1]
sys.dont_write_bytecode=True
sys.path.insert(0,'E:/PDS_CPU/handoff_20261009/work/soc200_optimization/soc_expansion_20261011')
import board_access_guard

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def load_module(name,path):
    spec=importlib.util.spec_from_file_location(name,path);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m
def listening():
    try:
        with socket.create_connection(('127.0.0.1',65420),timeout=.5):return True
    except OSError:return False

def main():
    ap=argparse.ArgumentParser();ap.add_argument('mode',choices=['bit','cpu','all'])
    ap.add_argument('--port',default='COM7');ap.add_argument('--seconds',type=float,default=25)
    ap.add_argument('--bench-rounds',type=int,default=0)
    ap.add_argument('--firmware',type=Path);a=ap.parse_args()
    out=R/'evidence'/time.strftime('board_%Y%m%d_%H%M%S');out.mkdir()
    result=dict(mode=a.mode,resources_released=False,board_programmed=False,firmware_downloaded=False,status='FAIL')
    server=None
    def configure(name,body):
        marker='XINGSHU_'+name.upper()+'_DONE';tcl=out/(name+'.tcl')
        tcl.write_text('set rc [catch {\n'+body+'\n} err]\ncatch {cfg_disconnect}\nif {$rc != 0} {puts stderr $err;exit 1}\nputs '+marker+'\nexit 0\n')
        p=subprocess.run(['D:/pango/PDS_2025.2-ads/bin/cdt_cfg_shell.exe','-file',str(tcl),'-work_dir',str(out)],capture_output=True,timeout=120)
        text=(p.stdout+p.stderr).decode(errors='replace');(out/(name+'.log')).write_text(text)
        print(text[-1600:],flush=True);assert p.returncode==0 and marker in text,'JTAG '+name+' failed'
        return text
    try:
        release=json.loads((R/'evidence/RELEASE.json').read_text())
        assert release['timing_all_12_pass'] and release['directed_pass'] and release['freertos_smoke_pass']
        bit=R/release['bitstream'];assert sha(bit)==release['bit_sha256']
        fw=a.firmware.resolve() if a.firmware else R/'software/freertos_demo/build/freertos_demo.bin'
        result.update(bit_sha256=sha(bit),firmware_sha256=sha(fw),evidence=str(out))
        loader=load_module('xingshu_loader',R/'tools/uart_download.py')
        deadline=time.monotonic()+1200;last_notice=0
        while True:
            try:
                ownership=board_access_guard.exclusive();token=ownership.__enter__();break
            except (RuntimeError,AssertionError):
                if time.monotonic()>deadline:raise
                if time.monotonic()-last_notice>30:print('Waiting for shared board ownership...',flush=True);last_notice=time.monotonic()
                time.sleep(5)
        try:
            result['ownership']=token
            port=serial.Serial(port=None,baudrate=921600,timeout=.05,write_timeout=5)
            port.dtr=False;port.rts=False;port.port=a.port
            with port:
                def capture(seconds,name,stop_marker=None):
                    data=bytearray();end=time.monotonic()+seconds;stop_at=None
                    with (out/name).open('wb') as f:
                        while time.monotonic()<end:
                            chunk=port.read(port.in_waiting or 1)
                            if chunk:
                                f.write(chunk);f.flush();data.extend(chunk)
                                print(chunk.decode('ascii',errors='replace'),end='',flush=True)
                            if stop_marker and stop_marker in data and stop_at is None:stop_at=time.monotonic()+.25
                            if stop_at is not None and time.monotonic()>=stop_at:break
                    return bytes(data)
                if a.mode in ('bit','all'):
                    if not listening():
                        with (out/'server.stdout').open('wb') as so,(out/'server.stderr').open('wb') as se:
                            server=subprocess.Popen(['D:/pango/PDS_2025.2-ads/bin/cdt_js.exe','-port','65420','-work_dir',str(out)],stdout=so,stderr=se,creationflags=subprocess.CREATE_NO_WINDOW)
                        for _ in range(100):
                            if listening():break
                            time.sleep(.1)
                        assert listening(),'JTAG server unavailable'
                    scan=configure('scan','cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain');assert 'PG2L200H' in scan
                    configure('program','cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\ncfg_assign_file -file {'+bit.as_posix()+'} -device_index 0\ncfg_reset_fpga -device_index 0\ncfg_program -device_index 0')
                    result['board_programmed']=True
                    capture(2,'boot.uart')
                if a.mode in ('cpu','all'):
                    result['download']=loader.download_image(port,fw.read_bytes())
                    result['firmware_downloaded']=True
                text=capture(a.seconds,'services.uart').decode('ascii',errors='replace')
                if a.mode!='bit':
                    ticks=[int(x,16) for x in re.findall(r'FREERTOS_STATUS tick=([0-9a-fA-F]{8})',text)]
                    faults=[int(x,16) for x in re.findall(r'irq_faults=([0-9a-fA-F]{8})',text)]
                    required=['FREERTOS_BOOT','FREERTOS_SCHEDULER_START','LCD_SERVICE_READY','GUI_DDR_SB_SH_SW_PASS','GT911_ID=00000039 00000031 00000031 00000000']
                    if result.get('download',{}).get('staged'):required.append('APP_DDR_LOAD_OK CRC_OK entry=84300000')
                    result.update(missing_markers=[s for s in required if s not in text],ticks=ticks,irq_faults=faults,
                        fat_mount_ok='FAT_MOUNT_OK' in text,font_ok='CHFONT_LOAD_OK' in text,
                        physical_touch_coordinate_events=len(re.findall(r'GT911_TOUCH X=',text)))
                    assert not result['missing_markers'] and len(ticks)>=3 and all(x<y for x,y in zip(ticks,ticks[1:])),'RTOS/LCD/touch service check failed'
                    assert faults and max(faults)==0 and 'FREERTOS_EXCEPTION' not in text and 'GUI_DDR_ACCESS_FAIL' not in text,'IRQ/exception/DDR failure'
                    for n in range(a.bench_rounds):
                        port.write(b'c');port.flush();text=capture(100,f'benchmark_{n+1}.uart',b'CM_OS_REPORT_END').decode('ascii',errors='replace')
                        assert 'CM_OS_BOTH_PASS' in text and 'CM_OS_FAILED' not in text,'CoreMark run failed'
                        runs=[]
                        for line in re.findall(r'CM_OS_RESULT [^\r\n]+',text):
                            fields=dict(re.findall(r'(\w+)=([\w]+)',line));mode=fields.pop('mode')
                            values={key:int(value,16) for key,value in fields.items()}
                            assert values['valid']==1 and values['ms']>=10000,'CoreMark CRC or minimum duration failed'
                            if 'irq_restore_ok' in values:assert values['irq_restore_ok']==1 and values['timed_windows']>0,'Benchmark IRQ restoration failed'
                            if 'irq_enabled_ok' in values:assert values['irq_enabled_ok']==1 and values['timed_windows']>0 and values['timed_ticks']>=values['ms'],'Benchmark IRQ/tick liveness failed'
                            runs.append(dict(mode=mode,**values))
                        assert {x['mode'] for x in runs}=={'performance','validation'},'Missing CoreMark mode result'
                        result.setdefault('benchmark_rounds',[]).append(dict(round=n+1,pass_both=True,reports=re.findall(r'CM_OS_REPORT run=([^\r\n]+)',text),results=runs))
                    if a.bench_rounds:
                        after=capture(6,'after_benchmark.uart').decode('ascii',errors='replace')
                        after_ticks=[int(x,16) for x in re.findall(r'FREERTOS_STATUS tick=([0-9a-fA-F]{8})',after)]
                        after_faults=[int(x,16) for x in re.findall(r'irq_faults=([0-9a-fA-F]{8})',after)]
                        assert len(after_ticks)>=3 and all(x<y for x,y in zip(after_ticks,after_ticks[1:])),'RTOS did not resume after benchmark'
                        assert after_faults and max(after_faults)==0 and 'FREERTOS_EXCEPTION' not in after
                        result['after_benchmark_ticks']=after_ticks
                result['status']='PASS'
        finally:ownership.__exit__(None,None,None)
    except Exception as e:
        result['error']=repr(e);raise
    finally:
        if server is not None:
            server.terminate()
            try:server.wait(timeout=10)
            except subprocess.TimeoutExpired:server.kill();server.wait(timeout=5)
        result['resources_released']=True
        (out/'BOARD_RESULT.json').write_text(json.dumps(result,indent=2))
        print('\nBoard/UART released; evidence: '+str(out),flush=True)

if __name__=='__main__':main()
