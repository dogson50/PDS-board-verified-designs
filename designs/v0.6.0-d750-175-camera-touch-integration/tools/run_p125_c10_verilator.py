"""Exercise the frozen C10 endpoint at CPU125/NPU50 without rewriting upstream RTL."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
from datetime import datetime
from pathlib import Path


def linux_path(path):
    path = path.resolve()
    return "/mnt/" + path.drive[0].lower() + path.as_posix()[2:]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--run-name", default="sim-verilator-mmio")
    parser.add_argument("--jobs", type=int, default=12)
    args = parser.parse_args()
    candidate = args.candidate.resolve()
    if Path(args.run_name).name != args.run_name:
        raise ValueError("run-name must be a single directory name")
    evidence = candidate / args.run_name
    evidence.mkdir(exist_ok=False)
    manifest = json.loads((candidate / "INPUT_MANIFEST.json").read_text(encoding="utf-8-sig"))
    stage = candidate / "input/project"
    source_paths = [p.replace("\\", "/") for p in manifest["sources"]]
    original_sources = [stage / p for p in source_paths
               if p.replace("\\", "/").startswith("snapshot/npu/p125_c10/")]
    if len(original_sources) != 49:
        raise ValueError("Expected all 49 frozen C10 production RTL files")
    # ModelSim 2020.4 and Verilator reject two nonblocking array-loop resets in
    # the otherwise frozen postprocessor. Make a simulator-only copy; PDS still
    # consumes the byte-exact source and this transformation is recorded.
    sim_root = evidence / "rtl"
    sources = []
    for original in original_sources:
        target = sim_root / original.name
        target.parent.mkdir(parents=True, exist_ok=True)
        data = original.read_text(encoding="utf-8")
        if original.name == "bbl_npu_yolo_post_candidate.sv":
            data = data.replace("for(k=0;k<MAX_CANDIDATES;k=k+1)suppressed_r[k]<=0;",
                                "for(k=0;k<MAX_CANDIDATES;k=k+1)suppressed_r[k]=0;")
        target.write_text(data, encoding="utf-8")
        sources.append(target)
    sources.append(Path(__file__).resolve().parents[1] / "tests/tb_p125_c10_mmio.sv")
    (evidence / "sources.f").write_text("\n".join(linux_path(p) for p in sources) + "\n", encoding="utf-8")
    prefix = ["wsl.exe", "-d", "Ubuntu-A", "--cd", linux_path(candidate), "--"]
    commands = [prefix + ["verilator", "--binary", "--timing", "--assert", "-Wno-fatal",
                "-DVERILATOR", "-j", str(args.jobs), "--Mdir", linux_path(evidence / "obj"),
                "--top-module", "tb_p125_c10_mmio", "-f", linux_path(evidence / "sources.f")],
                prefix + [linux_path(evidence / "obj/Vtb_p125_c10_mmio")]]
    codes = []
    for name, command in zip(("build", "mmio"), commands):
        with (evidence / (name + ".log")).open("w", encoding="utf-8") as log:
            codes.append(subprocess.run(command, stdout=log, stderr=subprocess.STDOUT).returncode)
        if codes[-1]:
            break
    text = (evidence / "mmio.log").read_text(encoding="utf-8", errors="replace") if len(codes) == 2 else ""
    passed = codes == [0, 0] and "P125_C10_MMIO_CDC_PASS" in text and not re.search(r"%Error|Assertion failed", text)
    result = {"updated_at": datetime.now().astimezone().isoformat(), "passed": passed,
              "status": "PASS" if passed else "FAIL", "exit_codes": codes,
              "scope": "Frozen C10 endpoint MMIO/backpressure, invalid-command IRQ, reset and stalled NR request at CPU125/NPU50. Behavioral APM. Not full74 or board qualification.",
              "commands": commands, "source_sha256": {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in original_sources},
              "simulator_transform": "Two postprocessor suppressed_r reset assignments changed to blocking assignment in untracked sim copy only."}
    (evidence / "RESULT.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({k: v for k, v in result.items() if k not in ("source_sha256", "commands")}))
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
