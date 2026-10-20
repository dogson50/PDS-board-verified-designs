"""Prepare a real-175-MHz candidate with a localized RS2 bit-23 bypass.

The routed critical path contains the stage-3 RD_PHYS[4] comparison, a
high-fanout one-hot bypass select, and the early ALU carry input.  This
candidate duplicates only the comparator/select needed by early ALU operand
bit 23 and routes that bit through a local mux.  All other bits and the
pipeline remain unchanged; the existing generated RTL is kept as the
reference implementation for simulation equivalence.
"""
from __future__ import annotations

from pathlib import Path
import argparse
import hashlib
import json
import shutil


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def clone_tree(base: Path, dst: Path) -> None:
    ignored_dirs = {"prj_tasks", "logbackup"}
    ignored_files = {
        "D750.pds", "flow.log", "run.log", "reproduce.runner.log",
        "RUN_STATUS.json", "RESULT.json", "timing_summary.txt", "cpu_paths.txt",
    }
    for item in base.iterdir():
        if item.name in ignored_dirs or item.name in ignored_files:
            continue
        target = dst / item.name
        if item.is_dir():
            shutil.copytree(item, target)
        else:
            shutil.copy2(item, target)


def rewrite_paths(dst: Path, base: Path) -> None:
    old = base.as_posix()
    new = dst.as_posix()
    for name in ("reproduce.tcl", "run_full.tcl", "impl.tcl"):
        path = dst / name
        if path.exists():
            path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def patch_source(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    original = sha(path)
    decl_anchor = "  reg        [31:0]   _zz_execute_ctrl1_down_early0_SrcPlugin_SRC2_lane0;\n"
    decl = (
        decl_anchor
        + "  (* keep, syn_keep *) reg execute_ctrl1_down_early0_RS2_bit23_fast;\n"
        + "  (* keep, syn_keep *) wire execute_lane0_bypasser_integer_RS2_fast_hit2;\n"
    )
    if text.count(decl_anchor) != 1:
        raise RuntimeError("SRC2 declaration anchor is not unique")
    text = text.replace(decl_anchor, decl, 1)

    assign_anchor = "  assign _zz_execute_ctrl1_down_integer_RS2_lane0 = execute_lane0_bypasser_integer_RS2_sel[8 : 1];\n"
    assign = assign_anchor + r'''  // Local copy of the stage-3 lane-0 match.  It feeds only the critical
  // early-ALU bit and avoids the global sel[2] fanout on this path.
  assign execute_lane0_bypasser_integer_RS2_fast_hit2 = (((execute_ctrl3_up_LANE_SEL_lane0 && execute_ctrl3_up_RD_ENABLE_lane0) && (execute_ctrl3_down_RD_PHYS_lane0 == execute_ctrl1_down_RS2_PHYS_lane0)) && 1'b1);
  always @(*) begin
    execute_ctrl1_down_early0_RS2_bit23_fast = 1'b0;
    if(execute_lane0_bypasser_integer_RS2_sel[0]) begin
      execute_ctrl1_down_early0_RS2_bit23_fast = execute_ctrl2_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0[23];
    end else if(execute_lane0_bypasser_integer_RS2_sel[1]) begin
      execute_ctrl1_down_early0_RS2_bit23_fast = execute_ctrl2_down_lane1_integer_WriteBackPlugin_logic_DATA_lane1[23];
    end else if(execute_lane0_bypasser_integer_RS2_fast_hit2 && (! (execute_lane0_bypasser_integer_RS2_bypassEnables_bools_1 || execute_lane0_bypasser_integer_RS2_bypassEnables_bools_0))) begin
      execute_ctrl1_down_early0_RS2_bit23_fast = execute_ctrl3_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0[23];
    end else if(execute_lane0_bypasser_integer_RS2_sel[3]) begin
      execute_ctrl1_down_early0_RS2_bit23_fast = execute_ctrl3_down_lane1_integer_WriteBackPlugin_logic_DATA_lane1[23];
    end else if(execute_lane0_bypasser_integer_RS2_sel[4]) begin
      execute_ctrl1_down_early0_RS2_bit23_fast = execute_ctrl4_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0[23];
    end else if(execute_lane0_bypasser_integer_RS2_sel[5]) begin
      execute_ctrl1_down_early0_RS2_bit23_fast = execute_ctrl4_down_lane1_integer_WriteBackPlugin_logic_DATA_lane1[23];
    end else if(execute_lane0_bypasser_integer_RS2_sel[6]) begin
      execute_ctrl1_down_early0_RS2_bit23_fast = execute_ctrl5_down_lane0_integer_WriteBackPlugin_logic_DATA_lane0[23];
    end else if(execute_lane0_bypasser_integer_RS2_sel[7]) begin
      execute_ctrl1_down_early0_RS2_bit23_fast = execute_ctrl5_down_lane1_integer_WriteBackPlugin_logic_DATA_lane1[23];
    end else if(execute_lane0_bypasser_integer_RS2_sel[8]) begin
      execute_ctrl1_down_early0_RS2_bit23_fast = execute_lane0_bypasser_integer_RS2_port_data[23];
    end
  end
'''
    if text.count(assign_anchor) != 1:
        raise RuntimeError("RS2 select anchor is not unique")
    text = text.replace(assign_anchor, assign, 1)

    case_anchor = "    endcase\n  end\n\n  assign execute_ctrl1_down_early0_SrcPlugin_SRC2_lane0 = _zz_execute_ctrl1_down_early0_SrcPlugin_SRC2_lane0;"
    case_new = "    endcase\n    if(execute_ctrl1_down_early0_SrcPlugin_logic_SRC2_CTRL_lane0 == 2'b00) begin\n      _zz_execute_ctrl1_down_early0_SrcPlugin_SRC2_lane0[23] = execute_ctrl1_down_early0_RS2_bit23_fast;\n    end\n  end\n\n  assign execute_ctrl1_down_early0_SrcPlugin_SRC2_lane0 = _zz_execute_ctrl1_down_early0_SrcPlugin_SRC2_lane0;"
    if text.count(case_anchor) != 1:
        raise RuntimeError("SRC2 case anchor is not unique")
    text = text.replace(case_anchor, case_new, 1)
    path.write_text(text, encoding="utf-8")
    return {"original_sha256": original, "patched_sha256": sha(path), "changes": ["localized RS2 bit23 bypass comparator/mux"]}


def make_synth_script(reproduce: Path, output: Path) -> None:
    lines = reproduce.read_text(encoding="utf-8").splitlines()
    marker = "wait_on_tasks [get_tasks {syn_1}] -to_action synthesize"
    if marker not in lines:
        raise RuntimeError("synthesis completion marker not found")
    end = lines.index(marker) + 1
    output.write_text("\n".join(lines[:end]) + "\nsave_project\nexit\n", encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", type=Path, required=True)
    ap.add_argument("--output", type=Path, required=True)
    args = ap.parse_args()
    base = args.base.resolve()
    dst = args.output.resolve()
    if not base.is_dir():
        raise FileNotFoundError(base)
    if dst.exists():
        raise FileExistsError(dst)
    dst.mkdir(parents=True)
    clone_tree(base, dst)
    rewrite_paths(dst, base)
    source = dst / "snapshot/source/d2el/VexiiRiscv.v"
    patch = patch_source(source)
    make_synth_script(dst / "reproduce.tcl", dst / "synth.tcl")
    manifest = {
        "scope": "isolated real-175-MHz-PLL RTL candidate; synthesis proxy only until full P&R/STA",
        "base": str(base),
        "source_patch": patch,
        "source_sha256": sha(source),
        "reproduce_sha256": sha(dst / "reproduce.tcl"),
        "synth_sha256": sha(dst / "synth.tcl"),
        "pll_source_sha256": sha(dst / "snapshot/ipcore/cpu170_pll/cpu170_pll.v"),
        "fdc_sha256": sha(dst / "main170.fdc"),
    }
    (dst / "RTL_CANDIDATE.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
