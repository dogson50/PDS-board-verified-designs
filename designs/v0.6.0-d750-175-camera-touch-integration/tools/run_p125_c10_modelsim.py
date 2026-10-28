"""Run C10 MAC and V1 shared-DMA tests with ModelSim; not full74 qualification."""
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--run-name", default="sim-directed")
    parser.add_argument("--modelsim", type=Path, default=Path("A:/modletech64_2020.4/win64"))
    args = parser.parse_args()
    candidate = args.candidate.resolve()
    design = Path(__file__).resolve().parents[1]
    manifest_path = candidate / "INPUT_MANIFEST.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8-sig"))
    stage = candidate / "input/project"
    if Path(args.run_name).name != args.run_name:
        raise ValueError("run-name must be a single directory name")
    evidence = candidate / args.run_name
    evidence.mkdir(exist_ok=False)
    ini = evidence / "modelsim.ini"
    shutil.copy2(args.modelsim.parent / "modelsim.ini", ini)
    ini.chmod(stat.S_IWRITE | stat.S_IREAD)

    def run(tool, options, name, timeout=300):
        with (evidence / (name + ".log")).open("w", encoding="utf-8") as stream:
            completed = subprocess.run([str(args.modelsim / tool)] + options, cwd=candidate,
                                       stdout=stream, stderr=subprocess.STDOUT, timeout=timeout)
        return completed.returncode, (evidence / (name + ".log")).read_text(encoding="utf-8", errors="replace")

    lib = evidence / "work"
    for tool, options in (("vlib.exe", [str(lib)]),
                          ("vmap.exe", ["-modelsimini", str(ini), "work", str(lib)])):
        code, text = run(tool, options, tool[:-4])
        if code:
            raise RuntimeError(text[-3000:])
    source_paths = [p.replace("\\", "/") for p in manifest["sources"]]
    sources = [stage / "snapshot/npu/p125_c10" / name for name in (
        "bbl_mac2_s8_apm.sv", "bbl_mac2_s8_exact.sv")]
    sources += [stage / p for p in source_paths if p.startswith("imports/b044/ddr/") and Path(p).suffix in (".v", ".sv")]
    sources += [stage / "snapshot/npu/tests/shared_dma_fixture.sv"]
    sources += [design / "tests" / (name + ".sv") for name in (
        "tb_p125_c10_mac", "tb_p125_c10_dma")]
    source_list = evidence / "sources.f"
    source_list.write_text("\n".join(p.as_posix() for p in sources) + "\n", encoding="utf-8")
    # Upstream supplies this cycle-accurate arithmetic model for non-vendor simulation.
    # Vendor APM mapping is exercised by the actual PDS synthesis, not this model.
    code, text = run("vlog.exe", ["-quiet", "-sv", "+define+VERILATOR", "-modelsimini", str(ini),
                                  "-work", "work", "-f", str(source_list)], "compile")
    if code:
        raise RuntimeError(text[-7000:])
    results = []
    for name, marker in (("mac", "P125_C10_MAC_GOLDEN_PASS"),
                         ("dma", "P125_C10_SHARED_DMA_PASS")):
        code, text = run("vsim.exe", ["-batch", "-quiet", "-modelsimini", str(ini),
                                      "work.tb_p125_c10_" + name,
                                      "-do", "onerror {quit -code 2}; run -all; quit -code 0"], name)
        passed = code == 0 and marker in text and not re.search(r"\*\* (Fatal|Error)", text)
        results.append({"name": name, "status": "PASS" if passed else "FAIL", "exit_code": code,
                        "log": name + ".log", "markers": [s for s in text.splitlines() if marker in s]})
        print(json.dumps(results[-1]), flush=True)
        report = {"updated_at": datetime.now().astimezone().isoformat(),
                  "input_manifest_sha256": hashlib.sha256(manifest_path.read_bytes()).hexdigest(),
                  "scope": "Signed INT8 model Golden; V1 physical DMA RTL with AXI RAM model. Complete endpoint tested separately with Verilator because frozen C10 uses forward declarations unsupported by ModelSim2020.4. Not full74, vendor APM simulation, complete SoC or board qualification.",
                  "rtl_sha256": {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in sources},
                  "tests": results, "passed": len(results) == 2 and all(r["status"] == "PASS" for r in results)}
        (evidence / "RESULT.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return 0 if all(r["status"] == "PASS" for r in results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
