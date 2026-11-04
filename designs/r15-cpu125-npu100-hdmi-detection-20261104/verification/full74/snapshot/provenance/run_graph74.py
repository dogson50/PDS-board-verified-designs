"""One complete actual-producer full74 CPU170/NPU100/DDR/post workload.

Run serially in WSL with at most16 build workers. Expected tensors stay
private to the bench; only original camera/model enter DUT DDR.
"""
from pathlib import Path
import datetime,hashlib,json,os,shutil,struct,subprocess,time,re,sys
R=Path(__file__).resolve().parents[1];F=R/'full74'
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
read=lambda p:json.loads(p.read_text(encoding='utf-8-sig'))
def dump(p,j):p.write_text(json.dumps(j,indent=2,ensure_ascii=False)+'\n')
def local(n):return Path('/mnt/'+n[0].lower()+n[2:].replace('\\','/') if len(n)>1 and n[1]==':' else n.replace('\\','/'))
def binpath(pattern,name):
 f=sorted(Path('/nix/store').glob(pattern+'/bin/'+name));assert f,(pattern,name);return f[0]
os.environ['PATH']=':'.join(str(binpath(p,n).parent) for p,n in [('*-verilator-*','verilator'),('*-gnumake-*','make'),('*-gcc-wrapper-*','g++'),('*riscv*','riscv64-none-elf-gcc')])+':'+os.environ['PATH']
os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:16])
for e in read(R/'PARENT_DEPENDENCIES.json')['files']:
 assert sha(R/e['snapshot'].replace('\\','/'))==e['sha256']
 assert sha(local(e['original']))==e['sha256']
prep=read(F/'TEST_PREPARATION.json');parent=R/prep['parent_evidence'];prior=read(parent)
for n,h in prep['outputs'].items():assert sha(R/n.replace('\\','/'))==h,n
sources=[];included=[]
for n,h in prior['source_sha256'].items():
 p=local(n)
 if p.suffix not in ['.v','.sv','.vh'] or p.name.startswith(('tb_','p125_graph37_')):continue
 snap=parent.parent/'source'/p.relative_to(R);assert sha(snap)==h,snap
 (included if p.suffix=='.vh' else sources).append(snap)
sources+=sorted(p for p in (F/'rtl').rglob('*.sv'))+[F/'tests/tb_graph74.sv']
sources=list(dict.fromkeys(sources));fw=F/'firmware'
variant=None;variant_files=[]
if '--variant' in sys.argv:
 variant=sys.argv[sys.argv.index('--variant')+1];assert re.fullmatch('[a-z0-9_]+',variant)
 vr=F/'variants'/variant;vd=read(vr/'DERIVATION.json')
 replacements={}
 for name,h in vd['outputs'].items():
  p=R/name;assert sha(p)==h,p;replacements[p.name]=p
 assert set(replacements)<=set(p.name for p in sources)
 sources=[replacements.get(p.name,p) for p in sources]
 variant_files=[vr/'DERIVATION.json']+[R/n for n in vd.get('flow_files',['tools/prepare_shared_weight_pool.py'])]
 if vd.get('firmware_outputs'):
  fw=vr/'firmware'
  expected={(fw/n).relative_to(R).as_posix() for n in ['graph74_main.c','graph74.h','cpu_start.S','cpu_link.ld']}
  assert {n.replace('\\','/') for n in vd['firmware_outputs']}==expected
  for n,h in vd['firmware_outputs'].items():assert sha(R/n.replace('\\','/'))==h,n
firmware=[fw/n for n in ['graph74_main.c','graph74.h','cpu_start.S','cpu_link.ld']]
flow=[Path(__file__),R/'tools/prepare_full74_backend.py',R/'tools/prepare_full74_integration.py',R/'tools/prepare_full74_test.py',R/'tools/audit_full74_shapes.py',R/'DAG.json',F/'TEST_PREPARATION.json',F/'SHAPE_ADDRESS_AUDIT.json']+variant_files
out=R/'results'/(datetime.datetime.now().strftime('%Y%m%d_%H%M%S')+'_graph74'+('_'+variant if variant else ''));out.mkdir()
oracle_root=R.parent/'P124_ROLLING_POOL/data';oracle=read(oracle_root/'RAW_ORACLE.json')
raw=oracle_root/'full_raw_int32.bin';quant=oracle_root/'full_quant_reference.bin'
ref=R.parent/'P02_UPSTREAM/results/connected_reference.bin';model=R.parent/'P02_UPSTREAM/results/connected_model.hex'
assert sha(raw)==oracle['raw_sha256'] and sha(quant)==oracle['quant_sha256']
assert ref.stat().st_size==24108800
mems=[R/'data/silu.mem',F/'rtl/post/cy_exp.mem',F/'rtl/post/cy_sigmoid.mem']
rec={'result':'running','scope':'Actual CPU170 dispatch of all74, all producers on one1024 array, real DDR camera/model/weights, actual SPPF/Resize/Upsample, all output and required quant mirrors/Fences, actual retained DFL/class/NMS reads computed head DDR. Independent numeric and CPU post checks.','source_sha256':{str(p):sha(p) for p in sources+included+firmware+flow+mems},
 'independent_oracles':{str(p):sha(p) for p in [raw,quant,ref,model,oracle_root/'RAW_ORACLE.json',R.parent/'P02_UPSTREAM/results/connected_post_reference.json']},
 'CPU74_function_pass':False,'full74_pass':False,'cycle_gate_pass':False,'resource_qualified':False,'route_pass':False,'goal_complete':False,'cpu_mhz':170,'npu_mhz':100,'runs':[],'measurements':[],'capacity_registered':False}
rec['variant']=variant;rec['CPU_window']='start through all CPU submissions/ACKs, final postprocessing and all CPU detection result checks; firmware footer excluded'
key=hashlib.sha256(json.dumps(rec['source_sha256'],sort_keys=True).encode()).hexdigest();obj=Path('/root/d750_p125')/key[:16];obj.mkdir(parents=True,exist_ok=True)
rec['object_directory']=str(obj);dump(out/'RESULT.json',rec)
for p in sources+included+firmware+flow+mems:
 t=out/'source'/p.relative_to(R);t.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,t)
shutil.copyfile(__file__,out/'run.source.py')
base=parent.parent/'source/parent_selected/dataflow/P02_UPSTREAM/snapshot/source'
def execute(cmd,name,cwd=obj,timeout=2400):
 log=out/(name+'.log');start=time.monotonic();print('P125_CPU74_STAGE',name,str(log),flush=True)
 with log.open('w') as f:rc=subprocess.run(list(map(str,cmd)),cwd=cwd,stdout=f,stderr=subprocess.STDOUT,timeout=timeout).returncode
 rec['runs'].append({'stage':name,'exit_code':rc,'seconds':time.monotonic()-start,'command':list(map(str,cmd)),'log':log.name,'sha256':sha(log)});dump(out/'RESULT.json',rec)
 if rc:raise RuntimeError(log.read_text(errors='replace')[-10000:])
 return log.read_text()
try:
 execute(['riscv64-none-elf-gcc','-march=rv32im_zicsr','-mabi=ilp32','-O2','-mno-relax','-msmall-data-limit=0','-nostdlib','-nostartfiles','-ffreestanding','-fno-builtin','-Wl,--no-relax,--build-id=none','-T',fw/'cpu_link.ld',fw/'cpu_start.S',fw/'graph74_main.c','-lgcc','-o',out/'firmware.elf'],'firmware')
 execute(['riscv64-none-elf-objcopy','-O','binary',out/'firmware.elf',out/'firmware.bin'],'objcopy')
 b=(out/'firmware.bin').read_bytes();assert len(b)+8192<0xe000
 boot=bytearray(65536);boot[8192:8192+len(b)]=b;(out/'firmware.memh').write_text(''.join(f'{x[0]:08x}\n' for x in struct.iter_unpack('<I',boot)))
 rec['firmware_sha256']=sha(out/'firmware.elf');rec['boot_sha256']=sha(out/'firmware.memh')
 for stress in [0,1]:
  v=obj/str(stress);v.mkdir(exist_ok=True);shutil.copyfile(mems[0],v/'silu.mem');(v/'rtl/post').mkdir(parents=True,exist_ok=True)
  for mem in mems[1:]:shutil.copyfile(mem,v/'rtl/post'/mem.name)
  flags=['--timing','--assert','-DPRINTF_COND=0','-Wno-fatal','--threads','1','-Uverilator',f'-GDDR_STRESS={stress}','+incdir+'+str(base/'cpu/core'),'+incdir+'+str(base/'soc')]
  execute(['verilator','--lint-only',*flags,'--top-module','tb_graph74',*sources],f'lint{stress}')
  if '--lint-only' in sys.argv:continue
  execute(['verilator','--binary',*flags,'-j','16','--output-split','12000','--output-split-cfuncs','200','-MAKEFLAGS','OPT_GLOBAL=-O2','--top-module','tb_graph74','--Mdir',v,'-o','sim',*sources],f'compile{stress}')
  txt=execute([v/'sim',f'+BOOT={out/"firmware.memh"}',f'+DATA={R/"data/ingress"}',f'+MODEL={model}',f'+RAW={raw}',f'+QUANT={quant}',f'+REFERENCE={ref}'],'stress' if stress else 'nominal',cwd=v)
  assert '$readmem file not found' not in txt
  assert 'PASS P125_CPU74' in txt
  m={k:int(x) for k,x in re.findall(r'(\w+)=(\d+)',txt.split('PASS P125_CPU74')[1].split('\n')[0])}
  assert m['ops']==74 and m['conv']==63 and m['raw32']==15097600 and m['useful']==4371456000 and m['peak']==1024 and m['source_oracle_preloaded']==0 and m['detections']==4 and m['verified_bytes']==17555200 and m['DDR_aw']==m['DDR_b']
  m['operator_checkpoints']=[{k:int(x) for k,x in re.findall(r'(\w+)=(\d+)',line)} for line in txt.splitlines() if line.startswith('CPU74_OP_PASS')];assert len(m['operator_checkpoints'])==74
  m['real_overlap']={k:int(x) for k,x in re.findall(r'(\w+)=(\d+)',next(line for line in txt.splitlines() if line.startswith('CPU74_REAL_OVERLAP')))}
  m['useful_utilization']=4371456000/(1024*m['cycles']);m['cycle_gate_pass']=m['cycles']<=5336250
  rec['measurements'].append(m);dump(out/'RESULT.json',rec);print(txt,flush=True)
 assert all(sha(Path(p))==h for p,h in rec['source_sha256'].items())
 if '--lint-only' in sys.argv:rec['result']='lint_pass_not_full74_pass'
 else:rec.update(result='pass',CPU74_function_pass=True,full74_function_pass=True,full74_pass=False,cycle_gate_pass=all(m['cycle_gate_pass'] for m in rec['measurements']))
except BaseException as e:rec.update(result='fail',failure=str(e));raise
finally:dump(out/'RESULT.json',rec)
