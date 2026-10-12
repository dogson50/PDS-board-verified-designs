from pathlib import Path
import subprocess,concurrent.futures,json,time
p=Path(__file__).parent;s=p.parent/'snapshot/source';start=time.time()
jobs={
'csr':['tb_csr.sv','riscv_csr_ref.v',s/'cpu/core/riscv_csr.v',s/'cpu/core/riscv_csr_regfile.v'],
'fifo':['tb_fifo.sv','AXI2SD_ref.v',s/'sd/AXI2SD.v',s/'sd/sd_sectors_high.v',s/'sd/sdcmd_ctrl.v',s/'soc/sd_dma_axis_writer.v']}
def run(item):
 name,files=item;files=[str(p/f) if isinstance(f,str) else str(f) for f in files]
 with (p/(name+'.compile.log')).open('w') as f:r=subprocess.run(['C:/iverilog/bin/iverilog.exe','-g2012','-I',str(s/'cpu/core'),'-s','tb_'+name,'-o',name+'.vvp']+files,cwd=p,stdout=f,stderr=subprocess.STDOUT)
 if r.returncode:return dict(test=name,passed=False,stage='compile')
 with (p/(name+'.run.log')).open('w') as f:r=subprocess.run(['C:/iverilog/bin/vvp.exe',name+'.vvp'],cwd=p,stdout=f,stderr=subprocess.STDOUT,timeout=120)
 text=(p/(name+'.run.log')).read_text();return dict(test=name,passed=r.returncode==0 and 'PASS' in text,output=text[-1500:])
with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:results=list(pool.map(run,jobs.items()))
(p/'results.json').write_text(json.dumps(results,indent=2));print(json.dumps(results,indent=2));print('seconds',time.time()-start)
