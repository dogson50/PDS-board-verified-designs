"""Clone an RTL/physical candidate and duplicate the registered load return.

This tool is intentionally based on an already screened physical candidate.
It preserves that candidate's real PLL/FDC/seed settings and adds only a
same-edge, architecturally equivalent load-data register copy.  The copy is
used solely by the writeback path so the implementation tool can place the
load return independently from the L1D storage register.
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
    old = base.as_posix()
    new = dst.as_posix()
    for name in ("reproduce.tcl", "run_full.tcl", "impl.tcl"):
        path = dst / name
        if path.exists():
            path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def patch_source(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    original = sha(path)
    decl_anchor = "  reg [31:0] d2el_cache_data_q;\n"
    if text.count(decl_anchor) != 1:
        raise RuntimeError("d2el_cache_data_q declaration anchor is not unique")
    text = text.replace(
        decl_anchor,
        decl_anchor + '  (* keep = "true" *) reg [31:0] d2el_cache_data_q_local;\n',
        1,
    )
    wb_anchor = "  assign execute_ctrl4_down_LsuL1Plugin_logic_MUXED_DATA_lane0 = d2el_cache_data_q;"
    if text.count(wb_anchor) != 1:
        raise RuntimeError("load writeback assignment anchor is not unique")
    text = text.replace(
        wb_anchor,
        "  assign execute_ctrl4_down_LsuL1Plugin_logic_MUXED_DATA_lane0 = d2el_cache_data_q_local;",
        1,
    )
    seq_anchor = "      d2el_cache_data_q <= d2el_cache_mux_d;"
    if text.count(seq_anchor) != 1:
        raise RuntimeError("load data sequential anchor is not unique")
    text = text.replace(seq_anchor, seq_anchor + "\n      d2el_cache_data_q_local <= d2el_cache_mux_d;", 1)
    path.write_text(text, encoding="utf-8")
    return {
        "original_sha256": original,
        "patched_sha256": sha(path),
        "changes": ["duplicate d2el_cache_data_q with keep attribute for local writeback placement"],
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
        "scope": "isolated 180-MHz physical candidate; load-return duplication is a synthesis/P&R hypothesis",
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
