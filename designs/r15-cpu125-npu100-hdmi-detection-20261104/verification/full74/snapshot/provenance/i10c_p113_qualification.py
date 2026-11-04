"""Qualify the repaired, RAM-capacity-preserving B16 combination."""
import argparse
from pathlib import Path
import re
import shutil

import i10c_p112_b16_repair as repair
import i10c_p111_combined as combined
from npu_resource_screen_common import context_wrapper
from run_sppf_stream_exact import parse_snr

q,c=repair.q,repair.c
OUT=repair.old.ROOT/'P113_B16_QUALIFICATION_R1'


def configure():
    repair.old.OUT=repair.OUT
    combined.OUT=OUT;combined.SIM=q.P125/'analysis/P113_B16_COMBINED_R1';combined.EP=OUT/'endpoint'
    combined.EXTRA_PROVENANCE={
        Path(__file__).name:Path(__file__),Path(repair.__file__).name:Path(repair.__file__),
        Path(repair.old.__file__).name:Path(repair.old.__file__),
        'p112_schema.json':repair.OUT/'SCHEMA.json',
        'p112_descriptor_audit.json':repair.OUT/'DESCRIPTOR_AUDIT.json',
        'p112_manifest.json':repair.OUT/'INPUT_MANIFEST.json'}


def reuse():
    for gate in ['activation','raster_reader','shared','residual']:
        current=repair.OUT/'local'/gate
        prior='P110_B16_INTEGRATION_R1' if gate in ['activation','raster_reader'] else 'P112_B16_REPAIR_R2'
        parent=repair.old.ROOT/prior/'local'/gate
        assert not (current/'RESULT.json').exists()
        now=q.read(current/'INPUT_MANIFEST.json');old=q.read(parent/'INPUT_MANIFEST.json')
        assert {Path(p).name:d for p,d in now['files'].items()}=={Path(p).name:d for p,d in old['files'].items()}
        assert q.read(parent/'RESULT.json')['passed']
        q.save(current/'RESULT.json',dict(timestamp=q.now(),passed=True,same_source_reuse=True,
            manifest_sha256=q.sha(current/'INPUT_MANIFEST.json'),parent=str(parent/'RESULT.json'),
            parent_result_sha256=q.sha(parent/'RESULT.json'),all_module_testbench_hashes_identical=True))
    print(dict(unchanged_local_gates_reused=True),flush=True)


def prepare_synth():
    suite=repair.OUT/'synth';suite.mkdir(exist_ok=False)
    cases=[('mirror','p107_linear_mirror',['p107_linear_mirror.sv']),
        ('shared','p109_shared_mirrors',['p125_feature_mirror_packets_external.sv','p125_mirror_storage_pool.sv']),
        ('residual','p125_residual_ddr',['p125_residual_ddr.sv'])]
    for name,module,names in cases:
        d=suite/name;d.mkdir();(d/'build').mkdir()
        sources=[repair.OUT/'rtl'/n for n in names]
        if name=='shared':sources.append(repair.OUT/'local/shared/top.sv')
        raw=sources[-1 if name=='shared' else 0].read_text()
        if name=='residual':raw=raw[:raw.index('// A-prefetch')]
        wrapper=context_wrapper(raw,module,'p113_'+name,
            ' #(.BLOCK(16))' if name=='mirror' else '')
        wrapper=re.sub(r' \(\* syn_preserve=1 \*\)logic ([^;]+q_\w+);',r' logic \1;',wrapper)
        (d/'wrapper.sv').write_text(wrapper,encoding='ascii')
        if name=='shared':
            # Use the exact preceding fixture's port/register convention.
            wrapper=(repair.old.ROOT/'P109_SHARED_BLOCK_R4/b16/wrapper.sv').read_text()
            (d/'wrapper.sv').write_text(wrapper,encoding='ascii')
        top='p109_shared_context' if name=='shared' else 'p113_'+name
        (d/'module.fdc').write_text('create_clock -name {clk} -period {10} -waveform {0 5} [get_ports {clk}]\n',encoding='ascii')
        shutil.copyfile(repair.OUT/'silu.mem',d/'silu.mem');shutil.copyfile(repair.OUT/'silu.mem',d/'build/silu.mem')
        flow=['set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676','set_option max_threads 4']
        flow+=['add_design {'+p.as_posix()+'} -library work' for p in sources+[d/'wrapper.sv']]
        flow+=['add_constraint {'+(d/'module.fdc').as_posix()+'}',
            'set_option -options {compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]',
            'compile -top_module '+top+' -verilog_standard SystemVerilog -force_to_run',
            'synthesize -ads -fanout_guide 64 -max_path 100 -nworst 1 -retiming -report_logic_level_distribution','save_project']
        (d/'run.tcl').write_text('\n'.join(flow)+'\n',encoding='ascii')
        q.save(d/'INPUT_MANIFEST.json',dict(top=top,threads=4,files={str(p):q.sha(p) for p in sources+[d/'wrapper.sv',d/'module.fdc',d/'run.tcl']},
            source_manifest_sha256=q.sha(repair.OUT/'INPUT_MANIFEST.json')))


def synth_local(name):
    d=repair.OUT/'synth'/name;m=q.read(d/'INPUT_MANIFEST.json')
    for p,h in m['files'].items():assert q.sha(Path(p))==h,p
    assert not (d/'PROCESS.json').exists()
    with c.serial_lease():
        proc=c.run([c.contract()['required_tools']['pds_shell'],'-work_dir',d/'build',
            '-project_name','P113_'+name,'-file',d/'run.tcl'],d,d/'pds.log',timeout=2400)
    q.save(d/'PROCESS.json',proc)
    log=(d/'pds.log').read_text(errors='replace')
    assert proc['exit_code']==0 and re.search(r'Executing : synthesize .* successfully\.',log),log[-5000:]
    assert not re.search(r'^\s*(E:|ERROR\b)|unresolved|Cannot open specified data file',log,re.M|re.I)
    snr=d/'build/prj_tasks/syn_1/synthesize'/(m['top']+'.snr')
    metrics=parse_snr(snr)
    q.save(d/'RESULT.json',dict(timestamp=q.now(),metrics=metrics,stage='post_synthesis_registered_context',
        input_manifest_sha256=q.sha(d/'INPUT_MANIFEST.json'),snr_sha256=q.sha(snr),physical=False,promoted=False))
    print(dict(module=name,metrics=metrics),flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('action',choices=['reuse','prepare_synth','synth_local','prepare','full','synth','verify'])
    parser.add_argument('--module',default='mirror');args=parser.parse_args();configure()
    if args.action=='synth_local':synth_local(args.module)
    elif args.action in ['prepare','full','synth','verify']:getattr(combined,args.action)()
    else:globals()[args.action]()
