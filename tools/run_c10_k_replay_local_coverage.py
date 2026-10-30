"""One causal consumer-backpressure prefix, then one all-assertion Full74."""
import argparse
import difflib
from pathlib import Path
import re
import shutil

import run_c10_k_replay as core
from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl, windows


ROOT = core.EXP / 'k_replay_r1'
BASE = ROOT / 'full74_r2'
OUT = ROOT / 'full74_coverage_r3'
EVIDENCE = REPO / 'evidence/C10_K_REPLAY_SCREEN_20261030/r2/coverage_r3'
INSTRUMENT = REPO / 'tests/c10_retirement_consumer_pause.svh'
PROBE = '''
 initial begin
  wait(cpu_reports>=3);@(negedge clk);
  $display("K_REPLAY_CAUSAL_PREFIX overlap=%0d pause=%0d released=%b",
   bank_pair_monitor.overlap[1],ep.engine.prefix01.diagnostic_retire_ticks,
   ep.engine.prefix01.diagnostic_retire_released);
  if(!ep.engine.prefix01.diagnostic_retire_released||
     ep.engine.prefix01.diagnostic_retire_ticks==0||bank_pair_monitor.overlap[1]==0)
   $fatal(1,"K replay causal consumer coverage incomplete");
  if($test$plusargs("K_REPLAY_PREFIX_ONLY"))begin
   $display("K_REPLAY_CAUSAL_PREFIX_PASS_NOT_FULL74");$finish;
  end
 end
'''


def prepare():
    core.idle_gate()
    original = read(BASE / 'PREPARED.json')
    failure = read(BASE / 'RESULT.json')
    observation = BASE / 'read_only_prefix'
    if (failure['status'] != 'FAIL_FINAL_COVERAGE_NO_SOC_QUALIFICATION'
            or read(observation / 'RESULT.json')['status'] != 'OBSERVATION_ONLY_NOT_FULL74_PASS'):
        raise RuntimeError('retained failure and bounded causal observation required')
    text = (observation / 'observe.log').read_text(errors='replace')
    metric = re.search(r'K_REPLAY_COVERAGE_OBSERVATION_ONLY (.*)', text)
    counts = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', metric[1])} if metric else {}
    if any(counts.get(k, 0) == 0 for k in ['low', 'high', 'reads', 'holds', 'checks']) or counts.get('overlap') != 0:
        raise RuntimeError('coverage cause does not match; no speculative stall experiment')
    for group in ['rtl_sha256', 'payload_sha256']:
        for path, digest in original[group].items():
            if sha(Path(path)) != digest:raise RuntimeError('original changed ' + path)
    OUT.mkdir(exist_ok=False)
    EVIDENCE.mkdir(exist_ok=False)
    lines = (BASE / 'sources.f').read_text().splitlines()
    prefix = next(windows(p) for p in lines if p.endswith('/p125_graph74_prefix_shared.sv'))
    old = prefix.read_text()
    connection = '.clk,.rst_n,.s_valid(pv[1]),.s_ready(pr[1]),.s_quant(pq[1])'
    replacement = '.clk,.rst_n,.s_valid(pv[1]&&!diagnostic_retire_pause),.s_ready(diagnostic_mirror_ready),.s_quant(pq[1])'
    anchor = ' assign pooled_s_valid=mv;assign mr=pooled_s_ready;'
    instrument = INSTRUMENT.read_text()
    modified = core.change(core.change(old, connection, replacement), anchor, anchor + instrument)
    if modified.replace(anchor + instrument, anchor).replace(replacement, connection) != old:
        raise RuntimeError('consumer instrumentation not exactly reversible')
    local = OUT / prefix.name
    local.write_text(modified)
    old_tb = (BASE / 'tb_graph74_freertos.sv').read_text()
    test = core.change(old_tb, 'perf3_feeds!=115200', 'perf3_feeds!=230400')
    test = core.change(test, 'arch11_feeds!=882000', 'arch11_feeds!=1764000')
    test = core.change(test, ' integer heights[0:73]', PROBE + ' integer heights[0:73]')
    tb = OUT / 'tb_graph74_freertos.sv'
    tb.write_text(test)
    for name, before, after in [('prefix', old, modified), ('testbench', old_tb, test)]:
        (EVIDENCE / (name + '.patch')).write_text(''.join(difflib.unified_diff(
            before.splitlines(True), after.splitlines(True), fromfile='retained_failed_test', tofile='causal_test')))
    compute = OUT / 'P125AdaptiveCompute.sv'
    shutil.copy2(BASE / compute.name, compute)
    overlays = {prefix.name: local, tb.name: tb, compute.name: compute}
    for name, target in overlays.items():
        indices = [i for i, p in enumerate(lines) if p.endswith('/' + name)]
        if len(indices) != 1:raise RuntimeError('source ambiguity ' + name)
        lines[indices[0]] = wsl(target)
    (OUT / 'sources.f').write_text('\n'.join(lines) + '\n')
    for name in ['silu.mem', 'boot.memh', 'rtl/post/cy_exp.mem', 'rtl/post/cy_sigmoid.mem']:
        target = OUT / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(BASE / name, target)
    manifest = dict(original)
    compile_cmd = original['compile_command'][:]
    compile_cmd[compile_cmd.index('--cd') + 1] = wsl(OUT)
    obj = '/tmp/c10-k-replay-full74-coverage-20261030-r1-obj'
    compile_cmd[compile_cmd.index('--Mdir') + 1] = obj
    runtime = original['runtime_command'][:]
    runtime[runtime.index('--cd') + 1] = wsl(OUT)
    runtime[runtime.index(wsl(BASE / 'observe'))] = wsl(OUT / 'observe')
    runtime = [('+BOOT=' + wsl(OUT / 'boot.memh')) if p.startswith('+BOOT=') else p for p in runtime]
    manifest.update(compile_command=compile_cmd, runtime_command=runtime, obj=obj,
        rtl_sha256={str(windows(p)): sha(windows(p)) for p in lines if p.startswith('/mnt/')},
        stimulus_only_overlays={prefix.name: {'base_path': str(prefix), 'base_sha256': sha(prefix),
            'instrument_sha256': sha(INSTRUMENT), 'instrument_path': str(INSTRUMENT),
            'qualified_path': str(local), 'qualified_sha256': sha(local),
            'original_connection': connection, 'stimulated_connection': replacement,
            'anchor': anchor, 'reversal_verified': True}},
        previous_failure_result_sha256=sha(BASE / 'RESULT.json'),
        read_only_observation_sha256=sha(observation / 'RESULT.json'),
        numeric_golden='Every numerical, DDR, port, phase, mask/order and mandatory overlap assertion retained. Peak512 and two exact accepted-feed counts doubled for the physical2K contract; total products unchanged.',
        stimulus='SIM_ONLY single pixel-consumer pause at read_tile41 until real tile42 first write; symmetric valid/ready, data/order unchanged, existing credit42<41+2, finite10000NPU clocks. No global DDR hold or production RTL change.',
        scope=original['scope'] + '; LEGAL_LOCAL_CONSUMER_BACKPRESSURE_TEST_ONLY',
        budget='One compile360s, causal prefix180s, full1200s only after actual region1 overlap. No parameter scan, assertion waiver or automatic retry.')
    manifest['payload_sha256'] = dict(original['payload_sha256'])
    manifest['payload_sha256'][str(INSTRUMENT)] = sha(INSTRUMENT)
    write(OUT / 'PREPARED.json', manifest)
    write(EVIDENCE / 'PREPARED.json', manifest)
    print('PREPARED_ONE_CAUSAL_K_REPLAY_PREFIX_NOT_PASS')


def execute(stage):
    core.OUT = ROOT / 'compute_r2'
    core.EVIDENCE = EVIDENCE
    import run_c10_k_replay_full74 as full
    full.FULL = OUT
    full.EVIDENCE = EVIDENCE
    if stage == 'compile':return full.execute(stage)
    manifest = full.verify()
    if stage == 'run':
        if read(OUT / 'probe.json')['status'] != 'PASS_CAUSAL_PREFIX_NOT_FULL74':
            raise RuntimeError('prefix gate')
        return full.execute(stage)
    if stage == 'archive':return full.archive_failure()
    if read(OUT / 'compile.json')['exit_code'] != 0:
        raise RuntimeError('compile gate')
    if sha(OUT / 'observe') != read(OUT / 'EXECUTABLE.json')['sha256']:
        raise RuntimeError('executable changed')
    command = manifest['runtime_command'][:]
    command[command.index('1200s')] = '180s'
    command.append('+K_REPLAY_PREFIX_ONLY')
    row = core.step(OUT, 'probe_run', command, 195)
    text = (OUT / 'probe_run.log').read_text(errors='replace')
    if ('K_REPLAY_CAUSAL_PREFIX_PASS_NOT_FULL74' not in text or
            'LOCAL_RETIRE_RELEASE' not in text or re.search('%Error|%Fatal', text)):
        raise RuntimeError('stop at first prefix failure; no Full74 or EDA')
    result = {'status': 'PASS_CAUSAL_PREFIX_NOT_FULL74', 'run': row,
              'manifest_sha256': sha(OUT / 'PREPARED.json'), 'soc_qualified': False}
    write(OUT / 'probe.json', result)
    for name in ['probe.json', 'probe_run.log', 'compile.json', 'compile.log']:
        shutil.copy2(OUT / name, EVIDENCE / name)
    print(result['status'])


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage', choices=['prepare', 'compile', 'probe', 'run', 'archive'])
    args = p.parse_args()
    prepare() if args.stage == 'prepare' else execute(args.stage)
