"""R17 audits R16's exact frontend in every existing native weight/bias suite."""
import argparse
from pathlib import Path
import re
import shutil
import time

import dma_qos_optimize as q
import resource_frontend_native_audit_r2 as models
import resource_goal31_packet_combined as packet
import resource_goal31_weight_mapped as gate
import resource_goal31_window as goal
import s46_timing_candidates as serial
from npu_post_math_screen import execute
from run_sppf_stream_exact import parse_snr

ROOT = Path('E:/PDS_CPU/R31/R17')
OUT = goal.OUT/'R17_PACKET_WEIGHT_NATIVE'
SEED = goal.OUT/'R09_WEIGHT_BRAM/mapped_native/combined_r2'
TOP = gate.TOP


def verify(directory):
    manifest = q.read(directory/'INPUT_MANIFEST.json')
    for name, digest in manifest['files'].items():
        assert q.sha(directory/name) == digest, name
    return manifest


def prepare():
    goal.deadline()
    assert not ROOT.exists()
    packet.configure()
    source = packet.packet.verify('low14')
    seed = verify(SEED)
    seed_result = q.read(SEED/'RESULT.json')
    assert seed_result['passed']
    assert seed_result['input_manifest_sha256'] == q.sha(SEED/'INPUT_MANIFEST.json')
    (ROOT/'rtl').mkdir(parents=True)
    (ROOT/'build').mkdir()
    for name in ['p125_graph74_frontend.sv', 'p125_post_stream.sv']:
        shutil.copyfile(source/'rtl'/name, ROOT/'rtl'/name)
    wrapper = (packet.PARENT.parent.parent/'R13/quad_packed9/wrapper.sv').read_text()
    wrapper = q.one(wrapper, '.BOUND_B(1)) dut(.*);',
        ".BOUND_B(1),.PACKET_METADATA(1)) dut(.packet_meta_wd('0),.packet_meta_rd(),.*);")
    (ROOT/'wrapper.sv').write_text(wrapper)
    shutil.copyfile(packet.ROOT/'low14/module.fdc', ROOT/'module.fdc')
    for directory in [ROOT, ROOT/'build']:
        shutil.copyfile(source/'silu.mem', directory/'silu.mem')
    flow = ['set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676', 'set_option max_threads 4']
    flow += ['add_design {'+path.as_posix()+'} -library work' for path in [*sorted((ROOT/'rtl').glob('*.sv')),ROOT/'wrapper.sv']]
    flow += ['add_constraint {'+(ROOT/'module.fdc').as_posix()+'}',
        'set_option -options {compiler_directives {SYNTHESIS=1}} [get_filesets design_1]',
        'compile -top_module '+TOP+' -verilog_standard SystemVerilog -force_to_run',
        'synthesize -ads -fanout_guide 64 -max_path 1000 -nworst 20 -retiming -report_logic_level_distribution', 'save_project']
    (ROOT/'run.tcl').write_text('\n'.join(flow)+'\n')
    shutil.copyfile(__file__, ROOT/'launcher.py')
    q.save(ROOT/'INPUT_MANIFEST.json', dict(timestamp=q.now(),top=TOP,threads=4,
        files={p.relative_to(ROOT).as_posix():q.sha(p) for p in ROOT.rglob('*') if p.is_file()},
        source_manifest_sha256=q.sha(source/'INPUT_MANIFEST.json'),
        source_files={name:q.sha(source/'rtl'/name) for name in ['p125_graph74_frontend.sv','p125_post_stream.sv']},
        seed_manifest_sha256=q.sha(SEED/'INPUT_MANIFEST.json'),seed_result_sha256=q.sha(SEED/'RESULT.json'),
        native_scope='Exact R16 frontend with PACKET_METADATA=1 and zero metadata input; independent nonzero metadata/capacity/fence gate remains R16 composite. Original weight/bias/A/packet native suite and oracle unchanged.',
        qualification='Native semantics only; different functional wrappers are not a comparable PPA claim.',
        full74=False,physical=False,promoted=False))


def synth():
    goal.deadline()
    manifest = verify(ROOT)
    packet.configure()
    source = packet.packet.verify('low14')
    assert manifest['source_manifest_sha256'] == q.sha(source/'INPUT_MANIFEST.json')
    assert q.read(source/'FUNCTION_RESULT.json')['passed']
    assert q.read(source/'NEGATIVE_RESULT.json')['passed']
    assert not (ROOT/'PROCESS.json').exists()
    with serial.serial_lease():
        process = execute([serial.contract()['required_tools']['pds_shell'],'-work_dir',ROOT/'build',
            '-project_name','R31_PACKET_WEIGHT_NATIVE','-file',ROOT/'run.tcl'],ROOT,ROOT/'pds.log',timeout=7200)
    q.save(ROOT/'PROCESS.json',process)
    text = (ROOT/'pds.log').read_text(errors='replace')
    assert process['exit_code'] == 0 and re.search(r'Executing : synthesize .* successfully\.',text)
    assert not re.search(r'^\s*(E:|ERROR\b)|unresolved|Cannot open specified data file',text,re.M|re.I)
    snr = ROOT/'build/prj_tasks/syn_1/synthesize'/(TOP+'.snr')
    vm = snr.with_name(TOP+'_syn.vm')
    q.save(ROOT/'RESULT.json',dict(timestamp=q.now(),metrics=parse_snr(snr),snr=str(snr),snr_sha256=q.sha(snr),
        mapped_netlist=str(vm),mapped_netlist_sha256=q.sha(vm),input_manifest_sha256=q.sha(ROOT/'INPUT_MANIFEST.json'),
        full74=False,physical=False,promoted=False))


def prepare_gate():
    goal.deadline()
    inputs = verify(ROOT)
    result = q.read(ROOT/'RESULT.json')
    assert result['input_manifest_sha256'] == q.sha(ROOT/'INPUT_MANIFEST.json')
    assert q.sha(Path(result['mapped_netlist'])) == result['mapped_netlist_sha256']
    seed = verify(SEED)
    assert inputs['seed_manifest_sha256'] == q.sha(SEED/'INPUT_MANIFEST.json')
    assert inputs['seed_result_sha256'] == q.sha(SEED/'RESULT.json')
    directory = OUT/'exact_r16'
    assert not directory.exists()
    directory.mkdir(parents=True)
    for name in seed['files']:
        if name not in ['candidate.vm','launcher.py']:
            shutil.copyfile(SEED/name,directory/name)
    code,mapping = models.rename(Path(result['mapped_netlist']).read_text(),'native_candidate_')
    (directory/'candidate.vm').write_text(code)
    names = set(re.findall(r'\b(?:GTP|INT)_\w+',re.sub(r'/\*.*?\*/|//[^\n]*','',code,flags=re.S)))
    pending = list(names)
    official = dict(seed['official_models'])
    while pending:
        name = pending.pop()
        path = gate.VENDOR/(name+'.v')
        if not path.is_file():
            continue
        shutil.copyfile(path,directory/path.name)
        official[str(path)] = q.sha(path)
        deps = set(re.findall(r'\b(?:GTP|INT)_\w+',re.sub(r'/\*.*?\*/|//[^\n]*','',path.read_text(),flags=re.S)))
        for dep in deps-names:
            names.add(dep)
            pending.append(dep)
    shutil.copyfile(__file__,directory/'launcher.py')
    q.save(directory/'INPUT_MANIFEST.json',dict(timestamp=q.now(),source_screens=dict(candidate=result),
        source_manifest_sha256=inputs['source_manifest_sha256'],
        seed_manifest_sha256=q.sha(SEED/'INPUT_MANIFEST.json'),seed_result_sha256=q.sha(SEED/'RESULT.json'),
        source_gate_manifest_sha256=q.sha(ROOT/'INPUT_MANIFEST.json'),
        official_models=official,official_models_modified=False,module_identifier_renames=mapping,
        stimulus_and_oracles_byte_identical_to_qualified_R13=True,
        files={p.name:q.sha(p) for p in directory.iterdir() if p.is_file()},
        full74=False,physical=False,promoted=False))


def run():
    gate.OUT = OUT
    gate.run('exact_r16')


def queue(action):
    while True:
        try:
            globals()[action]()
            return
        except (AssertionError,OSError) as exc:
            if isinstance(exc,OSError) and exc.errno not in (32,33):
                raise
            if not ('PDS is active' in str(exc) or 'Lease busy or unavailable' in str(exc)):
                raise
            print(q.now(),action,'waiting for serial EDA lease',flush=True)
            time.sleep(30)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action',choices=['prepare','synth','prepare_gate','run','queue'])
    parser.add_argument('--queued-action',choices=['synth','run'],default='synth')
    args = parser.parse_args()
    queue(args.queued_action) if args.action == 'queue' else globals()[args.action]()
