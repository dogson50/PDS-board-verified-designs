"""Observe retained failed prefix without compiling or modifying RTL."""
from pathlib import Path
import argparse
import json
import shutil
import subprocess
import time

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl

BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/folded_mac_feedback_r1/full74_consumer_pressure_r3')
OUT = BASE/'dependency_observer'
EVIDENCE = REPO/'evidence/C10_FOLDED_CONSUMER_PRESSURE_20261030/dependency_observer'
SOURCE = REPO/'tests/c10_folded_dependency_observe.cpp'


def main():
    manifest = read(BASE/'PREPARED.json')
    if read(BASE/'probe.json')['status'] != 'FAIL_ACTUAL_CONSUMER_PREFIX_COVERAGE':
        raise RuntimeError('observer only applies to the retained failed prefix')
    for key in ['rtl_inputs_sha256', 'runtime_inputs_sha256']:
        for path, digest in manifest[key].items():
            if sha(Path(path)) != digest:
                raise RuntimeError('original failed input changed: '+path)
    obj = BASE/'obj'
    dependencies = [obj/'Vtb_graph74__ALL.a', *[obj/(n+'.o') for n in
                    ['verilated', 'verilated_timing', 'verilated_threads']]]
    original = {str(p):sha(p) for p in [BASE/'obj/sim', BASE/'probe.log', *dependencies]}
    OUT.mkdir(exist_ok=False)
    EVIDENCE.mkdir(exist_ok=False)
    command = ['wsl', '-d', 'Ubuntu-A', '--', 'g++', '-O2', '-std=c++20', '-fcoroutines',
               '-I'+wsl(obj), '-I/usr/share/verilator/include', '-I/usr/share/verilator/include/vltstd',
               wsl(SOURCE), *[wsl(p) for p in dependencies], '-pthread', '-latomic', '-o', wsl(OUT/'observe')]
    rows = []
    for name, cmd, budget in [('link', command, 60), ('observe', [
            'wsl', '-d', 'Ubuntu-A', '--cd', wsl(BASE), '--', 'timeout', '--signal=TERM',
            '--kill-after=5s', '100s', wsl(OUT/'observe'),
            *manifest['runtime_command'][manifest['runtime_command'].index('./obj/sim')+1:]], 115)]:
        log = OUT/(name+'.log')
        started = time.monotonic()
        with log.open('wb') as stream:
            try:
                code = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT, timeout=budget).returncode
            except subprocess.TimeoutExpired:
                code = None
        rows.append(dict(name=name, exit_code=code, seconds=round(time.monotonic()-started, 3),
                         command=cmd, log_sha256=sha(log)))
        shutil.copy2(log, EVIDENCE/log.name)
        write(OUT/'RESULT.json', dict(status='RUNNING_OR_FAIL', steps=rows))
        if code != 0:
            raise RuntimeError('observer failed: '+name)
    if 'DEPENDENCY_OBSERVATION_COMPLETE_NOT_TEST_PASS' not in (OUT/'observe.log').read_text(errors='replace'):
        raise RuntimeError('missing bounded observation marker')
    if any(sha(Path(p)) != digest for p, digest in original.items()):
        raise RuntimeError('retained model/evidence changed')
    result = dict(status='OBSERVATION_COMPLETE_NOT_FUNCTIONAL_PASS', steps=rows,
                  source_sha256={str(SOURCE):sha(SOURCE)}, retained_dependencies_sha256=original,
                  original_manifest_sha256=sha(BASE/'PREPARED.json'),
                  scope='Read-only linked harness, same failed compiled RTL and stimulus. Stops20UI clocks before original fatal. No Full74/SoC/Place qualification.')
    write(OUT/'RESULT.json', result)
    write(EVIDENCE/'RESULT.json', result)
    print(json.dumps(result), flush=True)


def diagnose():
    result=read(OUT/'RESULT.json')
    if result['status']!='OBSERVATION_COMPLETE_NOT_FUNCTIONAL_PASS':raise RuntimeError('missing read-only observation')
    rows=[]
    for line in (OUT/'observe.log').read_text(errors='replace').splitlines():
        if line.startswith('DEPENDENCY '):
            row=dict(token.split('=',1) for token in line.split()[1:])
            rows.append(row)
    if len(rows)!=5 or any(r['iv']!='6' or r['ir']!='1' or r['ready_rows']!='0' or
            r['output0_ready']!='3' or r['output1_ready']!='1' or
            r['rgb0_ready']!='3' or r['rgb1_ready']!='3' or r['retire_fill']!='20' or
            r['ddr_addr']!='011431a0' or r['ddr_ready']!='0' for r in rows):
        raise RuntimeError('unexpected dependency trace; inspect before drawing conclusion')
    manifest=read(BASE/'PREPARED.json')
    sources={p:d for p,d in manifest['rtl_inputs_sha256'].items() if Path(p).name in
             ['p125_graph74_prefix_shared.sv','p125_frozen_ingress.sv','p125_window_gather4.sv',
              'p125_feature_mirror_packets_external.sv']}
    diagnosis=dict(status='CAUSAL_STIMULUS_HEAD_OF_LINE_BLOCK_CONFIRMED_NOT_COMPUTE_FAILURE',
        rows=rows,observation_result_sha256=sha(OUT/'RESULT.json'),source_sha256=sources,
        dependency_chain=[
            'DDR WREADY held at actual op0 activation write011431a0; writer and output0 banks full.',
            'Both preprocess mirror ready_bank=3, load/execute stripes4/2; ingress pending bits110, ready001.',
            'Frozen ingress requires every pending consumer ready before next emit; camera valid1/ready0.',
            'window0 loaded16rows; window1 loaded8rows but next output tile_y4 lacks ready_rows.',
            'Actual op1 producer idle at tile20 (640pixels); output1 has one completed stripe, not two full slots.'
        ],decision='Stop this whole-write-channel hold approach. Longer hold cannot create input rows. No retry, no Full74/SoC/Place/Route qualification and no arithmetic failure verdict.',
        limits='This proves the retained test stimulus head-of-line dependency, not the unique FPGA routing root cause or impossibility of all legal coverage stimuli. Original Golden/assertions/failures unchanged.')
    write(EVIDENCE/'DIAGNOSIS.json',diagnosis)
    print(diagnosis['status'],flush=True)


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--diagnose',action='store_true')
    if parser.parse_args().diagnose:diagnose()
    else:main()
