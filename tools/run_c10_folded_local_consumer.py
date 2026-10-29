"""One local consumer-latency probe; preserve every frozen Full74 assertion."""
import argparse
import difflib
import json
from pathlib import Path
import shutil
import subprocess
import time

import run_c10_folded_full74 as full
from run_c10_boot_placement import REPO, read, write, sha
from run_c10_sd_cpu import wsl, windows

ROOT = full.ROOT
OUT = ROOT / 'full74_local_consumer_r4'
EVIDENCE = REPO / 'evidence/C10_FOLDED_LOCAL_CONSUMER_20261030'
INSTRUMENT = REPO / 'tests/c10_prefix_consumer_pause.svh'
RETIRE_INSTRUMENT = REPO / 'tests/c10_retirement_consumer_pause.svh'
RETIREMENT_TRIGGER = False
PROBE_MARKER = 'LOCAL_CONSUMER_PREFIX_PASS_NOT_FULL74'
PROBE = '''
 initial begin
  wait(cpu_reports>=3);@(negedge clk);
  $display("LOCAL_CONSUMER_PROBE overlap=%0d packets=%0d hold=%0d",
   bank_pair_monitor.overlap[1],ep.engine.prefix01.diagnostic_packets,
   ep.engine.prefix01.diagnostic_ticks);
  if(!ep.engine.prefix01.diagnostic_released||ep.engine.prefix01.diagnostic_pause||
     bank_pair_monitor.overlap[1]==0||ep.engine.prefix01.diagnostic_packets!=51200)
   $fatal(1,"local actual-prefix coverage/packet count incomplete");
  if($test$plusargs("LOCAL_PREFIX_ONLY"))begin
   $display("LOCAL_CONSUMER_PREFIX_PASS_NOT_FULL74");$finish;
  end
 end
'''


def prepare():
    original = read(ROOT / 'full74/PREPARED.json')
    for field in ['rtl_inputs_sha256', 'runtime_inputs_sha256']:
        for path, digest in original[field].items():
            if sha(Path(path)) != digest:
                raise RuntimeError('frozen input changed: ' + path)
    OUT.mkdir(exist_ok=False)
    EVIDENCE.mkdir(exist_ok=False)
    lines = (ROOT / 'full74/sources.f').read_text().splitlines()
    prefix = next(Path(p) for p in original['rtl_inputs_sha256']
                  if Path(p).name == 'p125_graph74_prefix_shared.sv')
    old = prefix.read_text()
    anchor = ' assign pooled_s_valid=mv;assign mr=pooled_s_ready;'
    if old.count(anchor) != 1:
        raise RuntimeError('unambiguous production packet boundary required')
    replacement = INSTRUMENT.read_text()
    local = OUT / prefix.name
    local.write_text(old.replace(anchor, replacement))
    if local.read_text().replace(replacement, anchor) != old:
        raise RuntimeError('unaccounted production change')
    if RETIREMENT_TRIGGER:
        diagnosis = read(REPO/'evidence/C10_FOLDED_LOCAL_CONSUMER_20261030/read_only_timeline/RESULT.json')
        if diagnosis['status'] != 'OBSERVATION_COMPLETE_NOT_FUNCTIONAL_PASS':
            raise RuntimeError('causal timeline required')
        connection = '.clk,.rst_n,.s_valid(pv[1]),.s_ready(pr[1]),.s_quant(pq[1])'
        new_connection = ('.clk,.rst_n,.s_valid(pv[1]&&!diagnostic_retire_pause),'
                          '.s_ready(diagnostic_mirror_ready),.s_quant(pq[1])')
        text = local.read_text()
        if text.count(connection) != 1:
            raise RuntimeError('unambiguous retirement consumer connection')
        extra = RETIRE_INSTRUMENT.read_text()
        text = text.replace(connection, new_connection).replace(replacement, replacement+extra)
        if text.replace(replacement+extra,anchor).replace(new_connection,connection) != old:
            raise RuntimeError('unaccounted retirement consumer change')
        local.write_text(text)
    old_tb = (ROOT / 'full74/tb_graph74_freertos.sv').read_text()
    anchor_tb = ' integer heights[0:73]'
    if old_tb.count(anchor_tb) != 1:
        raise RuntimeError('frozen scoreboard anchor')
    tb = OUT / 'tb_graph74_freertos.sv'
    tb.write_text(old_tb.replace(anchor_tb, PROBE + anchor_tb))
    if RETIREMENT_TRIGGER:
        text = tb.read_text().replace('if(!ep.engine.prefix01.diagnostic_released||',
            'if(!ep.engine.prefix01.diagnostic_retire_released||!ep.engine.prefix01.diagnostic_released||')
        tb.write_text(text)
    for name, before, after in [('prefix', old, local.read_text()), ('test', old_tb, tb.read_text())]:
        (EVIDENCE / (name + '.patch')).write_text(''.join(difflib.unified_diff(
            before.splitlines(True), after.splitlines(True), fromfile='frozen', tofile='local_latency')))
    changed = {'prefix': 0, 'test': 0}
    for i, line in enumerate(lines):
        if line.endswith('/' + prefix.name):
            lines[i] = wsl(local)
            changed['prefix'] += 1
        elif line.endswith('/tb_graph74_freertos.sv'):
            lines[i] = wsl(tb)
            changed['test'] += 1
    if changed != {'prefix': 1, 'test': 1}:
        raise RuntimeError('source replacement count')
    (OUT / 'sources.f').write_text('\n'.join(lines) + '\n')
    for name in ['silu.mem', 'boot.memh', 'rtl/post/cy_exp.mem', 'rtl/post/cy_sigmoid.mem']:
        target = OUT / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / 'full74' / name, target)
    manifest = dict(original)
    for field in ['compile_command', 'runtime_command']:
        manifest[field] = [p.replace(wsl(ROOT / 'full74'), wsl(OUT)) for p in original[field]]
    manifest['rtl_inputs_sha256'] = {str(windows(p)): sha(windows(p)) for p in lines if p.startswith('/mnt/')}
    runtime = {}
    for path, digest in original['runtime_inputs_sha256'].items():
        try:
            target = str(OUT / Path(path).relative_to(ROOT / 'full74'))
        except ValueError:
            target = path
        runtime[target] = digest
    manifest.update(runtime_inputs_sha256=runtime, instrument_sha256=sha(INSTRUMENT),
        testbench_sha256=sha(tb), original_manifest_sha256=sha(ROOT / 'full74/PREPARED.json'),
        assertions='All frozen numeric/lifecycle/coverage assertions retained. Additional packet stability, symmetric handshake, 51200-packet and actual overlap checks.',
        stimulus='SIM_ONLY output1 packet consumer pauses before its first packet; releases once when both mirror slots fill and actual tile41 arrives. Other clients and all DDR ready signals unchanged. No DUT force, packet loss, data edits or production change.',
        budget='Compile360s; prefix200s; at most500000 NPU pause cycles. Full74 once1200s only if prefix passes. No scan/retry.',
        scope=original['scope'] + ' Isolated SIM_ONLY consumer-latency instrument; production prefix unchanged.')
    if RETIREMENT_TRIGGER:
        manifest.update(retirement_instrument_sha256=sha(RETIRE_INSTRUMENT),
            timeline_sha256=sha(REPO/'evidence/C10_FOLDED_LOCAL_CONSUMER_20261030/read_only_timeline/RESULT.json'),
            extra_stimulus='Additionally pause pixel consumer only at read_tile41 until actual tile42 write. Credit42<41+2 permits progress. Gate both valid/ready, preserve data/order; finite10000NPU clocks. Derived from measured231-cycle gap, not a stall/parameter scan.')
    write(OUT / 'PREPARED.json', manifest)
    write(EVIDENCE / 'PREPARED.json', manifest)


def execute(stage):
    full.FULL = OUT
    full.EVIDENCE = EVIDENCE
    if stage == 'compile':
        return full.execute(stage)
    if stage == 'run':
        if read(OUT / 'probe.json')['status'] != 'PASS_LOCAL_ACTUAL_PREFIX_NOT_FULL74':
            raise RuntimeError('prefix gate failed')
        return full.execute(stage)
    manifest = full.verify_inputs()
    if sha(INSTRUMENT) != manifest['instrument_sha256']:
        raise RuntimeError('instrument changed')
    if RETIREMENT_TRIGGER and sha(RETIRE_INSTRUMENT) != manifest['retirement_instrument_sha256']:
        raise RuntimeError('retirement instrument changed')
    compiled = read(OUT / 'compile.json')
    if compiled['status'] != 'PASS_PROCESS_ONLY' or sha(OUT / 'obj/sim') != compiled['sim_sha256']:
        raise RuntimeError('compiled identity')
    log = OUT / 'probe.log'
    if log.exists():
        raise RuntimeError('one local causal probe only')
    command = manifest['runtime_command'][:]
    command[command.index('1200s')] = '200s'
    command.append('+LOCAL_PREFIX_ONLY')
    start = time.monotonic()
    with log.open('wb') as stream:
        try:
            code = subprocess.run(command, cwd=OUT, stdout=stream, stderr=subprocess.STDOUT, timeout=220).returncode
        except subprocess.TimeoutExpired:
            code = None
    text = log.read_text(errors='replace')
    passed = code == 0 and PROBE_MARKER in text and 'LOCAL_CONSUMER_RELEASE' in text and '%Error' not in text
    result = dict(status='PASS_LOCAL_ACTUAL_PREFIX_NOT_FULL74' if passed else 'FAIL_LOCAL_ACTUAL_PREFIX',
        exit_code=code, seconds=round(time.monotonic()-start, 3), command=command, log_sha256=sha(log),
        scope=manifest['scope'], full74_qualified=False, soc_place_qualified=False)
    write(OUT / 'probe.json', result)
    for name in ['probe.json', 'probe.log', 'compile.json', 'compile.log']:
        shutil.copy2(OUT / name, EVIDENCE / name)
    print(json.dumps(result), flush=True)
    if not passed:
        raise RuntimeError('stop at first causal local probe failure; no Full74 or EDA')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['prepare', 'compile', 'probe', 'run'])
    parser.add_argument('--retirement-trigger', action='store_true')
    args = parser.parse_args()
    if args.retirement_trigger:
        RETIREMENT_TRIGGER = True
        OUT = ROOT/'full74_local_retirement_r5'
        EVIDENCE = REPO/'evidence/C10_FOLDED_LOCAL_RETIREMENT_20261030'
    if args.stage == 'prepare':
        prepare()
    else:
        execute(args.stage)
