from pathlib import Path
import subprocess,time,json
p=Path(__file__).parent;bin=Path('D:/modeltech64_2020.4/win64');src=p.parent/'snapshot/source'
t=time.time()
def call(exe,args,log):
 with (p/log).open('w') as f:r=subprocess.run([str(bin/exe)]+args,cwd=p,stdout=f,stderr=subprocess.STDOUT)
 if r.returncode:raise SystemExit(str(exe)+' failed '+str(r.returncode))
call('vlib.exe',['work'],'vlib.log')
call('vlog.exe',['-sv','-work','work']+['+incdir+'+str(src/x) for x in ['cpu/core','soc','sd','uart','cdc']]+['-f','sources.f'],'compile.log')
call('vsim.exe',['-batch','-modelsimini','D:/modeltech64_2020.4/modelsim.ini','-L','work','work.tb_ddr_boot','+CHECKWORDS=2048','-do','run.do','-l','transcript.log'],'run.log')
s=(p/'run.log').read_text(errors='replace');passed='DDR_BOOT_SIM_PASS' in s and '** Fatal:' not in s and '** Error:' not in s
(p/'result.json').write_text(json.dumps(dict(pass_test=passed,wall_seconds=time.time()-t),indent=2))
print('CWC_RESULT',passed,'seconds',time.time()-t)
raise SystemExit(0 if passed else 1)
