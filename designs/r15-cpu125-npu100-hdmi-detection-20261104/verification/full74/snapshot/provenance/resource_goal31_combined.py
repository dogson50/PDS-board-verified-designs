"""Immutable integration of locally qualified R31 descriptor/layout candidates."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import time

import dma_qos_optimize as q
import resource_goal31_window as goal
import s46_timing_candidates as c
import s46_timing_parent as timing
from run_sppf_stream_exact import parse_snr
import run_promoted_cpu_endpoint_synth as capacity
import npu_cpu_plan_stage1 as plans
from cpu_plan_job_ppa import pins

BASE_SIM = q.P125 / 'analysis/RESOURCE_T11_COMBINED_SYSTEM_R5'
BASE_EP = goal.PARENT
ROOT = Path('E:/PDS_CPU/R31' if os.name == 'nt' else '/mnt/e/PDS_CPU/R31')
OUT = goal.OUT / 'I01_COMBINED'
SIM = q.P125 / 'analysis/RESOURCE_R31_I01'
EP = ROOT / 'I01/endpoint'
TOP = 'p125_graph74_cpu_endpoint'
TAG = 'I01'
EXTRA_REPLACEMENTS = {}
SOURCE_TRANSFORMS = {}
NEGATIVE_JOB_TRANSFORM = None
EXTRA_PROVENANCE = []
EXTRA_LOCAL_EVIDENCE = []
RUNNER_TRANSFORM = None


def verify_files(directory):
    manifest = q.read(directory / 'INPUT_MANIFEST.json')
    for name, digest in manifest['files'].items():
        assert q.sha(directory / name) == digest, (directory, name)
    return manifest


def local_candidate(directory, modes):
    manifest = verify_files(directory)
    for mode in modes:
        result = q.read(directory / (mode.upper() + '_RESULT.json'))
        assert result['passed']
        assert result['input_manifest_sha256'] == q.sha(directory / 'INPUT_MANIFEST.json')
    result = q.read(directory / 'RESULT.json')
    assert result['input_manifest_sha256'] == q.sha(directory / 'INPUT_MANIFEST.json')
    assert all(r['wns_ns'] >= 0 for k in ['setup', 'hold'] for r in result['metrics'][k])
    return dict(directory=str(directory), manifest_sha256=q.sha(directory / 'INPUT_MANIFEST.json'),
                result_sha256=q.sha(directory / 'RESULT.json'), metrics=result['metrics'], parameters=manifest.get('parameters'))


def weight_coverage(text):
    text = q.one(text, 'longint weight_blocks_total=0,weight_blocks_multi=0;',
        'longint weight_blocks_total=0,weight_blocks_multi=0;\n longint packed_weight_long=0,packed_weight_max=0;')
    text = q.one(text, 'weight_blocks_payload=0;weight_blocks_total=0;weight_blocks_multi=0;',
        'weight_blocks_payload=0;weight_blocks_total=0;weight_blocks_multi=0;\n   packed_weight_long=0;packed_weight_max=0;')
    text = q.one(text, "    weight_blocks_size=int'(ep.shared_reads.command_bytes);",
        "    weight_blocks_size=int'(ep.shared_reads.command_bytes);\n"
        '    if(weight_blocks_size>2304)packed_weight_long++;\n'
        '    if(weight_blocks_size==65520)packed_weight_max++;')
    text = q.one(text, 'if(weight_blocks_live||weight_blocks_multi==0)',
        'if(weight_blocks_live||weight_blocks_multi!=0||packed_weight_long==0||packed_weight_max==0)')
    return q.one(text, '  if(sw_score_owner!=-1||sw_score_fenced)',
        '  $display("R31_PACKED_WEIGHT_COVERAGE long_commands=%0d max4095_commands=%0d",packed_weight_long,packed_weight_max);\n'
        '  if(sw_score_owner!=-1||sw_score_fenced)')


def configuration_bench(job, window_variant):
    ports = pins(job)
    declarations = []
    for direction, dims, name in ports:
        declarations.append(('logic ' + dims + name + "='0;" if direction == 'input'
                             else 'wire ' + dims + name + ';'))
    code = '`timescale 1ns/1ps\nmodule tb_r31_configuration;\n' + '\n'.join(declarations)
    code += '\nalways #5 clk=~clk;always #2.5 ui_clk=~ui_clk;\n'
    code += 'p125_graph74_job dut(' + ','.join('.'+n+'('+n+')' for _, _, n in ports) + ');\n'
    code += 'initial begin\n'
    rows, _, _ = plans.tables()
    checks = []
    for row in rows:
        if row['op'] < 2 or row['kind'] not in [1, 4]:
            continue
        expected_stride = 1 if row['kind'] == 4 else row['stride']
        expected_pixels = (row['src_h'] >> (expected_stride == 2)) * (row['src_w'] >> (expected_stride == 2))
        assert expected_pixels == (row['pixels'] >> 2 if row['kind'] == 4 else row['pixels'])
        mapping = dict(cfg_op=row['op'], cfg_kind=row['kind'], cfg_h=row['height'], cfg_w=row['width'],
            cfg_src_h=row['src_h'], cfg_src_w=row['src_w'], cfg_cin=row['cin'], cfg_cout=row['cout'],
            cfg_kernel=row['kernel'], cfg_stride=row['stride'], cfg_shift=row['shift'], cfg_activation=row['activation'],
            cfg_runtime_k=row['runtime_k'], cfg_pixels=row['pixels'], cfg_group_bytes=row['group_bytes'],
            cfg_mesh80=row['mesh80'], cfg_ntlog=row['ntlog'], cfg_segments=row['segments'])
        code += '@(negedge clk);rst_n=0;ui_rst_n=0;start=0;repeat(4)@(negedge clk);\n'
        code += ''.join(f'{name}=32\'d{value};' for name, value in mapping.items()) + '\n'
        heads = []
        for i in range(4):
            head = (row[f'source_base_{i}'] + row[f'source_offset_{i}'] * row['group_bytes']) & 0xffffffff
            heads.append(head)
            code += f"cfg_source_base[{i}]=32'h{head:08x};cfg_source_offset[{i}]=16'd{row[f'source_offset_{i}']};cfg_source_count[{i}]=16'd{row[f'source_count_{i}']};\n"
        code += 'rst_n=1;ui_rst_n=1;repeat(2)@(negedge clk);start=1;@(negedge clk);start=0;repeat(2)@(negedge clk);\n'
        code += f'''if(!dut.window.busy||dut.window.pixels!==32'd{expected_pixels}||
 dut.window.group_bytes!==32'd{row['group_bytes']}||dut.window.stride2!==1'b{int(expected_stride == 2)}||
 dut.window.row_bank_words!==16'd{row['src_w']*(row['cin']>>4)//4})
 $fatal(1,"R31_CONFIG_ORACLE op={row['op']} pixels=%0d expected={expected_pixels}",dut.window.pixels);
'''
        for i, head in enumerate(heads):
            code += f"if(dut.window.segment_head[{i}]!==32'h{head:08x})$fatal(1,\"R31_CONFIG_ORACLE segment op={row['op']} index={i}\");\n"
        checks.append(dict(op=row['op'], kind=row['kind'], pixels=expected_pixels, heads=heads))
    code += '$display("PASS R31_JOB_WINDOW_CAPTURE_CONFIGURATIONS cases=' + str(len(checks)) + '");$finish;end\n'
    code += 'initial begin #100000;$fatal(1,"R31_CONFIG_TIMEOUT");end\nendmodule\n'
    return code, checks


def prepare(weight_variant, window_variant):
    goal.deadline()
    assert not OUT.exists() and not SIM.exists() and not EP.exists()
    descriptor = goal.OUT / 'D01_PREPARED_HEADS'
    verify_files(descriptor)
    assert q.read(descriptor / 'LOCAL_RESULT.json')['passed']
    assert q.read(descriptor / 'COMPILER_AUDIT.json')['program_shape_identical']
    weights = ROOT / 'B04' / weight_variant / 'packed_linear'
    frontend = ROOT / 'F01/tile_count+out_nested'
    window = ROOT / ('W01/head_direct' if window_variant == 'heads' else 'W02R2/' + window_variant)
    evidence = [local_candidate(weights, ['function', 'negative', 'default']),
                local_candidate(frontend, ['function', 'negative']),
                local_candidate(window, ['function', 'negative'])]
    evidence += EXTRA_LOCAL_EVIDENCE
    model = goal.OUT / 'M02_LINEAR_MODEL'
    verify_files(model)
    assert q.read(model / 'AUDIT.json')['passed']
    replacements = {
        'p125_runtime_weights.sv': weights / 'rtl/p125_runtime_weights.sv',
        'p125_graph74_frontend.sv': frontend / 'candidate/p125_graph74_frontend.sv',
        'p125_graph74_ddr_view4.sv': window / 'rtl/p125_graph74_ddr_view4.sv',
        'p125_graph74_job.sv': descriptor / 'rtl/p125_graph74_job.sv',
        'npu_program.h': descriptor / 'firmware/npu_program.h',
    }
    replacements.update(EXTRA_REPLACEMENTS)
    old = q.read(BASE_SIM / 'INPUT_MANIFEST.json')
    assert q.sha(BASE_SIM / 'runner.py') == old['runner_sha256']
    OUT.mkdir()
    SIM.mkdir()
    (EP / 'rtl').mkdir(parents=True)
    (EP / 'build').mkdir()
    rows, changes, names = [], [], set()
    for entry in old['inputs']:
        source = q.windows_path(entry['path'])
        assert q.sha(source) == entry['sha256'], source
        target = SIM / entry['role'] / source.name
        target.parent.mkdir(exist_ok=True)
        replacement = replacements.get(source.name, source)
        data = replacement.read_bytes()
        if source.name == 'p125_graph74_job.sv':
            text = data.decode()
            text = q.one(text, '.EARLY_TILES(1),.COALESCE_IC4(1)) weights',
                '.EARLY_TILES(1),.COALESCE_IC4(1),.PACKED_PHYSICAL(2)) weights')
            if window_variant == 'pixels':
                text = q.one(text, '.EXTERNAL_SEGMENT_PREP(1)) window(',
                    '.EXTERNAL_SEGMENT_PREP(1),.EXTERNAL_PIXEL_PREP(1)) window(\n'
                    "  .cfg_prepared_pixels(kind==4?(runtime_pixels_prepared>>2):runtime_pixels_prepared),.cfg_prepared_row_words(32'd0),")
            else:
                assert window_variant == 'heads', 'Row-word ABI requires a separate descriptor compiler gate'
            data = text.encode()
        elif source.name == 'p125_graph74_fabric.sv':
            data = q.one(data.decode(), 'p125_runtime_weights weights(',
                'p125_runtime_weights #(.PACKED_PHYSICAL(2)) weights(').encode()
        elif source.name == 'tb_graph74.sv':
            data = weight_coverage(data.decode()).encode()
        if source.name in SOURCE_TRANSFORMS:
            data = SOURCE_TRANSFORMS[source.name](data.decode()).encode()
        target.write_bytes(data)
        digest = q.sha(target)
        if digest != entry['sha256']:
            changes.append(dict(name=target.name, before=entry['sha256'], sha256=digest,
                                selected_from=str(replacement)))
        rows.append(dict(entry, path=q.linux_path(target), sha256=digest, previous_sha256=entry['sha256']))
        names.add(source.name)
    assert set(replacements) <= names
    expected = set(replacements) | {'p125_graph74_fabric.sv', 'tb_graph74.sv'}
    assert {r['name'] for r in changes} == expected
    target = SIM / 'model/connected_model_packed.hex'
    target.parent.mkdir()
    shutil.copyfile(model / target.name, target)
    rows.append(dict(role='model', path=q.linux_path(target), sha256=q.sha(target),
                     original=str(model / target.name), layout_mode=2))
    provenance = SIM / 'provenance' / Path(__file__).name
    shutil.copyfile(__file__, provenance)
    rows.append(dict(role='provenance', path=q.linux_path(provenance), sha256=q.sha(provenance)))
    for source in EXTRA_PROVENANCE:
        target = SIM/'provenance'/source.name
        assert not target.exists(), target
        shutil.copyfile(source,target)
        rows.append(dict(role='provenance',path=q.linux_path(target),sha256=q.sha(target)))
    runner = (BASE_SIM / 'runner.py').read_text()
    patch = '''
replace_once("ref=R.parent/'P02_UPSTREAM/results/connected_reference.bin';model=R.parent/'P02_UPSTREAM/results/connected_model.hex'",
 "ref=R.parent/'P02_UPSTREAM/results/connected_reference.bin';model=next(Path(row['path']) for row in batch['inputs'] if row['role']=='model')")
replace_once("flow=[R/'tools/run_graph74.py',", "flow=[next(Path(row['path']) for row in batch['inputs'] if row['role']=='model'),R/'tools/run_graph74.py',")
'''
    runner = q.one(runner, 'exec(compile(source, str(__file__), "exec"), globals())',
                   patch + '\nexec(compile(source, str(__file__), "exec"), globals())')
    if RUNNER_TRANSFORM:
        runner = RUNNER_TRANSFORM(runner)
    (SIM / 'runner.py').write_text(runner)
    q.save(SIM / 'INPUT_MANIFEST.json', dict(old, timestamp=q.now(), variant='resource_r31_'+TAG.lower(),
        inputs=rows, runner_sha256=q.sha(SIM / 'runner.py'), combined_changes=changes,
        parent_manifest_sha256=q.sha(BASE_SIM / 'INPUT_MANIFEST.json'), local_evidence=evidence,
        model_layout=2, weight_variant=weight_variant, window_variant=window_variant,
        performance_cycles_max=q.read(goal.OUT / 'POLICY.json')['full74_max_npu_cycles'],
        simulation_compile_threads=4, promoted=False))
    index = {Path(r['path']).name: q.windows_path(r['path']) for r in rows if r['role'] == 'rtl'}
    for source in (BASE_EP / 'rtl').glob('*.sv'):
        shutil.copyfile(index[source.name], EP / 'rtl' / source.name)
    assert len(list((EP / 'rtl').glob('*.sv'))) == 51
    for rel in ['silu.mem', 'rtl/post/cy_exp.mem', 'rtl/post/cy_sigmoid.mem']:
        for root in [EP, EP / 'build']:
            destination = root / rel
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(BASE_EP / rel, destination)
    shutil.copyfile(BASE_EP / 'module.fdc', EP / 'module.fdc')
    (EP / 'run.tcl').write_text((BASE_EP / 'run.tcl').read_text().replace(BASE_EP.as_posix(), EP.as_posix()))
    shutil.copyfile(__file__, EP / 'launcher.py')
    bench, checks = configuration_bench((EP / 'rtl/p125_graph74_job.sv').read_text(), window_variant)
    (OUT / 'configuration_tb.sv').write_text(bench)
    bad_job = (EP / 'rtl/p125_graph74_job.sv').read_text()
    if NEGATIVE_JOB_TRANSFORM:
        bad_job = NEGATIVE_JOB_TRANSFORM(bad_job)
    elif window_variant == 'pixels':
        bad_job = q.one(bad_job, '.cfg_prepared_pixels(kind==4?(runtime_pixels_prepared>>2):runtime_pixels_prepared)',
            ".cfg_prepared_pixels(32'd1+(kind==4?(runtime_pixels_prepared>>2):runtime_pixels_prepared))")
    else:
        bad_job = q.one(bad_job, '.cfg_base(source_base)', ".cfg_base(source_base^128'd16)")
    (OUT / 'negative_job.sv').write_text(bad_job)
    q.save(OUT / 'CONFIGURATION_AUDIT.json', dict(timestamp=q.now(), passed=True, cases=checks,
        pixels_from_existing_descriptor=True, no_new_descriptor_bits=True, no_new_program_instructions=True,
        testbench_sha256=q.sha(OUT / 'configuration_tb.sv'), negative_sha256=q.sha(OUT / 'negative_job.sv')))
    cpu = next(q.windows_path(r['path']) for r in rows if Path(r['path']).name == 'VexiiRiscv.v')
    assert q.sha(cpu) == q.read(goal.OUT / 'POLICY.json')['CPU_core_sha256']
    q.save(EP / 'INPUT_MANIFEST.json', dict(timestamp=q.now(), top=TOP, threads=4,
        files={p.relative_to(EP).as_posix(): q.sha(p) for p in EP.rglob('*') if p.is_file()},
        source_binding={p.name: q.sha(p) for p in (EP / 'rtl').glob('*.sv')},
        source_manifest_sha256=q.sha(SIM / 'INPUT_MANIFEST.json'),
        constraints_identical_to_baseline=q.sha(EP / 'module.fdc') == q.sha(BASE_EP / 'module.fdc'),
        local_evidence=evidence, CPU_core_sha256=q.sha(cpu), physical=False, promoted=False))
    q.save(OUT / 'PREPARED.json', dict(timestamp=q.now(), endpoint=str(EP), simulation=str(SIM),
        changes=changes, local_evidence=evidence, CPU_core_unchanged=True, full74=False, physical=False))
    print(json.dumps(dict(prepared=str(SIM), endpoint=str(EP), changes=[r['name'] for r in changes])), flush=True)


def linux_local():
    assert os.name != 'nt'
    verify()
    cfg, env = c.contract(), c.tool_environment()
    os.sched_setaffinity(0, sorted(os.sched_getaffinity(0))[:4])
    audit = q.read(OUT / 'CONFIGURATION_AUDIT.json')
    assert q.sha(OUT / 'configuration_tb.sv') == audit['testbench_sha256']
    assert q.sha(OUT / 'negative_job.sv') == audit['negative_sha256']
    rows = []
    for negative in [False, True]:
        obj = Path(cfg['linux_build_root']) / ('r31_config_' + str(int(negative)) + '_' + q.sha(EP / 'INPUT_MANIFEST.json')[:12])
        obj.mkdir(exist_ok=False)
        sources = [OUT / 'negative_job.sv' if negative and p.name == 'p125_graph74_job.sv' else p
                   for p in sorted((EP / 'rtl').glob('*.sv'))]
        label = 'negative' if negative else 'positive'
        process = c.run([cfg['required_tools']['verilator'], '--binary', '--timing', '--assert', '-Wno-fatal',
            '--top-module', 'tb_r31_configuration', '--output-split', '12000', '-CFLAGS', '-O1',
            '--Mdir', obj, '-o', 'sim', '-j', '4', *sources, OUT / 'configuration_tb.sv'],
            EP, OUT / ('config_' + label + '_compile.log'), env, timeout=1800)
        assert process['exit_code'] == 0
        run = c.run([obj / 'sim'], EP, OUT / ('config_' + label + '.log'), env, timeout=120)
        text = (OUT / ('config_' + label + '.log')).read_text(errors='replace')
        passed = (run['exit_code'] != 0 and 'R31_CONFIG_ORACLE' in text) if negative else (
            run['exit_code'] == 0 and 'PASS R31_JOB_WINDOW_CAPTURE_CONFIGURATIONS' in text)
        rows.append(dict(negative=negative, passed=passed, compile=process, run=run,
                         build_directory=str(obj), log_sha256=q.sha(OUT / ('config_' + label + '.log'))))
        assert passed, text[-4000:]
    q.save(OUT / 'LOCAL_RESULT.json', dict(timestamp=q.now(), passed=True, runs=rows,
        input_manifest_sha256=q.sha(EP / 'INPUT_MANIFEST.json'), cases=len(audit['cases'])))


def local():
    goal.deadline()
    verify()
    with c.serial_lease(simulation=True):
        process = c.run(['wsl.exe', '-d', c.contract()['wsl_distribution'], '--', 'python3',
            q.linux_path(Path(__file__)), 'linux_local'], EP, OUT / 'config_launcher.log', timeout=3600)
    assert process['exit_code'] == 0, (OUT / 'config_launcher.log').read_text(errors='replace')[-6000:]
    assert q.read(OUT / 'LOCAL_RESULT.json')['passed']


def verify():
    manifest = q.read(SIM / 'INPUT_MANIFEST.json')
    assert q.sha(SIM / 'runner.py') == manifest['runner_sha256']
    for entry in manifest['inputs']:
        assert q.sha(q.windows_path(entry['path'])) == entry['sha256'], entry['path']
    mapped = verify_files(EP)
    assert mapped['source_manifest_sha256'] == q.sha(SIM / 'INPUT_MANIFEST.json')
    for source in (EP / 'rtl').glob('*.sv'):
        peer = SIM / 'rtl' / source.name
        assert q.sha(source) == q.sha(peer), source
    return manifest


def synth():
    goal.deadline()
    verify()
    assert q.read(OUT / 'LOCAL_RESULT.json')['passed']
    assert not (EP / 'PROCESS.json').exists()
    with c.serial_lease():
        process = c.run([c.contract()['required_tools']['pds_shell'], '-work_dir', EP / 'build',
            '-project_name', 'R31_'+TAG+'_ENDPOINT', '-file', EP / 'run.tcl'], EP, OUT / 'endpoint_pds.log', timeout=7200)
    q.save(EP / 'PROCESS.json', process)
    text = (OUT / 'endpoint_pds.log').read_text(errors='replace')
    assert process['exit_code'] == 0 and re.search(r'Executing : synthesize .* successfully\.', text), text[-7000:]
    assert not re.search(r'^\s*(E:|ERROR\b)|unresolved|Cannot open specified data file', text, re.M | re.I)
    collect()


def collect():
    verify()
    directory = EP / 'build/prj_tasks/syn_1/synthesize'
    snr, vm = directory / (TOP + '.snr'), directory / (TOP + '_syn.vm')
    metrics = parse_snr(snr)
    capacity.TOP = TOP
    cap = capacity.capacity(vm, metrics['apm'])
    # The shared historical parser embeds its old full74 result. New RTL has
    # structural capacity only until its own source-bound workload completes.
    cap.update(full74_same_source_peak=None,full74_outputs_verified=False,
               full74_status='pending_for_this_integrated_snapshot')
    paths, untimed = timing.timing_paths(snr)
    baseline = q.read(BASE_EP / 'RESULT.json')['metrics']
    result = dict(timestamp=q.now(), stage='post_synthesis', threads=4, metrics=metrics,
        delta={k:metrics[k]-baseline[k] for k in ['lut', 'ff', 'bram36eq', 'apm']},
        all_reported_checks_nonnegative=all(r['wns_ns']>=0 for k in ['setup','hold'] for r in metrics[k]),
        capacity=cap, worst_paths=paths[:40], untimed_examples=untimed,
        snr=str(snr), snr_sha256=q.sha(snr), mapped_netlist=str(vm), mapped_netlist_sha256=q.sha(vm),
        collector_source_sha256=q.sha(Path(__file__)),common_collector_sha256=q.sha(Path(collect.__code__.co_filename)),
        capacity_parser_sha256=q.sha(Path(capacity.__file__)),
        input_manifest_sha256=q.sha(EP / 'INPUT_MANIFEST.json'), full74=False, physical=False, promoted=False)
    q.save(EP / 'RESULT.json', result)
    q.save(EP / 'VERSION_METRICS.json', result)
    q.save(OUT / 'ENDPOINT_RESULT.json', result)
    print(json.dumps(dict(metrics=metrics, delta=result['delta'], capacity=cap)), flush=True)


def full():
    goal.deadline()
    verify()
    result = q.read(OUT / 'ENDPOINT_RESULT.json')
    assert result['all_reported_checks_nonnegative']
    assert result['delta']['lut'] < 0 and result['delta']['bram36eq'] <= 0
    assert not (OUT / 'FULL74_LAUNCH.json').exists()
    with c.serial_lease(simulation=True):
        process = c.run(['wsl.exe', '-d', c.contract()['wsl_distribution'], '--', 'python3',
            q.linux_path(SIM / 'runner.py'), '--input-manifest', q.linux_path(SIM / 'INPUT_MANIFEST.json')],
            SIM, OUT / 'full74_launcher.log', timeout=7200)
    q.save(OUT / 'FULL74_LAUNCH.json', process)
    assert process['exit_code'] == 0, (OUT / 'full74_launcher.log').read_text(errors='replace')[-7000:]
    review()


def review():
    manifest = verify()
    found = [p for p in (q.P125 / 'results').glob('*_graph74_' + manifest['variant'] + '/RESULT.json')
        if q.read(p).get('prepared_source_manifest_sha256') == q.sha(SIM / 'INPUT_MANIFEST.json')]
    assert len(found) == 1, found
    path = found[0]
    record = q.read(path)
    measurement = record['measurements'][0]
    assert record['CPU74_nominal_function_pass'] and record['application_mhz'] == 200
    assert record['cpu_mhz'] == 125 and record['npu_mhz'] == 100 and record['ddr_model']['video_enabled']
    cycle_budget = manifest['performance_cycles_max']
    passed = measurement['cycles'] <= cycle_budget and measurement['cycle_gate_pass']
    for row in manifest['inputs']:
        if row['role'] != 'provenance':
            assert record['source_sha256'][row['path']] == row['sha256'], row['path']
    for row in record['runs']:
        assert row['exit_code'] == 0 and q.sha(path.parent / row['log']) == row['sha256']
    q.save(OUT / 'FULL74_REVIEW.json', dict(timestamp=q.now(), passed=passed,
        result=str(path), result_sha256=q.sha(path), measured_cycles=measurement['cycles'],
        baseline_cycles=cycle_budget, saved_cycles=cycle_budget-measurement['cycles'], measurements=measurement,
        CPU_core_unchanged=True, source_identities_verified=True, physical=False, promoted=False))
    print(json.dumps(dict(function_pass=True, performance_pass=passed, cycles=measurement['cycles'],
                         utilization=measurement['useful_utilization'])), flush=True)


def queue(action):
    while True:
        goal.deadline()
        try:
            globals()[action]()
            return
        except (AssertionError, OSError) as exc:
            if isinstance(exc, OSError) and exc.errno not in (32, 33):
                raise
            if not ('PDS is active' in str(exc) or 'Lease busy or unavailable' in str(exc)):
                raise
            q.save(OUT / 'QUEUE.json', dict(timestamp=q.now(), action=action, waiting=True, reason=str(exc)))
            print(q.now(), action, 'waiting for serial EDA lease', flush=True)
            time.sleep(30)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'local', 'linux_local', 'synth', 'collect', 'full', 'review', 'queue'])
    parser.add_argument('--weight-variant', default='pointer+count_width+data_ports')
    parser.add_argument('--window-variant', choices=['heads', 'pixels'], default='heads')
    parser.add_argument('--queued-action', choices=['local', 'synth', 'full'], default='synth')
    args = parser.parse_args()
    if args.action == 'prepare':
        prepare(args.weight_variant, args.window_variant)
    elif args.action == 'queue':
        queue(args.queued_action)
    else:
        globals()[args.action]()
