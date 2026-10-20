"""Clone EQ8 and force a physical copy of the lane-0 -> lane-1 bypass bus.

The current worst CPU path crosses the lane-0 writeback result into the lane-1
RS1 bypass mux and then into the JALR target adder.  This candidate preserves
the exact combinational behavior but gives that cross-lane bus a kept physical
source so placement may duplicate/localize the high-fanout route.
"""
from __future__ import annotations

from pathlib import Path
import argparse, hashlib, json, shutil

IGNORED_DIRS = {"prj_tasks", "logbackup"}
IGNORED_FILES = {"D750.pds", "flow.log", "run.log", "RUN_STATUS.json", "RESULT.json", "timing_summary.txt", "cpu_paths.txt"}


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def clone(base: Path, dst: Path) -> None:
    for item in base.iterdir():
        if item.name in IGNORED_DIRS or item.name in IGNORED_FILES:
            continue
        target = dst / item.name
        if item.is_dir(): shutil.copytree(item, target)
        else: shutil.copy2(item, target)


def patch(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    original = sha(path)
    decl = "  wire       [31:0]   execute_ctrl2_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0;\n"
    new_decl = decl + "  (* keep = \"true\" *) wire [31:0] execute_ctrl2_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0_lane1copy;\n"
    if text.count(decl) != 1: raise RuntimeError("stage2 writeback declaration anchor is not unique")
    text = text.replace(decl, new_decl, 1)
    assign = "  assign execute_ctrl2_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0 = execute_ctrl2_lane0_integer_WriteBackPlugin_logic_DATA_lane0_bypass;\n"
    if text.count(assign) != 1: raise RuntimeError("stage2 writeback assignment anchor is not unique")
    text = text.replace(assign, assign + "  assign execute_ctrl2_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0_lane1copy = execute_ctrl2_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0;\n", 1)
    old = "execute_ctrl2_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0"
    copy = "execute_ctrl2_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0_lane1copy"
    for marker in ("_zz_execute_ctrl1_down_integer_RS1_lane1_1", "_zz_execute_ctrl1_down_integer_RS2_lane1_1"):
        start = text.find("  always @(*) begin\n    " + marker)
        if start < 0: raise RuntimeError(f"lane1 bypass block not found: {marker}")
        end = text.find("  assign execute_ctrl1_down_integer_", start)
        if end < 0: raise RuntimeError(f"lane1 bypass block end not found: {marker}")
        block = text[start:end]
        if block.count(old) != 1: raise RuntimeError(f"expected one cross-lane bus use in {marker}")
        text = text[:start] + block.replace(old, copy, 1) + text[end:]
    path.write_text(text, encoding="utf-8")
    return {"original_sha256": original, "patched_sha256": sha(path), "changes": ["kept lane0 stage2 writeback bus copy for both lane1 RS1/RS2 bypass muxes"]}


def rewrite(dst: Path, base: Path) -> None:
    old, new = base.as_posix(), dst.as_posix()
    for path in dst.glob("*.tcl"):
        path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def synth(src: Path, out: Path) -> None:
    lines = src.read_text(encoding="utf-8").splitlines()
    marker = "wait_on_tasks [get_tasks {syn_1}] -to_action synthesize"
    end = lines.index(marker) + 1
    out.write_text("\n".join(lines[:end]) + "\nsave_project\nexit\n", encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser(); ap.add_argument("--base", type=Path, required=True); ap.add_argument("--output", type=Path, required=True)
    a = ap.parse_args(); base, dst = a.base.resolve(), a.output.resolve()
    if dst.exists(): raise FileExistsError(dst)
    dst.mkdir(parents=True); clone(base, dst); rewrite(dst, base)
    source = dst / "snapshot/source/d2el/VexiiRiscv.v"; p = patch(source); synth(dst / "reproduce.fixed2.tcl", dst / "synth.tcl")
    result = {"scope": "isolated EQ8 cross-lane bypass physical-copy synthesis screen", "base": str(base), "source_patch": p,
              "source_sha256": sha(source), "synth_sha256": sha(dst / "synth.tcl"), "fdc_sha256": sha(dst / "main170.fdc"),
              "pll_source_sha256": sha(dst / "snapshot/ipcore/cpu170_pll/cpu170_pll.v")}
    (dst / "RTL_CANDIDATE.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8"); print(json.dumps(result, indent=2))


if __name__ == "__main__": main()
