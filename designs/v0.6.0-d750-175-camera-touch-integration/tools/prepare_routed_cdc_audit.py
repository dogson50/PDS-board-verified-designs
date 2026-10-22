#!/usr/bin/env python3
"""Isolate a routed checkpoint from a failed PDS design-workspace cache."""
import argparse
import hashlib
import json
import shutil
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    source, output = args.candidate.resolve(), args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    shutil.copytree(source / "input", output / "input")
    files = [Path("SOC150_NPU1.pds"), Path("INPUT_MANIFEST.json"),
             Path("soc150_cdc_review.scf"), Path("soc_combined_review.scf")]
    for pattern in ("prj_tasks/syn_1/compile/*.adf", "prj_tasks/syn_1/synthesize/*.adf",
                    "prj_tasks/pnr_1/device_map/*.adf", "prj_tasks/pnr_1/device_map/*.pcf",
                    "prj_tasks/pnr_1/place_route/*.adf"):
        files.extend(path.relative_to(source) for path in source.glob(pattern))
    for relative in files:
        target = output / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source / relative, target)
    report = {"source": str(source), "scope": "Identical physical checkpoint; isolated STA diagnostic only",
              "files": {str(path): hashlib.sha256((output / path).read_bytes()).hexdigest() for path in files},
              "github_push_allowed": False}
    (output / "CHECKPOINT_AUDIT_INPUTS.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(output)


if __name__ == "__main__":
    main()
