"""Clone the screened RD_PHYS candidate and expand late equality into 8-bit chunks."""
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
    decl_anchor = "  reg d2el_late_cmp_0_eq_q, d2el_late_cmp_0_less_q;\n"
    decl_new = (
        decl_anchor
        + "  wire [3:0] d2el_late_cmp_0_eq_chunks;\n"
        + "  wire d2el_late_cmp_0_eq_fast;\n"
        + "  wire [3:0] d2el_late_cmp_1_eq_chunks;\n"
        + "  wire d2el_late_cmp_1_eq_fast;\n"
    )
    if text.count(decl_anchor) != 1:
        raise RuntimeError("late equality declaration anchor is not unique")
    text = text.replace(decl_anchor, decl_new, 1)
    assign_anchor = "  assign d2el_late_cmp_0_patched ="
    pos = text.find(assign_anchor)
    if pos < 0:
        raise RuntimeError("late comparator assignment anchor not found")
    inserts = (
        "  assign d2el_late_cmp_0_eq_chunks[0] = ~(|(execute_ctrl3_down_late0_SrcPlugin_SRC1_lane0[7:0] ^ execute_ctrl3_down_late0_SrcPlugin_SRC2_lane0[7:0]));\n"
        "  assign d2el_late_cmp_0_eq_chunks[1] = ~(|(execute_ctrl3_down_late0_SrcPlugin_SRC1_lane0[15:8] ^ execute_ctrl3_down_late0_SrcPlugin_SRC2_lane0[15:8]));\n"
        "  assign d2el_late_cmp_0_eq_chunks[2] = ~(|(execute_ctrl3_down_late0_SrcPlugin_SRC1_lane0[23:16] ^ execute_ctrl3_down_late0_SrcPlugin_SRC2_lane0[23:16]));\n"
        "  assign d2el_late_cmp_0_eq_chunks[3] = ~(|(execute_ctrl3_down_late0_SrcPlugin_SRC1_lane0[31:24] ^ execute_ctrl3_down_late0_SrcPlugin_SRC2_lane0[31:24]));\n"
        "  assign d2el_late_cmp_0_eq_fast = &d2el_late_cmp_0_eq_chunks;\n"
        "  assign d2el_late_cmp_1_eq_chunks[0] = ~(|(execute_ctrl3_down_late1_SrcPlugin_SRC1_lane1[7:0] ^ execute_ctrl3_down_late1_SrcPlugin_SRC2_lane1[7:0]));\n"
        "  assign d2el_late_cmp_1_eq_chunks[1] = ~(|(execute_ctrl3_down_late1_SrcPlugin_SRC1_lane1[15:8] ^ execute_ctrl3_down_late1_SrcPlugin_SRC2_lane1[15:8]));\n"
        "  assign d2el_late_cmp_1_eq_chunks[2] = ~(|(execute_ctrl3_down_late1_SrcPlugin_SRC1_lane1[23:16] ^ execute_ctrl3_down_late1_SrcPlugin_SRC2_lane1[23:16]));\n"
        "  assign d2el_late_cmp_1_eq_chunks[3] = ~(|(execute_ctrl3_down_late1_SrcPlugin_SRC1_lane1[31:24] ^ execute_ctrl3_down_late1_SrcPlugin_SRC2_lane1[31:24]));\n"
        "  assign d2el_late_cmp_1_eq_fast = &d2el_late_cmp_1_eq_chunks;\n"
    )
    text = text[:pos] + inserts + text[pos:]
    old0 = "      d2el_late_cmp_0_eq_q <= ($signed(execute_ctrl3_down_late0_SrcPlugin_SRC1_lane0) == $signed(execute_ctrl3_down_late0_SrcPlugin_SRC2_lane0));"
    old1 = "      d2el_late_cmp_1_eq_q <= ($signed(execute_ctrl3_down_late1_SrcPlugin_SRC1_lane1) == $signed(execute_ctrl3_down_late1_SrcPlugin_SRC2_lane1));"
    if text.count(old0) != 1 or text.count(old1) != 1:
        raise RuntimeError("late equality sequential anchors are not unique")
    text = text.replace(old0, "      d2el_late_cmp_0_eq_q <= d2el_late_cmp_0_eq_fast;", 1)
    text = text.replace(old1, "      d2el_late_cmp_1_eq_q <= d2el_late_cmp_1_eq_fast;", 1)
    path.write_text(text, encoding="utf-8")
    return {"original_sha256": original, "patched_sha256": sha(path), "changes": ["replace both 32-bit late equality compares with four 8-bit XOR-reduction chunks"]}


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
        "scope": "isolated 180-MHz physical candidate; late equality structure hypothesis",
        "base": str(base), "source_patch": patch, "source_sha256": sha(source),
        "reproduce_sha256": sha(dst / "reproduce.tcl"), "synth_sha256": sha(dst / "synth.tcl"),
        "pll_source_sha256": sha(dst / "snapshot/ipcore/cpu170_pll/cpu170_pll.v"),
        "fdc_sha256": sha(dst / "main170.fdc"),
    }
    (dst / "RTL_CANDIDATE.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
