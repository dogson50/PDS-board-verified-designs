"""Reanalyse a copied routed implementation with an explicit target FDC.

This is a timing diagnostic only: the PLL remains unchanged and bit generation
is disabled. PDS must report the requested frequency, otherwise the experiment
is rejected by run_pds.py. No source database is modified.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--base', type=Path, required=True)
    ap.add_argument('--output', type=Path, required=True)
    a = ap.parse_args()
    base, dst = a.base.resolve(), a.output.resolve()
    subprocess.run([sys.executable, str(HERE/'prepare_target_pnr.py'), '--output', str(dst),
                    '--seed', '4', '--mhz', '175', '--fanout', '128'], check=True)
    shutil.copy2(base/'D750.pds', dst/'D750.pds')
    for sub in ('syn_1', 'pnr_1/device_map', 'pnr_1/place_route'):
        shutil.copytree(base/'prj_tasks'/sub, dst/'prj_tasks'/sub)
    adf = dst/'prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf'
    script = f'''open_project {{{dst.as_posix()}/D750.pds}}
set_option max_threads 16
report_timing -force_to_run -input_db_file {{{adf.as_posix()}}} -max_path 100 -nworst 1 -report_max_skew -report_exception TRUE
save_project
exit
'''
    (dst/'resta.tcl').write_text(script)
    m = json.loads((dst/'INPUTS.json').read_text())
    m.update(base=str(base), copied_routed_adf_sha256=sha(adf),
             scope='routed database reuse; requested 175 MHz STA diagnostic only; original PLL; no bitstream')
    m['input_files']['resta.tcl'] = sha(dst/'resta.tcl')
    (dst/'INPUTS.json').write_text(json.dumps(m, indent=2)+'\n')

if __name__ == '__main__': main()
