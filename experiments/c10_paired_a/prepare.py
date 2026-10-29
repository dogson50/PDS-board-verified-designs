"""Prepare a row-pair port prototype, without changing any C10 production RTL."""
import argparse
import hashlib
import json
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__)
ap.add_argument('--out', type=Path, required=True)
args = ap.parse_args()
source = Path(__file__).with_name('paired_a_store.sv')
text = source.read_text()
if text.count('parameter PAIRED=1') != 1:
    raise RuntimeError('prototype parameter anchor changed')
args.out.mkdir(parents=True, exist_ok=False)
files = {}
for name, paired in (('baseline', 0), ('candidate', 1)):
    target = args.out / name / 'paired_a_store.sv'
    target.parent.mkdir()
    target.write_text(text.replace('parameter PAIRED=1', 'parameter PAIRED=' + str(paired)))
    files[name] = {'path': str(target), 'sha256': hashlib.sha256(target.read_bytes()).hexdigest()}
result = {
    'qualification': 'PORT_PROTOTYPE_NOT_INTEGRATED_C10_NO_FULL74_CLAIM',
    'hypothesis': '32 virtual 256x72 rows in 16 physical 512x72 banks; compact accesses serialized, native 18-bit rows paired into 36 bits',
    'expected_drm36k_baseline_candidate': [32, 16], 'expected_ddr_byte_delta': 0,
    'cost': 'Compact RAM service requires two phases; full frontend scheduler integration and throughput remain unmeasured',
    'risks': ['native byte enables', 'two live chain contexts', 'pending read versus pack write',
              'hold B weights until both A halves ready', 'Fence/reset/backpressure'],
    'gate': ['ModelSim + Verilator port correctness', 'actual PDS module DRM<=16',
             'integrate isolated frontend only after module gain', 'Full74 before one SoC synthesis'],
    'reject_if': ['no 16-bank physical mapping', 'unbounded buffering', 'context or Golden mismatch',
                  'excess LUT/routing cost', 'measured throughput unacceptable'],
    'budgets_seconds': {'directed': 90, 'module_synthesis': 180, 'full74_if_integrated': 900},
    'files': files,
}
(args.out / 'CANDIDATE.json').write_text(json.dumps(result, indent=2) + '\n')
print(json.dumps(result, indent=2))
