"""Exhaust the bank-mux versus lane-local sticky-error Boolean identity."""
import argparse
from itertools import product
import json
from pathlib import Path


def audit():
    checks = 0
    for banks in product(range(4), repeat=4):
        for pad in range(16):
            active = [lane for lane in range(4) if not (pad >> lane) & 1]
            last = {banks[lane]: lane for lane in active}
            duplicate = len(last) != len(active)
            for equal in range(16):
                for wb in range(4):
                    for piece in (False, True):
                        targets = [wb, (wb + 1) % 4] if piece else [wb]
                        old = duplicate or any(bank in last and (equal >> last[bank]) & 1 for bank in targets)
                        new = duplicate or any(banks[lane] in targets and (equal >> lane) & 1 for lane in active)
                        assert bool(old) == bool(new), (banks, pad, equal, wb, piece)
                        checks += 1
    return {"pass": True, "checks": checks, "scope": "All pad masks, bank selections, write banks, single/dual-bank writes and arbitrary per-lane address equality; original duplicate-bank error retained. issue/put gates unchanged."}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    result = audit()
    if args.output:
        args.output.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result))
