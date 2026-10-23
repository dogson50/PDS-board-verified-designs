from pathlib import Path
import subprocess,time,json
r=Path(__file__).resolve().parents[2];e=r/'npu/evidence';ms=Path('D:/modeltech64_2020.4/win64')
lib=e/'cpu_modelsim_work';start=time.monotonic()
def run(stage,args,timeout):
 with (e/('cpu_modelsim.'+stage+'.log')).open('w') as log:
  res=subprocess.run([str(ms/args[0])]+args[1:],cwd=r,stdout=log,stderr=subprocess.STDOUT,timeout=timeout)
 if res.returncode:raise RuntimeError(stage+' failed')
run('vlib',['vlib.exe',str(lib)],60)
run('compile',['vlog.exe','-quiet','-sv','-work',str(lib),'-f','npu/tests/cpu_sources.f','npu/tests/tb_cpu_npu.sv'],120)
run('run',['vsim.exe','-c','-quiet','-lib',str(lib),'tb_cpu_npu','-do','onerror {quit -code 2}; run -all; quit -code 0'],180)
out=(e/'cpu_modelsim.run.log').read_text(errors='replace')
passed='CPU_NPU_PASS' in out and '** Fatal' not in out
(e/'CPU_MODELSIM_RESULT.json').write_text(json.dumps(dict(passed=passed,seconds=round(time.monotonic()-start,2),output=out[-3000:]),indent=2))
print(out[-3000:]);raise SystemExit(0 if passed else 1)
