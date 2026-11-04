"""Bind the actual selected low-BRAM CPU/SoC and NPU to the independent74 bench."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
from adf_reuse import ROOT,BUILDS,sha,dump

P125=Path('E:/PDS_CPU/D750_NPU_YOLO_20261018/dataflow/P125_GRAPH_FUSED_80')
sys.path.insert(0,str(P125/'tools'))
from p125_environment import contract,linux_path
from p125_execution_lease import serial_lease
BASE=P125/'analysis/POST_NPU_CLOSURE_20261027/full74_c10_geometry_precompute'
ATTEMPT='r3'


def windows(p):
    assert p.startswith('/mnt/');return Path(p[5].upper()+':/'+p[7:])


def output(label):
    return P125/'analysis'/('NORMAL_CPU125_'+label+'_FULL74_'+ATTEMPT.upper())


def prepare(label):
    build=BUILDS/label
    inputs=json.loads((ROOT/'results'/label/'INPUTS.json').read_text())
    assert inputs['cpu_mhz']==125 and inputs['npu_mhz']==100
    assert all(sha(build/p)==h for p,h in inputs['input_hashes'].items())
    selected={}
    for p in re.findall(r'^add_design [{]([^}]+)',(build/'run.tcl').read_text(),re.M):
        p=Path(p)
        if p.suffix not in ['.sv','.v']:continue
        assert p.name not in selected,(p.name,selected.get(p.name),p)
        selected[p.name]=p
    # Header selection follows the actual synthesis include search order.
    includes={p.name:p for p in (build/'snapshot/source').rglob('*.vh')}
    out=output(label);out.mkdir(parents=True,exist_ok=False)
    rows=[];bound=[];changed=[];bench_changes=[]
    base=json.loads((BASE/'INPUT_MANIFEST.json').read_text())
    for row in base['inputs']:
        original=windows(row['path']);assert sha(original)==row['sha256'],original
        source=(selected.get(original.name,original) if row['role']=='rtl' else
                includes.get(original.name,original) if row['role']=='include' else original)
        dest=out/row['role']/original.name;dest.parent.mkdir(exist_ok=True)
        assert not dest.exists();shutil.copyfile(source,dest)
        if source!=original:bound.append(dict(name=source.name,role=row['role'],selected_from=str(source),sha256=sha(source)))
        if sha(source)!=row['sha256']:changed.append(dict(name=source.name,role=row['role'],before=row['sha256'],after=sha(source)))
        if original.name=='tb_graph74.sv':
            text=dest.read_text()
            for a,b in [('always #2.941176 ui_clk=~ui_clk;', 'always #4.000000 ui_clk=~ui_clk;'),
                        ('CPU_mhz=170 NPU_mhz=100','CPU_mhz=125 NPU_mhz=100')]:
                assert text.count(a)==1;text=text.replace(a,b);bench_changes.append(dict(before=a,after=b))
            assert text.count('170_000_000')==2;text=text.replace('170_000_000','125_000_000')
            bench_changes.append(dict(before='UART_CLOCK_HZ/SD_CLOCK_HZ170_000_000',after='125_000_000'))
            dest.write_text(text)
        rows.append(dict(row,path=linux_path(dest),sha256=sha(dest),previous_sha256=row['sha256'],selected_from=str(source)))
    # v0.6.1 adds these real peripheral dependencies to the older canonical
    # CPU shell. R2 lint retained the three missing-module errors; bind the
    # existing synthesized implementations rather than stub them out.
    for name in ['soc_machine_timer.v','soc_touch_irq.v','soc_irq_controller.v']:
        source=selected[name];dest=out/'rtl'/name
        assert not dest.exists();shutil.copyfile(source,dest)
        bound.append(dict(name=name,role='rtl',selected_from=str(source),sha256=sha(source)))
        rows.append(dict(path=linux_path(dest),role='rtl',sha256=sha(dest),selected_from=str(source),new_selected_dependency=True))
    # Use the audited nominal adapter, with an explicit changed-frequency
    # performance gate rather than inheriting CPU170's exact cycle count.
    runner=(P125/'tools/run_graph74_nominal_bottom_up.py').read_text()
    runner=runner.replace('from p125_environment import tool_environment',
        'sys.path.insert(0, '+repr(linux_path(P125/'tools'))+')\nfrom p125_environment import tool_environment')
    runner=runner.replace('R = Path(__file__).resolve().parents[1]', 'R = Path('+repr(linux_path(P125))+')')
    anchor='exec(compile(source, str(__file__), "exec"), globals())'
    assert runner.count(anchor)==1
    add="""
replace_once("R=Path(__file__).resolve().parents[1];F=R/'full74'", "R=Path(%r);F=R/'full74'")
replace_once("os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:16])", "os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:4])")
replace_once("'cpu_mhz':170,'npu_mhz':100", "'cpu_mhz':125,'npu_mhz':100")
replace_once("Actual CPU170 dispatch of all74", "Selected v0.6.1 low-BRAM CPU125 dispatch of all74")
replace_once("m['cycle_gate_pass']=m['cycles']<=5329783", "m['cycle_gate_pass']=m['useful_utilization']>=0.80")
""" % linux_path(P125)
    runner=runner.replace(anchor,add+'\n'+anchor)
    runfile=out/'runner.py';runfile.write_text(runner)
    for p in [Path(__file__),ROOT/'results'/label/'INPUTS.json',ROOT/'results'/label/'SOURCE_AUDIT.json',runfile]:
        dest=out/'provenance'/p.name;dest.parent.mkdir(exist_ok=True)
        shutil.copyfile(p,dest);rows.append(dict(path=linux_path(dest),role='provenance',sha256=sha(dest),original=str(p)))
    dump(out/'INPUT_MANIFEST.json',dict(schema='p125.immutable_full74_batch.v1',variant='normal_cpu125_'+label.lower()+'_'+ATTEMPT,
        simulation_profiles=['nominal'],inputs=rows,label=label,cpu_mhz=125,npu_mhz=100,
        bound_selected_sources=bound,changed_sources=changed,bench_changes=bench_changes,
        performance_gate='Measured useful utilization>=80%; CPU frequency reduction explicitly authorized. No inherited CPU170 exact-cycle claim.',
        scope='Actual selected CPU/AXI/cache/low-BRAM Boot/NPU sources in independent74 DDR workload bench. Excludes live HDMI/LCD/SD/UART/physical PHY/board qualification.',
        baseline_manifest_sha256=sha(BASE/'INPUT_MANIFEST.json'),runner_sha256=sha(runfile),full_soc_board_qualification=False))
    dump(ROOT/'results'/label/'CPU125_FULL74_INPUT.json',dict(manifest=str(out/'INPUT_MANIFEST.json'),sha256=sha(out/'INPUT_MANIFEST.json'),bound_source_count=len(bound)))
    print(json.dumps(dict(manifest=str(out/'INPUT_MANIFEST.json'),bound=len(bound),changed=changed,bench_changes=bench_changes)))


def run(label):
    out=output(label);manifest=out/'INPUT_MANIFEST.json'
    m=json.loads(manifest.read_text());assert sha(out/'runner.py')==m['runner_sha256']
    assert all(sha(windows(r['path']))==r['sha256'] for r in m['inputs'])
    with serial_lease(simulation=True):
        cmd=['wsl.exe','-d',contract()['wsl_distribution'],'--','python3',linux_path(out/'runner.py'),'--input-manifest',linux_path(manifest)]
        with (out/'launcher.log').open('w') as f:
            rc=subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT,timeout=3600).returncode
    dump(out/'LAUNCH_RESULT.json',dict(exit_code=rc,command=cmd,log_sha256=sha(out/'launcher.log')))
    assert rc==0,out/'launcher.log'
    review(label)


def review(label):
    out=output(label);m=json.loads((out/'INPUT_MANIFEST.json').read_text());digest=sha(out/'INPUT_MANIFEST.json')
    matches=[p for p in (P125/'results').glob('*_graph74_'+m['variant']+'/RESULT.json') if json.loads(p.read_text()).get('prepared_source_manifest_sha256')==digest]
    assert len(matches)==1,matches
    p=matches[0];r=json.loads(p.read_text());assert r['result']=='pass_nominal_only' and r['CPU74_nominal_function_pass']
    assert r['cpu_mhz']==125 and r['npu_mhz']==100
    for row in m['inputs']:
        assert sha(windows(row['path']))==row['sha256']
        if row['role']!='provenance':assert r['source_sha256'][row['path']]==row['sha256']
    for row in m['bound_selected_sources']:
        assert sha(Path(row['selected_from']))==row['sha256']
    for record in r['runs']:assert record['exit_code']==0 and sha(p.parent/record['log'])==record['sha256']
    v=r['measurements'][0];assert v['CPU_mhz']==125 and v['NPU_mhz']==100
    result=dict(label=label,status='nominal_function_pass',result=str(p),result_sha256=sha(p),manifest_sha256=digest,
        cpu_mhz=125,npu_mhz=100,measured_cycles=v['cycles'],useful_utilization=v['useful_utilization'],
        efficiency_gate_pass=v['cycle_gate_pass'],measurements=v,selected_source_count=len(m['bound_selected_sources']),
        exact_selected_cpu_and_npu=True,scope=m['scope'],physical_qualified=False,promoted=False)
    dump(ROOT/'results'/label/'CPU125_FULL74_REVIEW.json',result);dump(out/'REVIEW.json',result)
    print(json.dumps(result,ensure_ascii=False))


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('action',choices=['prepare','run','review']);p.add_argument('--label',required=True);p.add_argument('--attempt',default=ATTEMPT)
    a=p.parse_args();ATTEMPT=a.attempt;globals()[a.action](a.label)
