from pathlib import Path
import sys,json,hashlib,socket,subprocess,time,threading,serial
p=Path(__file__).parent;root=p.parent
sys.path.insert(0,'E:/PDS_CPU/handoff_20261009/work/soc200_optimization/soc_expansion_20261011')
import board_access_guard
bit=root/'prj_tasks/pnr_1/generate_bitstream/colorbar2hdmi_ddr_test.sbit'
sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
def listening():
    try:
        with socket.create_connection(('127.0.0.1',65420),timeout=1):return True
    except OSError:return False
def run(tag='program_0'):
    out=p/tag;out.mkdir(exist_ok=False)
    evidence=json.loads((root/'PHYSICAL_RESULTS.json').read_text())
    assert evidence['physical_timing_passed'] and evidence['enable_npu']==0
    assert len(evidence['bitstreams'])==1 and sha(bit)==evidence['bitstreams'][0]['sha256']
    assert json.loads((root/'checks_r1/ELABORATION.json').read_text())['passed']
    assert json.loads((root/'checks_r1/coremark/RESULT.json').read_text())['passed']
    for name,h in json.loads((root/'INPUTS_SHA256.json').read_text()).items():assert sha(root/name)==h,name
    with board_access_guard.exclusive():
        # Opening UART before JTAG also proves that this task owns COM7.
        port=serial.Serial(port=None,baudrate=921600,timeout=.02,write_timeout=5);port.dtr=False;port.rts=False;port.port='COM7'
        with port:
            if not listening():
                with (out/'server_stdout.log').open('wb') as so,(out/'server_stderr.log').open('wb') as se:
                    proc=subprocess.Popen(['D:/pango/PDS_2025.2-ads/bin/cdt_js.exe','-port','65420','-work_dir',str(out)],stdout=so,stderr=se,creationflags=subprocess.CREATE_NO_WINDOW)
                for _ in range(100):
                    if listening():break
                    time.sleep(.1)
                assert listening(),'JTAG server unavailable'
            scan=out/'scan.tcl';scan.write_text('cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\ncfg_disconnect\nexit 0\n')
            exe='D:/pango/PDS_2025.2-ads/bin/cdt_cfg_shell.exe'
            v=subprocess.run([exe,'-file',str(scan),'-work_dir',str(out)],capture_output=True,timeout=30)
            log=(v.stdout+v.stderr).decode(errors='replace');(out/'scan.log').write_text(log);print(log,flush=True)
            assert v.returncode==0 and 'PG2L200H' in log,'unexpected JTAG chain'
            tcl=out/'program.tcl';tcl.write_text('cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\ncfg_assign_file -file {'+bit.as_posix()+'} -device_index 0\ncfg_reset_fpga -device_index 0\ncfg_program -device_index 0\ncfg_disconnect\nputs "C09_NPU0_VOLATILE_DONE"\nexit 0\n')
            data=bytearray();stop=threading.Event()
            def reader():
                while not stop.is_set():data.extend(port.read(port.in_waiting or 1))
            th=threading.Thread(target=reader);th.start()
            try:
                v=subprocess.run([exe,'-file',str(tcl),'-work_dir',str(out)],capture_output=True,timeout=120)
                log=(v.stdout+v.stderr).decode(errors='replace');(out/'program.log').write_text(log);print(log[-2200:],flush=True)
                deadline=time.monotonic()+15
                while time.monotonic()<deadline and b'DDR_APP_PASS' not in data:time.sleep(.05)
            finally:stop.set();th.join()
            (out/'boot.uart').write_bytes(data);print(data.decode(errors='replace'),flush=True)
            passed=v.returncode==0 and 'C09_NPU0_VOLATILE_DONE' in log and 'execute successfully' in log
            (out/'RESULT.json').write_text(json.dumps(dict(program_pass=passed,bit_sha256=sha(bit),boot_ready=b'XINGSHU_BOOT_V1 READY' in data,ddr_app_pass=b'DDR_APP_PASS' in data,volatile_only=True),indent=2))
            assert passed
if __name__=='__main__':run(sys.argv[1] if len(sys.argv)>1 else 'program_0')
