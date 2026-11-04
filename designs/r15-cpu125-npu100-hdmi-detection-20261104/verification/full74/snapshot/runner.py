"""Linux-only nominal adapter; compile only a prepared immutable RTL snapshot."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, '/mnt/e/PDS_CPU/D750_NPU_YOLO_20261018/dataflow/P125_GRAPH_FUSED_80/tools')
from p125_environment import tool_environment

assert os.name != "nt", "Launch through run_bottom_up_chain_batch.py for Windows leases and WSL dispatch"
R = Path('/mnt/e/PDS_CPU/D750_NPU_YOLO_20261018/dataflow/P125_GRAPH_FUSED_80')
ap = argparse.ArgumentParser()
ap.add_argument("--input-manifest", required=True, type=Path)
args = ap.parse_args()
manifest = args.input_manifest.resolve()
manifest.relative_to(R / "analysis")
batch = json.loads(manifest.read_text())
assert batch["simulation_profiles"] == ["nominal"]
assert all(hashlib.sha256(Path(row["path"]).read_bytes()).hexdigest() == row["sha256"] for row in batch["inputs"])
preflight = subprocess.run(["python3", str(R / "tools/check_p125_environment.py"), "--linux-internal"], capture_output=True, text=True)
assert preflight.returncode == 0, preflight.stdout + preflight.stderr
BASE = R / "tools/run_graph74.py"
assert hashlib.sha256(BASE.read_bytes()).hexdigest() == "d3730cb532cdfe4718c12075981b0d19d66ad2cc4036bca71e01fc0e89f525e8"
policy = json.loads((R / "CURRENT_EXECUTION_OVERRIDE.json").read_text(encoding="utf-8-sig"))
assert policy["active_simulation_profiles"] == ["nominal"] and not policy["run_stress_simulation"]
source = BASE.read_text()


def replace_once(before, after):
    global source
    assert source.count(before) == 1, before
    source = source.replace(before, after)


replace_once("os.environ['PATH']=':'.join(str(binpath(p,n).parent) for p,n in [('*-verilator-*','verilator'),('*-gnumake-*','make'),('*-gcc-wrapper-*','g++'),('*riscv*','riscv64-none-elf-gcc')])+':'+os.environ['PATH']", "os.environ.update(tool_environment())")
start = source.index("sources=[];included=[]")
end = source.index("flow=[", start)
source = source[:start] + '''sources=[Path(row['path']) for row in batch['inputs'] if row['role']=='rtl']
included=[Path(row['path']) for row in batch['inputs'] if row['role']=='include']
firmware=[Path(row['path']) for row in batch['inputs'] if row['role']=='firmware']
fw=firmware[0].parent
variant=batch['variant'];variant_files=[manifest]+[Path(row['path']) for row in batch['inputs'] if row['role']=='provenance']
''' + source[end:]
replace_once("flow=[Path(__file__),", "flow=[R/'tools/run_graph74.py',Path(__file__),R/'tools/p125_environment.py',R/'tools/check_p125_environment.py',R.parents[1]/'.npu-timing-mvp.json',R/'CURRENT_EXECUTION_OVERRIDE.json',")
# The canonical copier is project-relative; the MVP sits outside R and is
# frozen separately by the prepared provenance manifest.
source = source.replace("R.parents[1]/'.npu-timing-mvp.json',", "")
replace_once("for stress in [0,1]:", "for stress in [0]:")
replace_once("'-j','16'", "'-j','4'")
replace_once("'+incdir+'+str(base/'cpu/core'),'+incdir+'+str(base/'soc')", "*['+incdir+'+str(p) for p in sorted({p.parent for p in included})]")
replace_once("rec['variant']=variant;", "rec['prepared_source_manifest']=str(manifest);rec['prepared_source_manifest_sha256']=hashlib.sha256(manifest.read_bytes()).hexdigest();rec['environment_preflight']=json.loads(preflight.stdout);rec['simulation_profiles']=['nominal'];rec['stress_validation']='not_run_by_current_user_instruction';rec['variant']=variant;")
replace_once("m['cycle_gate_pass']=m['cycles']<=5336250", "m['cycle_gate_pass']=m['cycles']<=5329783")
replace_once("rec.update(result='pass',CPU74_function_pass=True,full74_function_pass=True,full74_pass=False,cycle_gate_pass=all(m['cycle_gate_pass'] for m in rec['measurements']))", "rec.update(result='pass_nominal_only',CPU74_nominal_function_pass=True,CPU74_function_pass=False,full74_function_pass=False,full74_pass=False,cycle_gate_pass=False,nominal_cycle_gate_pass=all(m['cycle_gate_pass'] for m in rec['measurements']),stress_validation='not_run_by_current_user_instruction')")

replace_once("R=Path(__file__).resolve().parents[1];F=R/'full74'", "R=Path('/mnt/e/PDS_CPU/D750_NPU_YOLO_20261018/dataflow/P125_GRAPH_FUSED_80');F=R/'full74'")
replace_once("os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:16])", "os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:4])")
replace_once("'cpu_mhz':170,'npu_mhz':100", "'cpu_mhz':125,'npu_mhz':100")
replace_once("Actual CPU170 dispatch of all74", "Selected v0.6.1 low-BRAM CPU125 dispatch of all74")
replace_once("m['cycle_gate_pass']=m['cycles']<=5329783", "m['cycle_gate_pass']=m['cycles']<=6123492")


replace_once("rec['CPU_window']='start through all CPU submissions/ACKs, final postprocessing and all CPU detection result checks; firmware footer excluded'", "rec['CPU_window']='After one-time program upload: start request through autonomous74, final postprocessing and CPU detection result checks; firmware footer excluded. Hardware start-to-post-done reported separately.'")
replace_once("Selected v0.6.1 low-BRAM CPU125 dispatch of all74", "Selected v0.6.1 unchanged CPU125 uploads one program; autonomous NPU74")
replace_once("m['useful_utilization']=4371456000/(1024*m['cycles'])", "m['program_upload']={k:int(x) for k,x in re.findall(r'(\\w+)=(\\d+)',next(line for line in txt.splitlines() if line.startswith('MICROPROGRAM_UPLOAD')))};m['useful_utilization']=4371456000/(1024*m['cycles'])")


replace_once("txt=execute([v/'sim',", "txt=execute([v/'sim','+APP_MHZ=200','+VIDEO=1',")
replace_once("rec['variant']=variant;", "rec['ddr_model']={'native_mhz':125,'data_width':256,'real_axi_cdc':True,'vendor_ddr_controller':False,'board_bandwidth_calibrated':False,'video_enabled':True,'legacy_stall_policy':True};rec['application_mhz']=200;rec['cpu_async_clock']=True;rec['variant']=variant;")


# Run the requested full74 once; prior local gates are source-bound in provenance.



replace_once("v=obj/str(stress);v.mkdir(exist_ok=True);shutil.copyfile(mems[0],v/'silu.mem');", "v=obj/str(stress);v.mkdir(exist_ok=True);shutil.copyfile(out/'firmware.memh',v/'firmware.memh');shutil.copyfile(mems[0],v/'silu.mem');")


replace_once("ref=R.parent/'P02_UPSTREAM/results/connected_reference.bin';model=R.parent/'P02_UPSTREAM/results/connected_model.hex'",
 "ref=R.parent/'P02_UPSTREAM/results/connected_reference.bin';model=next(Path(row['path']) for row in batch['inputs'] if row['role']=='model')")
replace_once("flow=[R/'tools/run_graph74.py',", "flow=[next(Path(row['path']) for row in batch['inputs'] if row['role']=='model'),R/'tools/run_graph74.py',")

replace_once("m['cycle_gate_pass']=m['cycles']<=6123492",
 "m['cycle_gate_pass']=m['cycles']<=int(batch['performance_cycles_max'])")

replace_once("mems=[R/'data/silu.mem',F/'rtl/post/cy_exp.mem',F/'rtl/post/cy_sigmoid.mem']",
 "mems=[Path(row['path']) for row in batch['inputs'] if row['role']=='memory']")
oracle_root=Path(batch['RGB565_oracle_directory'])
for name,digest in batch['RGB565_oracle_files'].items():
 assert hashlib.sha256((oracle_root/name).read_bytes()).hexdigest()==digest,name
replace_once("oracle_root=R.parent/'P124_ROLLING_POOL/data';oracle=read(oracle_root/'RAW_ORACLE.json')", "oracle_root=Path(batch['RGB565_oracle_directory']);oracle=read(oracle_root/'ORACLE.json')")
replace_once("ref=R.parent/'P02_UPSTREAM/results/connected_reference.bin';", "ref=oracle_root/'connected_reference.bin';")
replace_once("oracle_root/'RAW_ORACLE.json',R.parent/'P02_UPSTREAM/results/connected_post_reference.json'", "oracle_root/'ORACLE.json',oracle_root/'connected_post_reference.json',oracle_root/'camera565.bin'")
replace_once('f\'+DATA={R/"data/ingress"}\'', 'f\'+DATA={oracle_root}\',f\'+CAMERA565={oracle_root/"camera565.bin"}\'')

exec(compile(source, str(__file__), "exec"), globals())
