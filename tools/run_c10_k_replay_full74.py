"""New numerical Full74 for the isolated whole-K replay and real producers."""
import argparse
import difflib
import json
from pathlib import Path
import re
import shutil

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_k_replay import OUT, RTL, SOURCE, EVIDENCE, idle_gate, identity, change, step
from run_c10_sd_cpu import wsl, windows


FULL = OUT.parent / 'full74_r2'
BASE = OUT.parents[1] / 'boot_read_ports_r1/full74'
TB = REPO / 'evidence/c10_freertos_sim_only_20261029_r13/tb_graph74_freertos.sv'
OBSERVER = REPO / 'tests/c10_model_residency_observe.cpp'


def prepare():
    idle_gate()
    identity()
    if read(OUT / 'SYNTHESIS.json')['status'] != 'PASS_MODULE_MAPPING_ONLY_FRONTEND_FULL74_PENDING':
        raise RuntimeError('Compute module gate')
    producers = OUT.parent / 'frontends_r3'
    directed = read(producers / 'DIRECTED.json')
    if directed['status'] != 'PASS_DIRECTED_ACTUAL_PRODUCERS_NOT_FULL74':
        raise RuntimeError('actual producer gate')
    for path, expected in directed['input_sha256'].items():
        if sha(Path(path)) != expected:
            raise RuntimeError('qualified producer changed ' + path)
    baseline = read(BASE / 'RESULT.json')
    for p, expected in baseline['resolved_rtl_inputs_sha256'].items():
        if sha(windows(p)) != expected:
            raise RuntimeError('frozen dependency changed ' + p)
    if sha(TB) != '7877d238d007652c968526d7e91300b852fbdb2d06bb8bb65483f4d552b7b857':
        raise RuntimeError('frozen original Golden changed')
    FULL.mkdir(exist_ok=False)
    compute = FULL / 'P125AdaptiveCompute.sv'
    compute.write_text(change(SOURCE.read_text(), 'module c10_k_replay_compute(',
                              'module P125AdaptiveCompute('))
    original = TB.read_text()
    # The numerical checks are unchanged. Only the deliberately changed
    # physical throughput counter has a new exact, lower expectation.
    text = change(original, 'peak!=1024', 'peak!=512')
    text = change(text, ' integer heights[0:73]',
                  " GTP_GRS GRS_INST(.GRS_N(1'b1));\n integer heights[0:73]")
    target = FULL / 'tb_graph74_freertos.sv'
    target.write_text(text)
    (FULL / 'testbench.patch').write_text(''.join(difflib.unified_diff(
        original.splitlines(True), text.splitlines(True),
        fromfile='frozen_numeric_golden', tofile='replay_exact_peak512')))
    sw = REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/software'
    service = FULL / 'npu_service.c'
    original_service = (sw / service.name).read_text()
    service.write_text(change(original_service, 'npu_read(0x020) != 1024u',
                              'npu_read(0x020) != 512u'))
    (FULL / 'firmware.patch').write_text(''.join(difflib.unified_diff(
        original_service.splitlines(True), service.read_text().splitlines(True),
        fromfile='production_service', tofile='isolated_replay_peak512')))
    build_script = REPO / 'tests/c10_payload_host/build_firmware_wsl.sh'
    script = build_script.read_text()
    script = change(script, 'ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"',
                    'ROOT="' + wsl(REPO) + '"')
    script = change(script, '"${SW}/npu_service.c"', '"' + wsl(service) + '"')
    script = change(script,
                    'root / "designs/v0.6.0-d750-175-camera-touch-integration/software/npu_service.c",',
                    'pathlib.Path("' + wsl(service) + '"),')
    builder = FULL / 'build_firmware.sh'
    with builder.open('w', newline='\n') as stream:
        stream.write(script)
    step(FULL, 'firmware', ['wsl', '-d', 'Ubuntu-A', '--', 'env',
         'C10_RUN_MODE=GOLDEN_TEST', 'C10_SIM_ONLY_PRELOADED=1',
         'C10_FIRMWARE_OUT=' + wsl(FULL / 'firmware'), 'bash', wsl(builder)], 180)
    firmware = read(FULL / 'firmware/C10_FIRMWARE_BUILD_RESULT.json')
    binary = FULL / 'firmware/freertos_demo.app.bin'
    if sha(binary) != firmware['app_bin']['sha256']:
        raise RuntimeError('new firmware identity')
    app = FULL / 'app.private.memh'
    app.write_text('@00300000\n' + ''.join('%02x\n' % b for b in binary.read_bytes()))
    lines = (BASE / 'sources.f').read_text().splitlines()
    overlays = {'P125AdaptiveCompute.sv': compute,
                'p125_rgb_frontend.sv': producers / 'p125_rgb_frontend.sv',
                'p125_graph74_frontend.sv': producers / 'p125_graph74_frontend.sv',
                'bbl_mac2_s8_exact.sv': RTL / 'bbl_mac2_s8_exact.sv',
                'tb_graph74_freertos.sv': target}
    counts = {name: 0 for name in overlays}
    for i, line in enumerate(lines):
        name = Path(line).name
        if name in overlays:
            lines[i] = wsl(overlays[name]);counts[name] += 1
    if any(value != 1 for value in counts.values()):
        raise RuntimeError('source overlay ambiguity ' + str(counts))
    # Preserve the frozen compiler mode. Vendor primitive arithmetic is
    # independently qualified by the mandatory ModelSim module test.
    from run_c10_k_replay import VENDOR
    lines.extend(wsl(VENDOR / name) for name in ['GTP_APM_E2.v', 'GTP_GRS.v'])
    (FULL / 'sources.f').write_text('\n'.join(lines) + '\n')
    for name in ['silu.mem', 'boot.memh', 'rtl/post/cy_exp.mem', 'rtl/post/cy_sigmoid.mem']:
        dest = FULL / name;dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(BASE / name, dest)
    compile_cmd = baseline['steps'][0]['command'][:]
    compile_cmd[compile_cmd.index('--cd') + 1] = wsl(FULL)
    obj = '/tmp/c10-k-replay-full74-20261030-r1-obj'
    compile_cmd[compile_cmd.index('--Mdir') + 1] = obj
    compile_cmd[compile_cmd.index('-j') + 1] = '4'
    runtime = baseline['steps'][-1]['command'][:]
    runtime[runtime.index('--cd') + 1] = wsl(FULL)
    runtime[runtime.index('./obj/sim')] = wsl(FULL / 'observe')
    runtime[runtime.index('900s')] = '1200s'
    runtime = [('+BOOT=' + wsl(FULL / 'boot.memh')) if p.startswith('+BOOT=') else
               ('+APP_PRIVATE_MEMH=' + wsl(app)) if p.startswith('+APP_PRIVATE_MEMH=') else p
               for p in runtime]
    payloads = [app, service, builder, build_script, sw / 'npu_service.c', OBSERVER]
    for token in runtime:
        if token.startswith('+') and '=' in token:
            key, value = token[1:].split('=', 1)
            if key == 'DATA':payloads.extend(windows(value) / n for n in ['rgb.mem', 'feature.mem'])
            elif key in ['BOOT', 'MODEL', 'RAW', 'QUANT', 'REFERENCE']:payloads.append(windows(value))
    payloads.extend(FULL / n for n in ['silu.mem', 'rtl/post/cy_exp.mem', 'rtl/post/cy_sigmoid.mem'])
    write(FULL / 'PREPARED.json', {
        'status': 'PREPARED_NEW_FULL74_NOT_PASS',
        'compile_command': compile_cmd, 'runtime_command': runtime,
        'obj': obj,
        'rtl_sha256': {str(windows(p)): sha(windows(p)) for p in lines if p.startswith('/mnt/')},
        'payload_sha256': {str(p): sha(p) for p in payloads},
        'candidate_sha256': sha(SOURCE), 'compute_sha256': sha(compute),
        'actual_peak_products_per_cycle': 512, 'required_total_products': 4371456000,
        'numeric_golden': 'All original 74 operators and all numerical, DDR, phase, port, post and retirement coverage assertions retained. Exact peak1024->512 is the sole counter-contract change.',
        'budget': 'Compile360s, run1200s; first fatal/timeout/missing final accounting FAIL, no automatic retry.',
        'scope': 'NEW_FREERTOS_GOLDEN_SIM_ONLY_CPU_UI170_NPU100_NOT_TARGET125_50_STA_OR_SD_OR_BOARD',
        'production_service_rtl_changed': False})
    print('PREPARED_NEW_K_REPLAY_FULL74')


def verify():
    meta = read(FULL / 'PREPARED.json')
    for kind in ['rtl_sha256', 'payload_sha256']:
        for p, expected in meta[kind].items():
            if sha(Path(p)) != expected:raise RuntimeError('same-source input changed ' + p)
    return meta


def archive_failure():
    meta = verify()
    run = read(FULL / 'run.json')
    text = (FULL / 'run.log').read_text(errors='replace')
    if run['exit_code'] == 0 or (FULL / 'RESULT.json').exists():
        raise RuntimeError('immutable failed run required')
    ops = list(map(int, re.findall(r'CPU74_OP_PASS op=(\d+)', text)))
    result = {'status': 'FAIL_FINAL_COVERAGE_NO_SOC_QUALIFICATION', 'run': run,
              'first_failure': next(line for line in text.splitlines() if '%Fatal:' in line),
              'ops_numerically_checked': ops, 'final_pass_marker': False,
              'whole_accounting_post_detections_checks_before_first_failure':
                  'Passed by frozen testbench control flow reaching bank_pair_monitor.report after CPU600dcafe; not an overall Full74 PASS',
              'candidate_sha256': meta['candidate_sha256'], 'manifest_sha256': sha(FULL / 'PREPARED.json'),
              'scope': meta['scope'], 'soc_synthesis': 'BLOCKED', 'route': 'NOT_RUN'}
    write(FULL / 'RESULT.json', result)
    write(EVIDENCE / 'FULL74_RESULT.json', result)
    archive = EVIDENCE / 'full74_initial_failure_r2'
    archive.mkdir(exist_ok=False)
    for name in ['RESULT.json', 'PREPARED.json', 'run.json', 'run.log', 'compile.json',
                 'compile.log', 'testbench.patch', 'firmware.patch', 'EXECUTABLE.json',
                 'generated_library_identity.log', 'tb_graph74_freertos.sv']:
        shutil.copy2(FULL / name, archive / name)
    failed_prepare = OUT.parent / 'full74'
    for name in ['firmware.log', 'firmware.json', 'build_firmware.sh']:
        shutil.copy2(failed_prepare / name, archive / ('prepare_crlf_' + name))
    print(json.dumps({'status': result['status'], 'ops': len(ops), 'first_failure': result['first_failure']}))


def execute(stage):
    idle_gate()
    meta = verify()
    if stage == 'run':
        compiled = read(FULL / 'compile.json')
        if compiled['exit_code'] != 0:raise RuntimeError('compile gate')
        if sha(FULL / 'observe') != read(FULL / 'EXECUTABLE.json')['sha256']:
            raise RuntimeError('compiled observer executable changed')
    row = step(FULL, stage, meta['compile_command' if stage == 'compile' else 'runtime_command'],
               360 if stage == 'compile' else 1220)
    if stage == 'compile':
        obj = meta['obj']
        dependencies = [obj + '/Vtb_graph74__ALL.a', *[obj + '/' + n + '.o' for n in
                        ['verilated', 'verilated_dpi', 'verilated_timing', 'verilated_threads']]]
        step(FULL, 'observer_link', ['wsl', '-d', 'Ubuntu-A', '--', 'g++', '-O2',
             '-std=c++20', '-fcoroutines', '-I' + obj, '-I/usr/share/verilator/include',
             '-I/usr/share/verilator/include/vltstd', wsl(OBSERVER), *dependencies,
             '-pthread', '-latomic', '-o', wsl(FULL / 'observe')], 60)
        step(FULL, 'generated_library_identity', ['wsl', '-d', 'Ubuntu-A', '--',
             'sha256sum', *dependencies], 30)
        write(FULL / 'EXECUTABLE.json', {'path': str(FULL / 'observe'),
              'sha256': sha(FULL / 'observe'), 'observer_sha256': sha(OBSERVER),
              'generated_library_identity_log_sha256': sha(FULL / 'generated_library_identity.log')})
        return
    text = (FULL / 'run.log').read_text(errors='replace')
    marker = re.search(r'^PASS P125_CPU74 (.+)$', text, re.M)
    counts = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', marker[1])} if marker else {}
    ops = list(map(int, re.findall(r'CPU74_OP_PASS op=(\d+)', text)))
    original = read(REPO / 'evidence/C10_DEPLOYMENT_20261029/GOLDEN_SIM_RESULT.json')
    old = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', original['final_markers'][0])}
    required = ['ops', 'conv', 'detections', 'raw32', 'quant', 'activated', 'useful',
                'verified_bytes', 'full74_function', 'source_oracle_preloaded']
    residency = read(FULL / 'residency_metrics.json') if (FULL / 'residency_metrics.json').exists() else {}
    passed = (ops == list(range(74)) and all(counts.get(k) == old[k] for k in required)
              and counts.get('DDR_aw') == counts.get('DDR_b')
              and 'C10_FULL74_RESIDENCY_OBSERVER_COMPLETE_REQUIRES_ORIGINAL_GOLDEN_PASS' in text
              and all(residency.get(k) == 0 for k in ['scratch_reads', 'scratch_writes', 'weight_writes'])
              and residency.get('weight_read_burst_bytes', 0) > 0
              and residency.get('camera_read_burst_bytes', 0) > 0
              and not re.search(r'%Error|Assertion failed', text))
    result = {'status': 'PASS_NEW_FULL74_NUMERIC_GOLDEN' if passed else 'FAIL_FULL74',
              'run': row, 'counts': counts, 'baseline': old, 'ops': ops,
              'manifest_sha256': sha(FULL / 'PREPARED.json'), 'scope': meta['scope'],
              'candidate_sha256': meta['candidate_sha256'], 'actual_peak': 512,
              'residency': residency, 'executable': read(FULL / 'EXECUTABLE.json'),
              'soc_synthesis': 'PENDING_NOT_AUTOMATICALLY_QUALIFIED', 'route': 'NOT_RUN'}
    verify()
    write(FULL / 'RESULT.json', result)
    write(EVIDENCE / 'FULL74_RESULT.json', result)
    for name in ['run.log', 'compile.log', 'PREPARED.json', 'testbench.patch', 'firmware.patch',
                 'residency_metrics.json', 'EXECUTABLE.json', 'generated_library_identity.log']:
        if not (FULL / name).exists():continue
        shutil.copy2(FULL / name, EVIDENCE / ('full74_' + name))
    print(json.dumps({'status': result['status'], 'counts': counts}))
    if not passed:raise RuntimeError('new Full74 gate failed; no SoC synthesis')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['prepare', 'compile', 'run'])
    args = parser.parse_args()
    if args.stage == 'prepare':prepare()
    else:execute(args.stage)
