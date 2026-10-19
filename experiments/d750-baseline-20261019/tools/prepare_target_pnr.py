"""Prepare a clean target-period PDS run from the frozen D750 archive.

This changes only the diagnostic generated-clock ratio in the copied FDC. The
170-MHz PLL RTL and all production sources remain unchanged, so the result is
an implementation timing what-if until a matching PLL/bitstream is generated.
"""
from pathlib import Path
import argparse
import hashlib
import json
import re
import subprocess
import sys
from fractions import Fraction


HERE = Path(__file__).resolve().parent


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=9)
    ap.add_argument('--mhz', type=int, required=True)
    ap.add_argument('--fanout', type=int, default=64)
    ap.add_argument('--lut6d', action='store_true')
    args = ap.parse_args()
    dst = args.output.resolve()
    if dst.exists():
        raise FileExistsError(dst)
    prepare = HERE / 'prepare_pnr.py'
    if args.mhz <= 0 or args.fanout <= 0:
        ap.error('frequency and fanout must be positive')
    subprocess.run([sys.executable, str(prepare), '--output', str(dst), '--seed', str(args.seed)], check=True)
    fdc = dst / 'main170.fdc'
    text = fdc.read_text(encoding='utf-8')
    old = re.search(r'-multiply_by \{34\} -divide_by \{25\}', text)
    if not old:
        raise RuntimeError('expected 170 MHz generated-clock ratio not found')
    ref_line = next((line for line in text.splitlines() if line.startswith('create_clock ') and '-name {ref_clk}' in line), '')
    ref = re.search(r'-period\s+\{?([\d.]+)', ref_line)
    if not ref:
        raise RuntimeError('cannot determine ref_clk period')
    reference_mhz = Fraction(1000) / Fraction(ref[1])
    target_ratio = Fraction(args.mhz) / reference_mhz
    ratio = (target_ratio.numerator, target_ratio.denominator)
    text = text[:old.start()] + f'-multiply_by {{{ratio[0]}}} -divide_by {{{ratio[1]}}}' + text[old.end():]
    text = text.replace('170 MHz timing screen', f'{args.mhz} MHz diagnostic timing screen', 1)
    fdc.write_text(text, encoding='utf-8')
    script_path = dst / 'reproduce.tcl'
    script = script_path.read_text(encoding='utf-8')
    script, count = re.subn(r'(fanout_guide\s+\{?)64', lambda m: m[1] + str(args.fanout), script)
    assert count == 3, count
    if args.lut6d:
        marker = 'launch_tasks [get_tasks {pnr_1}] -to_action place'
        script = script.replace(marker, 'set_option -options {logic_optimize_lut6d TRUE} [get_actions place -of_objects [get_tasks pnr_1]]\n' + marker)
    # Timing diagnostics must never automatically generate a mismatched-PLL bit.
    script = re.sub(r'^(?:launch_tasks|wait_on_tasks)[^\n]*-to_action gen_bit_stream\n', '', script, flags=re.M)
    script = re.sub(r'(max_path\s+\{?)1000', r'\g<1>100', script)
    script_path.write_text(script, encoding='utf-8')
    # reproduce.tcl adds this file by path; only its copied FDC is changed.
    inp = json.loads((dst / 'INPUTS.json').read_text(encoding='utf-8'))
    inp['diagnostic_target_mhz'] = args.mhz
    inp['diagnostic_seed'] = args.seed
    inp['target_fdc_sha256'] = sha(fdc)
    inp['reference_mhz'] = float(reference_mhz)
    inp['actual_requested_mhz'] = float(reference_mhz * target_ratio)
    inp['fanout_guide'] = args.fanout
    inp['logic_optimize_lut6d'] = args.lut6d
    inp['tcl_sha256'] = sha(script_path)
    for path in (fdc, script_path):
        inp['input_files'][path.name] = sha(path)
    inp['scope'] = 'diagnostic target clock; unchanged 170 MHz PLL RTL; no bitstream or board claim'
    (dst / 'INPUTS.json').write_text(json.dumps(inp, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({k: inp[k] for k in ('diagnostic_target_mhz', 'diagnostic_seed', 'target_fdc_sha256', 'scope')}, indent=2))


if __name__ == '__main__':
    main()
