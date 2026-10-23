from pathlib import Path
import subprocess,concurrent.futures,json,time,hashlib,argparse
r=Path(__file__).resolve().parents[2];e=r/'npu/evidence'
iverilog='C:/iverilog/bin/iverilog.exe';vvp='C:/iverilog/bin/vvp.exe'
dma=['npu/tests/shared_dma_fixture.sv','npu/integration/npu_shared_dma.sv',
 'snapshot/source/cdc/axi_cdc_channel.v','snapshot/source/ethernet/async_fifo_gray.v']
dma += [str(p.relative_to(r)).replace('\\','/') for p in (r/'snapshot/source/ddr').glob('*.v')]
jobs=[
 ('dma_50_200','tb_shared_dma',['npu/tests/tb_shared_dma.sv']+dma,[],120,'SHARED_DMA_PASS'),
 ('dma_async_stress','tb_shared_dma',['npu/tests/tb_shared_dma.sv']+dma,
  ['-Ptb_shared_dma.N_HALF=6.1','-Ptb_shared_dma.U_HALF=2.7','-Ptb_shared_dma.DELAY=173'],120,'SHARED_DMA_PASS'),
 ('soc_native_50_200','tb_npu_soc',['-f','npu/tests/soc_sources.f','npu/tests/tb_npu_soc.sv'],[],120,'NPU_SOC_PASS'),
 ('soc_native_async_stress','tb_npu_soc',['-f','npu/tests/soc_sources.f','npu/tests/tb_npu_soc.sv'],
  ['-Ptb_npu_soc.N_HALF=6.1','-Ptb_npu_soc.U_HALF=2.7','-Ptb_npu_soc.DELAY=173'],120,'NPU_SOC_PASS'),
 ('cpu_native_50_200','tb_cpu_npu',['-f','npu/tests/cpu_sources.f','npu/tests/tb_cpu_npu.sv'],[],300,'CPU_NPU_PASS'),
 ('cpu_native_async_stress','tb_cpu_npu',['-f','npu/tests/cpu_sources.f','npu/tests/tb_cpu_npu.sv'],
  ['-Ptb_cpu_npu.N_HALF=6.1','-Ptb_cpu_npu.U_HALF=2.7','-Ptb_cpu_npu.DELAY=173'],300,'CPU_NPU_PASS'),
 ('video_w0_r0','dma_axi_bram_tb',['npu/tests/dma_axi_bram_tb.sv']+[x for x in dma if x.startswith('snapshot/source/ddr/')],[],120,'PASS')
]
def run(job):
 name,top,sources,params,timeout,marker=job;t=time.monotonic();exe=e/(name+'.vvp')
 cmd=[iverilog,'-g2012','-s',top,'-o',str(exe)]+params+sources
 try:
  with (e/(name+'.compile.log')).open('w') as log:res=subprocess.run(cmd,cwd=r,stdout=log,stderr=subprocess.STDOUT,timeout=120)
  if res.returncode:return dict(name=name,passed=False,stage='compile')
  with (e/(name+'.run.log')).open('w') as log:res=subprocess.run([vvp,str(exe)],cwd=r,stdout=log,stderr=subprocess.STDOUT,timeout=timeout)
  out=(e/(name+'.run.log')).read_text(errors='replace')
  result=dict(name=name,passed=res.returncode==0 and marker in out and 'FATAL' not in out,
    seconds=round(time.monotonic()-t,2),output=out[-2000:])
 except subprocess.TimeoutExpired:result=dict(name=name,passed=False,stage='timeout',seconds=timeout)
 print(json.dumps(result,ensure_ascii=False),flush=True);return result
parser=argparse.ArgumentParser();parser.add_argument('--only',default='');args=parser.parse_args()
start=time.monotonic();prior=None
if args.only:
 prior=json.loads((e/'REGRESSION.json').read_text());assert prior['passed']
 requested=set(args.only.split(','));chosen=[j for j in jobs if j[0] in requested]
 assert len(chosen)==len(requested)
 # Reuse only cases whose actual RTL and own testcase/firmware are unchanged.
 for f,h in prior['input_hashes'].items():
  now=hashlib.sha256((r/f).read_bytes()).hexdigest()
  if now!=h:assert f=='npu/tests/tb_shared_dma.sv' and requested=={'dma_50_200','dma_async_stress'},f
else:chosen=jobs
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:fresh=list(pool.map(run,chosen))
if prior:
 byname={x['name']:x for x in prior['tests']};byname.update({x['name']:x for x in fresh})
 results=[byname[j[0]] for j in jobs]
else:results=fresh
inputs={}
for parent in ['snapshot/source','npu/integration','npu/pf26','npu/tests','rtl']:
 for p in (r/parent).rglob('*'):
  if p.is_file():inputs[str(p.relative_to(r)).replace('\\','/')]=hashlib.sha256(p.read_bytes()).hexdigest()
report=dict(passed=all(x['passed'] for x in results),tests=results,seconds=round(time.monotonic()-start,2),input_hashes=inputs)
if prior:report['fresh_tests']=[x['name'] for x in fresh];report['retained_tests_have_unchanged_inputs']=True
(e/'REGRESSION.json').write_text(json.dumps(report,ensure_ascii=False,indent=2))
raise SystemExit(0 if report['passed'] else 1)
