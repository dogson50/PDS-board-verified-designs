"""Run the isolated feature-pool contract test with ModelSim."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import stat
import subprocess
from datetime import datetime
from pathlib import Path


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--run-name", default="sim-feature-pool")
    parser.add_argument("--modelsim", type=Path, default=Path("A:/modletech64_2020.4/win64"))
    args = parser.parse_args()
    candidate = args.candidate.resolve()
    evidence = candidate / args.run_name
    evidence.mkdir(exist_ok=False)
    ini = evidence / "modelsim.ini"
    shutil.copy2(args.modelsim.parent / "modelsim.ini", ini)
    ini.chmod(stat.S_IWRITE | stat.S_IREAD)
    lib = evidence / "work"
    common = ["-modelsimini", str(ini), "-work", "work"]
    def run(tool: str, options: list[str], log_name: str) -> tuple[int, str]:
        log = evidence / f"{log_name}.log"
        completed = subprocess.run([str(args.modelsim / tool), *options], cwd=evidence,
                                   stdout=log.open("w", encoding="utf-8"),
                                   stderr=subprocess.STDOUT)
        return completed.returncode, log.read_text(encoding="utf-8", errors="replace")

    code, _ = run("vlib.exe", [str(lib)], "vlib")
    if code:
        raise SystemExit("vlib failed")
    code, _ = run("vmap.exe", [*common[:1], str(ini), "work", str(lib)], "vmap")
    if code:
        raise SystemExit("vmap failed")
    source = candidate / "input/project/snapshot/npu/p125_c10/p125_graph74_fabric.sv"
    testbench = Path(__file__).resolve().parents[1] / "tests/tb_feature_storage_pool_3x640.sv"
    source_text = source.read_text(encoding="utf-8-sig")
    module_start = source_text.index("module p125_feature_storage_pool(")
    module_end = source_text.index("\nendmodule", module_start) + len("\nendmodule")
    isolated_source = evidence / "p125_feature_storage_pool.sv"
    isolated_source.write_text(source_text[module_start:module_end] + "\n", encoding="utf-8")
    source_list = evidence / "sources.f"
    source_list.write_text(f"{isolated_source.as_posix()}\n{testbench.as_posix()}\n", encoding="utf-8")
    code, compile_text = run("vlog.exe", ["-sv", *common, "-f", str(source_list)], "compile")
    if code:
        (evidence / "RESULT.json").write_text(json.dumps({
            "updated_at": datetime.now().astimezone().isoformat(), "status": "FAIL",
            "stage": "compile", "source_sha256": sha256(source)}, indent=2) + "\n", encoding="utf-8")
        print(compile_text[-4000:])
        return 1
    code, sim_text = run("vsim.exe", ["-batch", "-quiet", *common[:1], str(ini),
                                      "work.tb_feature_storage_pool_3x640",
                                      "-do", "onerror {quit -code 2}; run -all; quit -code 0"], "run")
    passed = code == 0 and "FEATURE_POOL_3X640_PASS" in sim_text and not re.search(r"\*\* (Fatal|Error)", sim_text)
    result = {
        "updated_at": datetime.now().astimezone().isoformat(),
        "status": "PASS" if passed else "FAIL", "exit_code": code,
        "source_sha256": sha256(source), "testbench_sha256": sha256(testbench),
        "marker": "FEATURE_POOL_3X640_PASS" if passed else None,
        "scope": "Four banks, six segment boundaries per phase, synchronous read, invalid-address guard; isolated pool contract only.",
        "full74": "PENDING", "synthesis": "PENDING", "pnr_sta": "NOT_STARTED", "board": "NOT_STARTED",
    }
    (evidence / "RESULT.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
