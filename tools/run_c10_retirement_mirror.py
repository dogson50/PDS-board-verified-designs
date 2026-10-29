"""Actual prefix-op1 retirement/mirror pressure propagation, bounded and isolated."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess

import run_c10_retirement_cadence as cadence
from run_c10_boot_placement import REPO, read, write, sha
from run_c10_sd_cpu import wsl
from modelsim_result_gate import result_gate

ROOT=cadence.ROOT
OUT=ROOT/'retirement_mirror_r1'
EVIDENCE=REPO/'evidence/C10_RETIREMENT_MIRROR_20261030'
MARKER='RETIREMENT_MIRROR_PASS'


def identity():
    manifest=read(OUT/'PREPARED.json')
    for path,digest in manifest['source_sha256'].items():
        if sha(Path(path))!=digest:raise RuntimeError('source changed '+path)
    if sha(OUT/'silu.mem')!=manifest['silu_sha256']:raise RuntimeError('ROM changed')
    return manifest


def prepare():
    previous=read(cadence.EVIDENCE/'RESULT.json')
    if not previous['status'].startswith('PASS_PREFIX'):raise RuntimeError('cadence diagnostic required')
    manifest=read(ROOT/'full74/PREPARED.json')
    lookup={Path(p).name:Path(p) for p in manifest['rtl_inputs_sha256']}
    production=[lookup[n] for n in ['p125_retire_pixels.sv','p125_feature_mirror_packets_external.sv','p125_mirror_storage_pool.sv']]
    for p in production:
        if sha(p)!=manifest['rtl_inputs_sha256'][str(p)]:raise RuntimeError('qualified production source changed')
    OUT.mkdir(exist_ok=False)
    for name in ['pool.sv','monitor.sv','silu.mem']:shutil.copy2(cadence.OUT/name,OUT/name)
    sources=[*production,OUT/'pool.sv',OUT/'monitor.sv',REPO/'tests/tb_c10_retirement_mirror.sv']
    write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_PASS','source_sha256':{str(p):sha(p) for p in sources},
        'silu_sha256':sha(OUT/'silu.mem'),'prior_result_sha256':sha(cadence.EVIDENCE/'RESULT.json'),
        'scope':'Unmodified production retirement PIXELS25600 MODE1, actual mirror H160/W160/G2, actual retirement/mirror storage; synthetic source cadence144/288, legal finite packet-output hold. No Compute/CPU/DDR/Full74/physical qualification.',
        'assertions':'Original runtime bank monitor unchanged; additional independent pixel and TILE4 packet data/address/flush/last/stall/reset checks. No original Full74 assertion change.',
        'hypothesis':'Output hold fills both real mirror slots, blocks retirement and exercises overlap when packet consumption resumes; average DDR stalls need not reach this interface.',
        'budget':'120s each compile/run,1.2M clocks, four fixed cases, no PDS/Full74 or stall sweep.'})


def simulate(tool):
    manifest=identity();out=OUT/(tool if tool in ['verilator_noopt','verilator_visibility'] else tool+'_r2');out.mkdir(exist_ok=False)
    shutil.copy2(OUT/'silu.mem',out/'silu.mem')
    sources=list(manifest['source_sha256'])
    if tool=='modelsim':
        model=Path('A:/modletech64_2020.4/win64');ini=out/'modelsim.ini'
        ini.write_text('[Library]\nwork = '+(out/'work').as_posix()+'\n')
        cadence.step(out,'library',[model/'vlib.exe','work'])
        cadence.step(out,'compile',[model/'vlog.exe','-sv','-modelsimini',ini,*sources])
        command=[model/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop','work.tb_c10_retirement_mirror',
                 '-do',result_gate(MARKER,out/'qualification.done')]
    else:
        cadence.step(out,'compile',['wsl','-d','Ubuntu-A','--','verilator','--binary','--timing','-Wno-fatal',
            *(['-O0'] if tool=='verilator_noopt' else []),
            *(['--public-flat-rw'] if tool=='verilator_visibility' else []),
            '--top-module','tb_c10_retirement_mirror','-j','4','--Mdir',wsl(out/'obj'),'-o','sim',*[wsl(p) for p in sources]])
        command=['wsl','-d','Ubuntu-A','--cd',wsl(out),'--','./obj/sim']
    old_marker=cadence.MARKER
    try:
        cadence.MARKER=MARKER
        cadence.step(out,'simulate',command,MARKER)
    finally:cadence.MARKER=old_marker


def archive():
    manifest=identity();tools={};EVIDENCE.mkdir(exist_ok=True)
    keys=['gap','consumer_hold','outputs','packets','accepted','overlap','hold','checks','stalls','packet_stalls','first_block','release']
    for tool in ['modelsim','verilator']:
        out=OUT/(tool+'_r2');row=read(out/'simulate.json');text=(out/'simulate.log').read_text(errors='replace')
        matches=re.findall(r'RETIRE_MIRROR_CASE '+r'\s+'.join(k+r'=(\d+)' for k in keys),text)
        tools[tool]={'run':row,'cases':[dict(zip(keys,map(int,v))) for v in matches]}
        for p in [*out.glob('*.json'),*out.glob('*.log')]:shutil.copy2(p,EVIDENCE/(tool+'_'+p.name))
    for name in ['pool.sv','monitor.sv','PREPARED.json']:shutil.copy2(OUT/name,EVIDENCE/name)
    earlier={}
    for tool in ['modelsim','verilator']:
        target=EVIDENCE/'earlier_posedge_scoreboard'/tool;target.mkdir(parents=True,exist_ok=True)
        for p in [*(OUT/tool).glob('*.json'),*(OUT/tool).glob('*.log')]:
            shutil.copy2(p,target/p.name);earlier[str(p.relative_to(OUT))]=sha(p)
    for name in ['failed_posedge_scoreboard_tb.sv','PREPARED_before_sampling_fix.json']:
        shutil.copy2(OUT/name,EVIDENCE/name);earlier[name]=sha(OUT/name)
    noopt=OUT/'verilator_noopt'
    for p in [*noopt.glob('*.json'),*noopt.glob('*.log')]:shutil.copy2(p,EVIDENCE/('verilator_noopt_'+p.name))
    generated={str(p):sha(p) for p in (OUT/'verilator_r2/obj').iterdir() if p.suffix in ['.cpp','.h','.a']}
    versions={}
    for name,command in [('verilator',['wsl','-d','Ubuntu-A','--','verilator','--version']),
                         ('modelsim',['A:/modletech64_2020.4/win64/vlog.exe','-version'])]:
        versions[name]=subprocess.run(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=15).stdout.decode(errors='replace')
    passed=(all(v['run']['status']=='PASS' and len(v['cases'])==4 for v in tools.values())
            and tools['modelsim']['cases']==tools['verilator']['cases'])
    result={'status':'PASS_ACTUAL_RETIREMENT_MIRROR_BACKPRESSURE_NOT_FULL74' if passed else 'PAUSED_CROSS_TOOL_FIRST_PIXEL_MISMATCH',
        'scope':manifest['scope'],
        'tools':tools,'source_sha256':manifest['source_sha256'],'original_full74_failure_retained':True,
        'earlier_sources_logs_sha256':earlier,'full74_soc_place_qualified':False,
        'tools_versions':versions,'verilator_noopt':read(noopt/'simulate.json'),
        'generated_model_external_sha256':generated,
        'read_only_observer':{'status':'OBSERVATION_ONLY_NOT_TEST_PASS','source_sha256':sha(REPO/'tests/c10_retirement_mirror_observe.cpp'),
            'log':'verilator_observe_write.log','input_first_qword':'4d42372c21160b00','canonical_wd0':'0000000000000000',
            'first_fault':'Correct source quant/activation with active physical write enables, but canonical write bundle remains zero before RAM. Read data and first pixel therefore zero; scoreboard edge change and-O0 do not fix it.',
            'generated_code':'canonical wd[0] assignment observed only in settle function of retained generated C++; unresolved dependency/sensitivity issue. Production RTL error versus compiler/context issue not conclusively classified.'},
        'failure_scope':'ModelSim actual-chain four cases PASS; Verilator first-pixel data FAIL at both scoreboard edges and-O0. Read-only harness reuses the same failed compiled RTL archive and stops before the known fatal; its process success is not a protocol or data PASS.',
        'decision':'Pause after the bounded sampling diagnostic. Preserve generated C++, linked executables and exact reproducer. No Full74/SoC synthesis/Place/Route or changed production RTL. Actual-chain overlap is ModelSim-only evidence, not cross-tool qualification.'}
    write(OUT/'RESULT.json',result);write(EVIDENCE/'RESULT.json',result)
    print(result['status'],flush=True)


def repair_sampling():
    manifest=read(OUT/'PREPARED_before_sampling_fix.json')
    tb=REPO/'tests/tb_c10_retirement_mirror.sv'
    old=(OUT/'failed_posedge_scoreboard_tb.sv').read_text()
    expected=old.replace('  if(cycle>1200000)$fatal(1,"retirement mirror budget");',
        '  if(cycle>1200000)$fatal(1,"retirement mirror budget");\n end\n'+
        ' // Sources change only at negedge; sample stable bundles before the next transfer.\n'+
        ' always@(negedge clk)begin\n  #2;').replace(
        'wait(done&&mirror_done);@(negedge clk);#1;','wait(done&&mirror_done);@(negedge clk);#3;').replace(
        'reset_case();repeat(5)@(negedge clk);#1;','reset_case();repeat(5)@(negedge clk);#3;')
    if sha(OUT/'failed_posedge_scoreboard_tb.sv')!=manifest['source_sha256'][str(tb)] or expected!=tb.read_text():
        raise RuntimeError('sampling repair changed more than test scoreboard scheduling')
    manifest['source_sha256'][str(tb)]=sha(tb)
    manifest['sampling_diagnostic']='Only scoreboard sampling moved from active posedge to negedge+2ns after all stimulus settles, before next transfer; final snapshots after+3ns. Original production monitor remains unchanged. Original ModelSim PASS/Verilator first-pixel FAIL and source retained; no data/assertion changes.'
    write(OUT/'PREPARED.json',manifest)


def observe():
    identity();out=OUT/'verilator_r2';obj=out/'obj'
    command=['wsl','-d','Ubuntu-A','--','g++','-std=c++20','-fcoroutines','-I'+wsl(obj),
        '-I/usr/share/verilator/include','-I/usr/share/verilator/include/vltstd',
        wsl(REPO/'tests/c10_retirement_mirror_observe.cpp'),wsl(obj/'Vtb_c10_retirement_mirror__ALL.a'),
        *[wsl(obj/(n+'.o')) for n in ['verilated','verilated_timing','verilated_threads']],
        '-pthread','-latomic','-o',wsl(out/'observe_write')]
    cadence.step(out,'observe_write_link',command)
    cadence.step(out,'observe_write',['wsl','-d','Ubuntu-A','--cd',wsl(out),'--','./observe_write'])


def archive_visibility():
    manifest=identity();target=EVIDENCE/'VISIBILITY_CONTROL.json'
    if target.exists():raise RuntimeError('immutable visibility control')
    keys=['gap','consumer_hold','outputs','packets','accepted','overlap','hold','checks','stalls','packet_stalls','first_block','release']
    rows={}
    for name,out in [('modelsim',OUT/'modelsim_r2'),('verilator_visible',OUT/'verilator_visibility')]:
        row=read(out/'simulate.json');text=(out/'simulate.log').read_text(errors='replace')
        matches=re.findall(r'RETIRE_MIRROR_CASE '+r'\s+'.join(k+r'=(\d+)' for k in keys),text)
        if row['status']!='PASS' or len(matches)!=4:raise RuntimeError('complete actual chain needed')
        rows[name]={'run':row,'cases':[dict(zip(keys,map(int,v))) for v in matches]}
        if name=='verilator_visible':
            for p in [*out.glob('*.json'),*out.glob('*.log')]:shutil.copy2(p,EVIDENCE/('visibility_'+p.name))
    # Absolute diagnostic timestamps are reported separately, never claimed cycle-equivalent.
    checked=[k for k in keys if k!='first_block']
    for old,new in zip(rows['modelsim']['cases'],rows['verilator_visible']['cases']):
        if any(old[k]!=new[k] for k in checked):raise RuntimeError('functional/port/traffic counts differ')
    mini={}
    for label in ['canonical_min_r1','canonical_min_visibility_r1']:
        source=ROOT/label;archive_dir=EVIDENCE/label;archive_dir.mkdir(exist_ok=False)
        for p in [source/'RESULT.json',source/'INPUTS.json',*source.glob('*/*.json'),*source.glob('*/*.log')]:
            suffix=p.relative_to(source);dest=archive_dir/suffix;dest.parent.mkdir(exist_ok=True)
            shutil.copy2(p,dest)
        mini[label]=read(source/'RESULT.json')
    result={'status':'PASS_SAME_SOURCE_MODELSIM_VERILATOR_VISIBLE_ACTUAL_CHAIN_NOT_FULL74',
        'scope':manifest['scope'],'tools':rows,'source_sha256':manifest['source_sha256'],
        'comparison_keys':checked,'data_protocol_port_assertions_unchanged':True,
        'absolute_observer_first_block_stamp_deltas':[n['first_block']-o['first_block'] for o,n in zip(rows['modelsim']['cases'],rows['verilator_visible']['cases'])],
        'observer_scope':'The two held cases differ by1 clock in first blocked timestamp, while all data/port/traffic/overlap/hold/stall/check/release counts agree. No absolute timestamp or cycle-equivalence PASS claim.',
        'minimal_encoding_controls':mini,'original_failed_result_sha256':sha(EVIDENCE/'RESULT.json'),
        'full74_soc_place_qualified':False,
        'decision':'Signal visibility isolates Verilator dependency optimization for this test context without changing RTL/stimulus/assertions. Only directed functional qualification; retain default/-O0 failures. A new causal full-system prefix probe is allowed; not another blind Full74.'}
    write(target,result);print(result['status'],flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage',choices=['prepare','repair_sampling','modelsim','verilator','verilator_noopt','verilator_visibility','archive','archive_visibility','observe'])
    args=parser.parse_args()
    if args.stage in ['modelsim','verilator','verilator_noopt','verilator_visibility']:simulate(args.stage)
    else:globals()[args.stage]()
