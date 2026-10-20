"""Clone an EQ8 candidate with a different late-equality chunk width.

This keeps the same pipeline registers and physical mapping inputs while
allowing a fast synthesis comparison of 4-, 8-, and 16-bit XOR/reduction
trees.  Only the generated candidate is modified; the release RTL is never
edited in place.
"""
from __future__ import annotations

from pathlib import Path
import argparse
import hashlib
import json
import re
import shutil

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
        if item.is_dir():
            shutil.copytree(item, target)
        else:
            shutil.copy2(item, target)


def patch_source(path: Path, bits: int) -> dict:
    if 32 % bits or bits not in (4, 8, 16):
        raise ValueError("bits must be one of 4, 8, 16")
    text = path.read_text(encoding="utf-8")
    original = sha(path)
    count = 32 // bits
    for lane in (0, 1):
        decl = f"wire [3:0] d2el_late_cmp_{lane}_eq_chunks;"
        if text.count(decl) != 1:
            raise RuntimeError(f"missing EQ8 declaration lane {lane}")
        text = text.replace(decl, f"wire [{count-1}:0] d2el_late_cmp_{lane}_eq_chunks;", 1)
        start = f"  assign d2el_late_cmp_{lane}_eq_chunks[0] ="
        end = f"  assign d2el_late_cmp_{lane}_eq_fast = &d2el_late_cmp_{lane}_eq_chunks;"
        pos = text.find(start)
        stop = text.find(end, pos)
        if pos < 0 or stop < 0:
            raise RuntimeError(f"missing EQ8 assignment block lane {lane}")
        stop += len(end)
        src1 = f"execute_ctrl3_down_late{lane}_SrcPlugin_SRC1_lane{lane}"
        src2 = f"execute_ctrl3_down_late{lane}_SrcPlugin_SRC2_lane{lane}"
        lines = []
        for idx in range(count):
            lo, hi = idx * bits, (idx + 1) * bits - 1
            lines.append(f"  assign d2el_late_cmp_{lane}_eq_chunks[{idx}] = ~(|({src1}[{hi}:{lo}] ^ {src2}[{hi}:{lo}]));")
        lines.append(f"  assign d2el_late_cmp_{lane}_eq_fast = &d2el_late_cmp_{lane}_eq_chunks;")
        text = text[:pos] + "\n".join(lines) + text[stop:]
    path.write_text(text, encoding="utf-8")
    return {"original_sha256": original, "patched_sha256": sha(path), "chunk_bits": bits, "chunk_count": count}


def rewrite_paths(dst: Path, base: Path) -> None:
    old, new = base.as_posix(), dst.as_posix()
    for path in dst.glob("*.tcl"):
        path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def make_synth(src: Path, out: Path) -> None:
    lines = src.read_text(encoding="utf-8").splitlines()
    marker = "wait_on_tasks [get_tasks {syn_1}] -to_action synthesize"
    end = lines.index(marker) + 1
    out.write_text("\n".join(lines[:end]) + "\nsave_project\nexit\n", encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", type=Path, required=True)
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--bits", type=int, required=True)
    args = ap.parse_args()
    base, dst = args.base.resolve(), args.output.resolve()
    if dst.exists():
        raise FileExistsError(dst)
    dst.mkdir(parents=True)
    clone(base, dst)
    rewrite_paths(dst, base)
    source = dst / "snapshot/source/d2el/VexiiRiscv.v"
    patch = patch_source(source, args.bits)
    make_synth(dst / "reproduce.fixed2.tcl", dst / "synth.tcl")
    manifest = {"scope": "isolated late-equality tree synthesis screen", "base": str(base), "source_patch": patch,
                "source_sha256": sha(source), "synth_sha256": sha(dst / "synth.tcl"),
                "fdc_sha256": sha(dst / "main170.fdc"), "pll_source_sha256": sha(dst / "snapshot/ipcore/cpu170_pll/cpu170_pll.v")}
    (dst / "RTL_CANDIDATE.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
