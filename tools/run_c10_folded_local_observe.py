"""Read the retained local-consumer failure without compiling/driving RTL."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import time

from run_c10_folded_local_consumer import OUT as BASE, EVIDENCE
from run_c10_boot_placement import REPO, read, write, sha
from run_c10_sd_cpu import wsl


def main():
    manifest = read(BASE/'PREPARED.json')
    if read(BASE/'probe.json')['status'] != 'FAIL_LOCAL_ACTUAL_PREFIX':
        raise RuntimeError('only diagnose retained failure')
    for field in ['rtl_inputs_sha256', 'runtime_inputs_sha256']:
        for path, digest in manifest[field].items():
            if sha(Path(path)) != digest:
                raise RuntimeError('retained input changed')
    obj = BASE/'obj'
    deps = [obj/'Vtb_graph74__ALL.a', *[obj/(n+'.o') for n in
            ['verilated', 'verilated_timing', 'verilated_threads']]]
    protected = {str(p):sha(p) for p in [BASE/'obj/sim', BASE/'probe.log', *deps]}
    source = REPO/'tests/c10_folded_local_observe.cpp'
    out = BASE/'read_only_timeline'
    out.mkdir(exist_ok=False)
    archive = EVIDENCE/'read_only_timeline'
    archive.mkdir(exist_ok=False)
    link = ['wsl','-d','Ubuntu-A','--','g++','-O2','-std=c++20','-fcoroutines',
            '-I'+wsl(obj),'-I/usr/share/verilator/include','-I/usr/share/verilator/include/vltstd',
            wsl(source),*[wsl(p) for p in deps],'-pthread','-latomic','-o',wsl(out/'observe')]
    runtime = ['wsl','-d','Ubuntu-A','--cd',wsl(BASE),'--','timeout','--signal=TERM',
               '--kill-after=5s','100s',wsl(out/'observe'),
               *manifest['runtime_command'][manifest['runtime_command'].index('./obj/sim')+1:]]
    rows = []
    for name, command, budget in [('link',link,60),('observe',runtime,115)]:
        start = time.monotonic()
        log = out/(name+'.log')
        with log.open('wb') as stream:
            code = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT, timeout=budget).returncode
        rows.append(dict(name=name,command=command,seconds=round(time.monotonic()-start,3),
                         exit_code=code,log_sha256=sha(log)))
        shutil.copy2(log,archive/log.name)
        if code != 0:
            write(archive/'FAILURE.json',dict(steps=rows))
            raise RuntimeError('observer failed '+name)
    if 'LOCAL_TIMELINE_COMPLETE_OBSERVATION_NOT_PASS' not in (out/'observe.log').read_text(errors='replace'):
        raise RuntimeError('missing bounded observation')
    if any(sha(Path(p)) != digest for p,digest in protected.items()):
        raise RuntimeError('retained model changed')
    result = dict(status='OBSERVATION_COMPLETE_NOT_FUNCTIONAL_PASS',steps=rows,
                  source_sha256=sha(source),protected_sha256=protected,
                  manifest_sha256=sha(BASE/'PREPARED.json'),full74_qualified=False)
    write(out/'RESULT.json',result)
    write(archive/'RESULT.json',result)
    print(json.dumps(result),flush=True)


def diagnose():
    archive = EVIDENCE/'read_only_timeline'
    result = read(archive/'RESULT.json')
    if result['status'] != 'OBSERVATION_COMPLETE_NOT_FUNCTIONAL_PASS':
        raise RuntimeError('retained observation required')
    target = archive/'DIAGNOSIS.json'
    if target.exists():
        raise RuntimeError('completed diagnosis is immutable')
    rows = [dict(token.split('=',1) for token in line.split()[1:])
            for line in (archive/'observe.log').read_text(errors='replace').splitlines()
            if line.startswith('LOCAL_TIMELINE ')]
    full = next(row for row in rows if row['fill']=='42' and row['read']=='40' and row['ready']=='3')
    drained = next(row for row in rows if row['read']=='42' and row['ready']=='0')
    incoming = next(row for row in rows if row['put']=='1' and row['tag']=='1344')
    # Frozen testbench clock period10ns; these observation timestamps are ps.
    gap = (int(incoming['t'])-int(drained['t']))//10000
    if gap != 231 or any(int(row['overlap']) != 0 for row in rows):
        raise RuntimeError('unexpected timeline; do not infer the saved diagnosis')
    record = dict(status='MEASURED_CONSUMER_DRAINS_BEFORE_NEXT_PRODUCER_NOT_DATA_OR_COLLISION_FAILURE',
        observation_result_sha256=sha(archive/'RESULT.json'),
        source_log_sha256=sha(archive/'observe.log'),two_real_banks_full=full,
        tile41_drained=drained,tile42_first_write=incoming,gap_npu_clocks=gap,
        premise='Production prefix credit for tile42 is42<read_watermark41+2; holding tile41 consumer does not close that credit.',
        scope='Read-only observation of the failed r4 executable; not a Full74 PASS or physical congestion root-cause proof.',
        decision='One causal pixel-consumer test at tile41 until actual tile42 write, symmetric valid/ready and finite10000-clock budget; all original assertions retained. No global DDR hold or parameter scan.')
    write(target,record)
    print(json.dumps(record),flush=True)


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--diagnose',action='store_true')
    if parser.parse_args().diagnose:
        diagnose()
    else:
        main()
