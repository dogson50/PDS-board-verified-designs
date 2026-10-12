from pathlib import Path
import subprocess,concurrent.futures,json,time
p=Path(__file__).parent;s=p.parent/'snapshot/source/cpu/l2';start=time.time()
def run(tb):
 top=tb.stem;exe=p/(top+'.vvp')
 with (p/(top+'.compile.log')).open('w') as f:r=subprocess.run(['C:/iverilog/bin/iverilog.exe','-g2012','-s',top,'-o',str(exe),str(tb)]+[str(x) for x in s.glob('*.v')],stdout=f,stderr=subprocess.STDOUT,cwd=p)
 if r.returncode:return dict(test=top,passed=False,stage='compile')
 with (p/(top+'.run.log')).open('w') as f:r=subprocess.run(['C:/iverilog/bin/vvp.exe',str(exe)],stdout=f,stderr=subprocess.STDOUT,cwd=p,timeout=120)
 text=(p/(top+'.run.log')).read_text();return dict(test=top,passed=r.returncode==0 and 'PASS' in text,output=text[-1500:])
with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:results=list(pool.map(run,sorted(p.glob('tb_l2*.*v'))))
(p/'results.json').write_text(json.dumps(results,indent=2));print(json.dumps(results,indent=2));print('seconds',time.time()-start)
