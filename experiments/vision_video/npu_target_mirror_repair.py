"""Isolate the captured TILE4 tail-memory mapping fault before any SoC build."""
import argparse
import re
import subprocess
from pathlib import Path

import prepare_npu_target as target

OUT=target.BASE/'npu_target_mirror_repair_20261102_r1'
FROZEN=target.BASE/'rc2_video_diag_r1'
LIB=Path('A:/pango/PDS_2025.2-ads/arch/vendor/pango/verilog/simulation')


def step(label,command,budget=180,cwd=None):
    run=subprocess.run([str(v) for v in command],capture_output=True,timeout=budget,cwd=cwd)
    for suffix,data in [('stdout',run.stdout),('stderr',run.stderr)]:
        (OUT/(label+'.'+suffix)).write_bytes(data)
    result=dict(command=[str(v) for v in command],exit_code=run.returncode)
    target.write(OUT/(label+'.json'),result)
    print(label,run.returncode,repr(run.stdout[-600:]),repr(run.stderr[-300:]),flush=True)
    assert run.returncode==0,label
    return result


def prepare():
    OUT.mkdir(exist_ok=False)
    source=FROZEN/'source/p125_ingress_mirrors.sv'
    original=source.read_text('utf-8-sig')
    old='localparam WORDS=(p+1)*1024>HALF?HALF-p*1024:1024,SAW=$clog2(WORDS);'
    assert original.count(old)==1
    fixed=original.replace(old,
        '// Keep parity tails in separate 1024-word macros; captured hardware\n'
        '    // corrupts odd-pixel upper lanes in the inferred merged72-bit tail.\n'
        '    localparam WORDS=1024,SAW=$clog2(WORDS);')
    (OUT/'p125_ingress_mirrors.sv').write_text(fixed,'utf-8')
    target.write(OUT/'PREPARED.json',dict(status='ISOLATED_MAPPING_REPAIR_NOT_BOARD',
        original_sha256=target.sha(source),fixed_sha256=target.sha(OUT/source.name),
        baseline_bitstream='39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b',
        cause='Captured odd pixels in final physical512-word segment have upper14 bits of preceding even pixel; original RTL reader/ingress and actual W0/resize match. Original mapped72bit shared parity tail is suspect; no claim of generic arithmetic failure.',
        delta='Pad inferred parity tail depth512to1024 to prevent72bit shared parity macro;no logical address/data/timing-cycle changes'))


def test():
    for version in ['original','fixed']:
        source=FROZEN/'source/p125_ingress_mirrors.sv' if version=='original' else OUT/'p125_ingress_mirrors.sv'
        step(version+'_compile',['wsl','-d','Ubuntu-A','--','verilator','--cc','--exe','--build',
            '--assert','-Wno-fatal','-j','2','--top-module','tb_npu_target_mirror',
            '--Mdir',target.wsl(OUT/version),target.wsl(source),
            target.wsl(target.HERE/'tb_npu_target_mirror.sv'),target.wsl(target.HERE/'npu_target_mirror.cpp')])
        step(version+'_test',['wsl','-d','Ubuntu-A','--',target.wsl(OUT/version/'Vtb_npu_target_mirror'),
            target.wsl(target.OUT/'input_tile.bin')])


def synth():
    import sys
    sys.path.insert(0,str(target.HERE.parent/'vision_closure'))
    from implementation import no_other_heavy
    no_other_heavy()
    out=OUT/'module_synth';out.mkdir(exist_ok=False)
    wrapper=(target.HERE/'tb_npu_target_mirror.sv').read_text('utf-8').replace('tb_npu_target_mirror','target_mirror')
    (out/'target_mirror.sv').write_text(wrapper,'utf-8')
    tcl='''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
add_design {%s} -library work
add_design {%s} -library work
set_option -options {top_module target_mirror top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1}} [get_filesets design_1]
launch_tasks [get_tasks syn_1] -to_action synthesize
if {[catch {wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 5} message]} {stop_flow;error $message}
puts "TARGET_MIRROR_SYNTH_COMPLETE"
exit
'''%((out/'mirror.pds').as_posix(),(OUT/'p125_ingress_mirrors.sv').as_posix(),(out/'target_mirror.sv').as_posix())
    (out/'synth.tcl').write_text(tcl,'utf-8')
    step('module_synth',['A:/pango/PDS_2025.2-ads/bin/pds.exe','-file',out/'synth.tcl'],360)
    vm=out/'prj_tasks/syn_1/synthesize/target_mirror_syn.vm'
    text=vm.read_text('utf-8-sig')
    widths=re.findall(r'\.DATA_WIDTH_A\((\d+)\)',text)
    assert '72' not in widths,widths
    target.write(OUT/'MAPPED.json',dict(status='PASS_NO72BIT_PARITY_TAIL_MAPPING_NOT_SOC_STA',
        netlist_sha256=target.sha(vm),data_width_a=widths))
    print('PASS_MAPPING',widths,flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=['prepare','test','synth'])
    globals()[parser.parse_args().action]()
