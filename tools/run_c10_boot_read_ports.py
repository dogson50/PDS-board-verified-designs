"""Bounded cycle-exact and scoreboard qualification of an isolated Boot SRAM candidate."""
import argparse
import json
from pathlib import Path
import re

from run_c10_single_stripe import BIN, REPO, linux, run, sha


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--candidate', type=Path, required=True)
    ap.add_argument('--stage', choices=['modelsim', 'verilator'], required=True)
    ap.add_argument('--label', help='Fresh revision label for an improved directed test')
    args = ap.parse_args()
    root = args.candidate.resolve()
    label = args.label or args.stage
    if not re.fullmatch(r'[a-z0-9_]+', label):
        raise RuntimeError('invalid test revision label')
    out = root / label
    out.mkdir(exist_ok=False)
    top = 'tb_c10_boot_read_ports'
    sources = [root / 'soc_boot_sram_base.v', root / 'soc_boot_sram.v', REPO / 'tests' / (top + '.sv')]
    if args.stage == 'modelsim':
        ini = out / 'modelsim.ini'
        ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
        steps = [([BIN / 'vlib.exe', 'work'], 'vlib', 30),
                 ([BIN / 'vlog.exe', '-sv', '-modelsimini', ini, '-work', 'work',
                   '+incdir+' + root.as_posix()] + sources, 'compile', 60),
                 ([BIN / 'vsim.exe', '-batch', '-modelsimini', ini, '-onfinish', 'stop', 'work.' + top,
                   '-do', 'onerror {quit -code 1}; run -all; quit -code 0'], 'run', 60)]
    else:
        prefix = ['wsl.exe', '-d', 'Ubuntu-A', '--cd', linux(out), '--']
        steps = [(prefix + ['verilator', '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '4',
                           '--top-module', top, '--Mdir', 'obj', '-o', 'sim', '+incdir+' + linux(root)] +
                  [linux(p) for p in sources], 'compile', 120), (prefix + ['./obj/sim'], 'run', 60)]
    result = {'qualification': 'ISOLATED_BOOT_AXI_CYCLE_EXACT_NOT_SOC_OR_BOARD',
              'inputs': {str(p): sha(p) for p in sources + [root / 'soc_address_map.vh']}, 'steps': []}
    for cmd, name, budget in steps:
        entry = run(cmd, out, name, budget)
        result['steps'].append(entry)
        if entry['exit_code']:
            break
    text = (out / 'run.log').read_text(errors='replace') if (out / 'run.log').exists() else ''
    result['status'] = 'PASS' if len(result['steps']) == len(steps) and all(
        s['exit_code'] == 0 for s in result['steps']) and 'C10_BOOT_READ_PORTS_PASS' in text and not re.search(
            r'\*\* (Fatal|Error)|%Error|Assertion failed', text) else 'FAIL'
    result['markers'] = [line for line in text.splitlines() if 'C10_BOOT_READ_PORTS_PASS' in line]
    (out / 'RESULT.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, indent=2))
    return 0 if result['status'] == 'PASS' else 1


if __name__ == '__main__':
    raise SystemExit(main())
