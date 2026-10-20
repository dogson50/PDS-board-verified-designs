"""Prepare an EQ8 candidate with a split high-half JALR target compare.

The routed EQ8 critical path ends at lane-1 JALR target mismatch bit 1 and
starts at a recent lane-0 writeback bypass.  The architectural target and
pipeline state remain the original 32-bit add; only the high-half mismatch
predicate is recomputed as two 16-bit adders so synthesis can isolate the
endpoint from the full-width target adder.
"""
from __future__ import annotations

from pathlib import Path
import argparse
import hashlib
import json
import shutil


IGNORED_DIRS = {"prj_tasks", "logbackup"}
IGNORED_FILES = {
    "D750.pds", "flow.log", "run.log", "reproduce.runner.log",
    "RUN_STATUS.json", "RESULT.json", "timing_summary.txt", "cpu_paths.txt",
}


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def clone_tree(base: Path, dst: Path) -> None:
    for item in base.iterdir():
        if item.name in IGNORED_DIRS or item.name in IGNORED_FILES:
            continue
        target = dst / item.name
        if item.is_dir():
            shutil.copytree(item, target)
        else:
            shutil.copy2(item, target)


def rewrite_paths(dst: Path, base: Path) -> None:
    old, new = base.as_posix(), dst.as_posix()
    for name in ("reproduce.tcl", "run_full.tcl", "impl.tcl"):
        path = dst / name
        if path.exists():
            path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def patch_source(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    original = sha(path)
    decl_anchor = "  wire [31:0] d2el_jalr_target_d_1;\n"
    decl_new = (
        decl_anchor
        + "  (* keep, syn_keep *) wire [16:0] d2el_jalr_low_sum_fast_1;\n"
        + "  (* keep, syn_keep *) wire [16:0] d2el_jalr_hi_sum_fast_1;\n"
    )
    if text.count(decl_anchor) != 1:
        raise RuntimeError("JALR lane-1 declaration anchor is not unique")
    text = text.replace(decl_anchor, decl_new, 1)

    assign_anchor = (
        "  assign d2el_jalr_target_d_1 = execute_ctrl1_down_early1_SrcPlugin_SRC1_lane1 "
        "+ {{20{execute_ctrl1_down_Decode_UOP_lane1[31]}}, execute_ctrl1_down_Decode_UOP_lane1[31:20]};\n"
    )
    assign_new = (
        assign_anchor
        + "  assign d2el_jalr_low_sum_fast_1 = {1'b0,execute_ctrl1_down_early1_SrcPlugin_SRC1_lane1[15:0]} + {1'b0,{{4{execute_ctrl1_down_Decode_UOP_lane1[31]}},execute_ctrl1_down_Decode_UOP_lane1[31:20]}};\n"
        + "  assign d2el_jalr_hi_sum_fast_1 = {1'b0,execute_ctrl1_down_early1_SrcPlugin_SRC1_lane1[31:16]} + {1'b0,{16{execute_ctrl1_down_Decode_UOP_lane1[31]}}} + d2el_jalr_low_sum_fast_1[16];\n"
    )
    if text.count(assign_anchor) != 1:
        raise RuntimeError("JALR lane-1 assignment anchor is not unique")
    text = text.replace(assign_anchor, assign_new, 1)

    old_cmp = (
        "      d2el_jalrbad_chunks_1[1] <= "
        "(execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[31:16] != d2el_jalr_target_d_1[31:16]);"
    )
    new_cmp = (
        "      d2el_jalrbad_chunks_1[1] <= "
        "(execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[31:16] != d2el_jalr_hi_sum_fast_1[15:0]);"
    )
    if text.count(old_cmp) != 1:
        raise RuntimeError("JALR lane-1 high compare anchor is not unique")
    text = text.replace(old_cmp, new_cmp, 1)
    path.write_text(text, encoding="utf-8")
    return {
        "original_sha256": original,
        "patched_sha256": sha(path),
        "changes": ["recompute lane-1 JALR high-half mismatch with split 16+16-bit add", "retain full target state path"],
    }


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
    base, dst = args.base.resolve(), args.output.resolve()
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
        "scope": "isolated EQ8 180-MHz physical candidate; split JALR high compare synthesis proxy",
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
