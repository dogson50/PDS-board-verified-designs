"""Limit SRL extraction only on the two store-forward byte-mask stages.

No state, enable, reset, latency, or Boolean behavior is changed. The hypothesis
is that separate flip-flops give the placer more freedom on the measured
WRITE_MASK -> load bypass -> late-ALU path than a shared SRL cell.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent

def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=8)
    a = ap.parse_args()
    dst = a.output.resolve()
    subprocess.run([sys.executable, str(HERE/'prepare_target_pnr.py'),
                    '--output', str(dst), '--seed', str(a.seed), '--mhz', '175',
                    '--fanout', '128'], check=True)
    src = dst/'snapshot/source/d2el/VexiiRiscv.v'
    before = sha(src)
    text = src.read_text(encoding='utf8')
    for stage in (3, 4):
        pattern = rf'(  reg\s+\[3:0\]\s+execute_ctrl{stage}_up_LsuL1Plugin_logic_EVENT_WRITE_MASK_lane0);'
        text, n = re.subn(pattern, r'\1 /* synthesis syn_srlstyle = "registers" */;', text)
        assert n == 1, (stage, n)
    src.write_text(text, encoding='utf8')
    manifest_path = dst/'INPUTS.json'
    m = json.loads(manifest_path.read_text())
    m['rtl_change'] = 'syn_srlstyle=registers on store-forward mask stages 3 and 4; no behavior change'
    m['original_cpu_sha256'] = before
    m['candidate_cpu_sha256'] = sha(src)
    m['input_files'][src.relative_to(dst).as_posix()] = sha(src)
    lines = (dst/'reproduce.tcl').read_text().splitlines()
    end = lines.index('wait_on_tasks [get_tasks {syn_1}] -to_action synthesize') + 1
    (dst/'synth.tcl').write_text('\n'.join(lines[:end])+ '\nsave_project\nexit\n')
    m['input_files']['synth.tcl'] = sha(dst/'synth.tcl')
    manifest_path.write_text(json.dumps(m, indent=2)+'\n')
    print(json.dumps({k: m[k] for k in ('rtl_change','original_cpu_sha256','candidate_cpu_sha256')}))

if __name__ == '__main__':
    main()
