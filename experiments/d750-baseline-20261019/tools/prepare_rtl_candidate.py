"""Create an isolated D750 RTL candidate for fast synthesis/P&R screening.

The production archive is never modified.  The two transformations in this
tool preserve the pipeline state and ISA-visible behavior:

* ``jalr_cselect`` computes the JALR target with an 8-bit carry-select split;
* ``load_dup`` adds a same-edge copy of the registered load data, allowing the
  implementation tool to place the writeback source independently.

These are hypotheses only.  A candidate is useful only after simulation and
full P&R/STA agree with the frozen baseline.
"""
from __future__ import annotations

from pathlib import Path
import argparse
import hashlib
import json
import re
import subprocess
import sys


HERE = Path(__file__).resolve().parent


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def patch_source(path: Path, jalr_cselect: bool, load_dup: bool, load_dup_keep: bool = False) -> dict:
    text = path.read_text(encoding="utf-8")
    original_sha = sha(path)
    changes = []

    if jalr_cselect:
        decl = (
            "  wire [31:0] d2el_jalr_target_d_1;\n"
            "  wire [8:0] d2el_jalr_csel_lo_0, d2el_jalr_csel_lo_1;\n"
            "  wire [23:0] d2el_jalr_csel_hi0_0, d2el_jalr_csel_hi1_0;\n"
            "  wire [23:0] d2el_jalr_csel_hi0_1, d2el_jalr_csel_hi1_1;\n"
        )
        anchor = "  reg [31:0] d2el_jalr_target_q_1;\n"
        if text.count(anchor) != 1:
            raise RuntimeError("JALR declaration anchor is not unique")
        text = text.replace(anchor, anchor + decl, 1)
        old0 = "  assign d2el_jalr_target_d_0 = execute_ctrl1_down_early0_SrcPlugin_SRC1_lane0 + {{20{execute_ctrl1_down_Decode_UOP_lane0[31]}}, execute_ctrl1_down_Decode_UOP_lane0[31:20]};"
        old1 = "  assign d2el_jalr_target_d_1 = execute_ctrl1_down_early1_SrcPlugin_SRC1_lane1 + {{20{execute_ctrl1_down_Decode_UOP_lane1[31]}}, execute_ctrl1_down_Decode_UOP_lane1[31:20]};"
        new0 = (
            "  wire [31:0] d2el_jalr_imm_0 = {{20{execute_ctrl1_down_Decode_UOP_lane0[31]}},execute_ctrl1_down_Decode_UOP_lane0[31:20]};\n"
            "  assign d2el_jalr_csel_lo_0 = {1'b0,execute_ctrl1_down_early0_SrcPlugin_SRC1_lane0[7:0]} + {1'b0,d2el_jalr_imm_0[7:0]};\n"
            "  assign d2el_jalr_csel_hi0_0 = execute_ctrl1_down_early0_SrcPlugin_SRC1_lane0[31:8] + d2el_jalr_imm_0[31:8];\n"
            "  assign d2el_jalr_csel_hi1_0 = execute_ctrl1_down_early0_SrcPlugin_SRC1_lane0[31:8] + d2el_jalr_imm_0[31:8] + 24'd1;\n"
            "  assign d2el_jalr_target_d_0 = {(d2el_jalr_csel_lo_0[8] ? d2el_jalr_csel_hi1_0 : d2el_jalr_csel_hi0_0),d2el_jalr_csel_lo_0[7:1],1'b0};"
        )
        new1 = (
            "  wire [31:0] d2el_jalr_imm_1 = {{20{execute_ctrl1_down_Decode_UOP_lane1[31]}},execute_ctrl1_down_Decode_UOP_lane1[31:20]};\n"
            "  assign d2el_jalr_csel_lo_1 = {1'b0,execute_ctrl1_down_early1_SrcPlugin_SRC1_lane1[7:0]} + {1'b0,d2el_jalr_imm_1[7:0]};\n"
            "  assign d2el_jalr_csel_hi0_1 = execute_ctrl1_down_early1_SrcPlugin_SRC1_lane1[31:8] + d2el_jalr_imm_1[31:8];\n"
            "  assign d2el_jalr_csel_hi1_1 = execute_ctrl1_down_early1_SrcPlugin_SRC1_lane1[31:8] + d2el_jalr_imm_1[31:8] + 24'd1;\n"
            "  assign d2el_jalr_target_d_1 = {(d2el_jalr_csel_lo_1[8] ? d2el_jalr_csel_hi1_1 : d2el_jalr_csel_hi0_1),d2el_jalr_csel_lo_1[7:1],1'b0};"
        )
        if text.count(old0) != 1 or text.count(old1) != 1:
            raise RuntimeError("JALR target assignment anchors are not unique")
        text = text.replace(old0, new0, 1).replace(old1, new1, 1)
        changes.append("jalr_cselect_8_24; target bit0 forced zero (architecturally unused)")

    if load_dup:
        anchor = "  reg [31:0] d2el_cache_data_q;\n"
        if text.count(anchor) != 1:
            raise RuntimeError("load duplication declaration anchor is not unique")
        decl = "  (* keep = \"true\" *) reg [31:0] d2el_cache_data_q_local;\n" if load_dup_keep else "  reg [31:0] d2el_cache_data_q_local;\n"
        text = text.replace(anchor, anchor + decl, 1)
        old = "  assign execute_ctrl4_down_LsuL1Plugin_logic_MUXED_DATA_lane0 = d2el_cache_data_q;"
        if text.count(old) != 1:
            raise RuntimeError("load writeback assignment anchor is not unique")
        text = text.replace(old, "  assign execute_ctrl4_down_LsuL1Plugin_logic_MUXED_DATA_lane0 = d2el_cache_data_q_local;", 1)
        old_seq = "      d2el_cache_data_q <= d2el_cache_mux_d;"
        if text.count(old_seq) != 1:
            raise RuntimeError("load data sequential anchor is not unique")
        text = text.replace(old_seq, old_seq + "\n      d2el_cache_data_q_local <= d2el_cache_mux_d;", 1)
        changes.append("load_data_q_local duplicated same-edge register" + (" with keep attribute" if load_dup_keep else ""))

    if not changes:
        raise ValueError("select at least one transformation")
    path.write_text(text, encoding="utf-8")
    return {"original_sha256": original_sha, "patched_sha256": sha(path), "changes": changes}


def tune_script(path: Path, fanout: int, lut6d: bool) -> None:
    text = path.read_text(encoding="utf-8")
    text, count = re.subn(r"(fanout_guide\s+\{?)64", lambda m: m[1] + str(fanout), text)
    if count < 1:
        raise RuntimeError("fanout guide was not found")
    if lut6d:
        marker = "launch_tasks [get_tasks {pnr_1}] -to_action place"
        if text.count(marker) != 1:
            raise RuntimeError("place launch marker is not unique")
        text = text.replace(
            marker,
            "set_option -options {logic_optimize_lut6d TRUE} [get_actions place -of_objects [get_tasks pnr_1]]\n" + marker,
            1,
        )
    path.write_text(text, encoding="utf-8")


def make_synth_script(reproduce: Path, output: Path) -> None:
    lines = reproduce.read_text(encoding="utf-8").splitlines()
    marker = "wait_on_tasks [get_tasks {syn_1}] -to_action synthesize"
    try:
        end = lines.index(marker) + 1
    except ValueError as exc:
        raise RuntimeError("synthesis completion marker not found") from exc
    output.write_text("\n".join(lines[:end]) + "\nsave_project\nexit\n", encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--seed", type=int, default=4)
    ap.add_argument("--fanout", type=int, default=128)
    ap.add_argument("--lut6d", action="store_true")
    ap.add_argument("--jalr-cselect", action="store_true")
    ap.add_argument("--load-dup", action="store_true")
    ap.add_argument("--load-dup-keep", action="store_true")
    ap.add_argument("--synth-script", action="store_true")
    args = ap.parse_args()
    dst = args.output.resolve()
    if dst.exists():
        raise FileExistsError(dst)
    if args.load_dup_keep:
        args.load_dup = True
    if not (args.jalr_cselect or args.load_dup):
        ap.error("select --jalr-cselect and/or --load-dup")
    prepare = HERE / "prepare_pnr.py"
    subprocess.run([sys.executable, str(prepare), "--output", str(dst), "--seed", str(args.seed)], check=True)
    source = dst / "snapshot/source/d2el/VexiiRiscv.v"
    patch = patch_source(source, args.jalr_cselect, args.load_dup, args.load_dup_keep)
    reproduce = dst / "reproduce.tcl"
    tune_script(reproduce, args.fanout, args.lut6d)
    if args.synth_script:
        make_synth_script(reproduce, dst / "synth.tcl")
    manifest = {
        "scope": "isolated generated-RTL candidate; requires simulation and full P&R/STA",
        "seed": args.seed,
        "fanout_guide": args.fanout,
        "logic_optimize_lut6d": args.lut6d,
        "jalr_cselect": args.jalr_cselect,
        "load_dup": args.load_dup,
        "load_dup_keep": args.load_dup_keep,
        "source_patch": patch,
        "reproduce_sha256": sha(reproduce),
        "source_sha256": sha(source),
    }
    (dst / "RTL_CANDIDATE.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
