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


HERE = Path(__file__).resolve().parent


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=9)
    ap.add_argument('--mhz', type=int, choices=(175, 180), required=True)
    args = ap.parse_args()
    dst = args.output.resolve()
    if dst.exists():
        raise FileExistsError(dst)
    prepare = HERE / 'prepare_pnr.py'
    subprocess.run(['D:\\Anaconda\\python.exe', str(prepare), '--output', str(dst), '--seed', str(args.seed)], check=True)
    fdc = dst / 'main170.fdc'
    text = fdc.read_text(encoding='utf-8')
    old = re.search(r'-multiply_by \{34\} -divide_by \{25\}', text)
    if not old:
        raise RuntimeError('expected 170 MHz generated-clock ratio not found')
    ratio = {175: ('35', '24'), 180: ('36', '25')}[args.mhz]
    text = text[:old.start()] + f'-multiply_by {{{ratio[0]}}} -divide_by {{{ratio[1]}}}' + text[old.end():]
    text = text.replace('170 MHz timing screen', f'{args.mhz} MHz diagnostic timing screen', 1)
    fdc.write_text(text, encoding='utf-8')
    # reproduce.tcl adds this file by path; only its copied FDC is changed.
    inp = json.loads((dst / 'INPUTS.json').read_text(encoding='utf-8'))
    inp['diagnostic_target_mhz'] = args.mhz
    inp['diagnostic_seed'] = args.seed
    inp['target_fdc_sha256'] = sha(fdc)
    inp['scope'] = 'diagnostic target clock; unchanged 170 MHz PLL RTL; no bitstream or board claim'
    (dst / 'INPUTS.json').write_text(json.dumps(inp, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({k: inp[k] for k in ('diagnostic_target_mhz', 'diagnostic_seed', 'target_fdc_sha256', 'scope')}, indent=2))


if __name__ == '__main__':
    main()
