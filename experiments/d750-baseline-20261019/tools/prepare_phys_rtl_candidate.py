"""Create a synthesis/P&R candidate from the real 175 MHz PLL archive.

The first experiment keeps the stage-3 physical-register field from being
merged into the packed Decode_UOP register.  The 175 MHz routed report showed
that the worst path launches from Decode_UOP[11], which is also RD_PHYS[4].
Preserving the physical field gives placement a separate source near the
bypass comparator without changing any pipeline state or ISA behavior.

This script copies the frozen candidate into a new directory, rewrites the
absolute paths in the Tcl scripts, and emits a synthesis-only Tcl script.  It
never edits the source archive in place.
"""
from __future__ import annotations

from pathlib import Path
import argparse
import hashlib
import json
import re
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


def patch_source(source: Path, preserve_lane1: bool = False) -> dict:
    text = source.read_text(encoding="utf-8")
    original = sha(source)
    changes: list[str] = []
    old0 = "  reg        [4:0]    execute_ctrl3_up_RD_PHYS_lane0;"
    new0 = "  (* keep, syn_keep *) reg        [4:0]    execute_ctrl3_up_RD_PHYS_lane0 /* synthesis syn_preserve = 1 */;"
    if text.count(old0) != 1:
        raise RuntimeError("lane0 RD_PHYS declaration anchor is not unique")
    text = text.replace(old0, new0, 1)
    changes.append("preserve execute_ctrl3_up_RD_PHYS_lane0 against UOP bit merge")
    if preserve_lane1:
        old1 = "  reg        [4:0]    execute_ctrl3_up_RD_PHYS_lane1;"
        new1 = "  (* keep, syn_keep *) reg        [4:0]    execute_ctrl3_up_RD_PHYS_lane1 /* synthesis syn_preserve = 1 */;"
        if text.count(old1) != 1:
            raise RuntimeError("lane1 RD_PHYS declaration anchor is not unique")
        text = text.replace(old1, new1, 1)
        changes.append("preserve execute_ctrl3_up_RD_PHYS_lane1 against UOP bit merge")
    source.write_text(text, encoding="utf-8")
    return {"original_sha256": original, "patched_sha256": sha(source), "changes": changes}


def rewrite_paths(dst: Path, base: Path) -> None:
    old = base.as_posix()
    new = dst.as_posix()
    for name in ("reproduce.tcl", "run_full.tcl", "impl.tcl"):
        path = dst / name
        if path.exists():
            text = path.read_text(encoding="utf-8")
            text = text.replace(old, new)
            path.write_text(text, encoding="utf-8")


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
    ap.add_argument("--preserve-lane1", action="store_true")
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
    patch = patch_source(source, args.preserve_lane1)
    make_synth_script(dst / "reproduce.tcl", dst / "synth.tcl")
    manifest = {
        "scope": "isolated real-175-MHz-PLL RTL candidate; synthesis proxy only until full P&R/STA",
        "base": str(base),
        "preserve_lane1": args.preserve_lane1,
        "source_patch": patch,
        "source_sha256": sha(source),
        "reproduce_sha256": sha(dst / "reproduce.tcl"),
        "synth_sha256": sha(dst / "synth.tcl"),
        # The generated 175 MHz module intentionally lives in the historical
        # cpu170_pll directory so the existing source list remains stable.
        "pll_source_sha256": sha(dst / "snapshot/ipcore/cpu170_pll/cpu170_pll.v"),
        "fdc_sha256": sha(dst / "main170.fdc"),
    }
    (dst / "RTL_CANDIDATE.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
