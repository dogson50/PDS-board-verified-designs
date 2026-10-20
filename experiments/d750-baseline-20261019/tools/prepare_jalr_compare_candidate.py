"""Clone the screened EQ8 RTL and test a shallower JALR prediction compare.

The generated RTL is intentionally isolated from the production archive.  The
JALR target and the prediction are already registered together; this candidate
only changes the combinational compare feeding ``d2el_jalrbad_chunks``.  The
``split8`` form exposes two 8-bit XOR-reduction trees per 16-bit chunk, which
can map more locally than a wide ``!=`` comparator.  It is a synthesis-screen
hypothesis and requires the same simulation and full P&R gates as every other
candidate.
"""
from __future__ import annotations

from pathlib import Path
import argparse
import hashlib
import json
import re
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
    for path in dst.glob("*.tcl"):
        path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def preserve_early_sums(path: Path) -> dict:
    """Keep the existing arithmetic stage boundary; do not add pipeline cycles."""
    text = path.read_text(encoding="utf-8")
    original = sha(path)
    pattern = r'^  reg (\[\d+:0\] d2el_addchunk_l[01]_g[012]_sum[01]_q);$'
    text, count = re.subn(pattern,
        r'  (* keep, syn_keep *) reg \1 /* synthesis syn_preserve = 1 */;',
        text, flags=re.M)
    if count != 10:
        raise RuntimeError(f"expected 10 early sum registers, found {count}")
    path.write_text(text, encoding="utf-8")
    return {"original_sha256": original, "patched_sha256": sha(path),
            "changes": ["preserve 10 early add sum register vectors against retiming; same cycle behavior"]}


def patch_source(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    original = sha(path)
    old0 = "      d2el_jalrbad_chunks_0[0] <= ((execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane0[15:1] != d2el_jalr_target_d_0[15:1]) | execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane0[0]);"
    old1 = "      d2el_jalrbad_chunks_0[1] <= (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane0[31:16] != d2el_jalr_target_d_0[31:16]);"
    old2 = "      d2el_jalrbad_chunks_1[0] <= ((execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[15:1] != d2el_jalr_target_d_1[15:1]) | execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[0]);"
    old3 = "      d2el_jalrbad_chunks_1[1] <= (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[31:16] != d2el_jalr_target_d_1[31:16]);"
    olds = (old0, old1, old2, old3)
    if any(text.count(item) != 1 for item in olds):
        raise RuntimeError("JALR compare anchors are not unique")
    new0 = "      d2el_jalrbad_chunks_0[0] <= (| (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane0[7:1] ^ d2el_jalr_target_d_0[7:1])) | (| (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane0[15:8] ^ d2el_jalr_target_d_0[15:8])) | execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane0[0];"
    new1 = "      d2el_jalrbad_chunks_0[1] <= (| (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane0[23:16] ^ d2el_jalr_target_d_0[23:16])) | (| (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane0[31:24] ^ d2el_jalr_target_d_0[31:24]));"
    new2 = "      d2el_jalrbad_chunks_1[0] <= (| (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[7:1] ^ d2el_jalr_target_d_1[7:1])) | (| (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[15:8] ^ d2el_jalr_target_d_1[15:8])) | execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[0];"
    new3 = "      d2el_jalrbad_chunks_1[1] <= (| (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[23:16] ^ d2el_jalr_target_d_1[23:16])) | (| (execute_ctrl1_down_Prediction_ALIGNED_JUMPED_PC_lane1[31:24] ^ d2el_jalr_target_d_1[31:24]));"
    for old, new in zip(olds, (new0, new1, new2, new3)):
        text = text.replace(old, new, 1)
    path.write_text(text, encoding="utf-8")
    return {"original_sha256": original, "patched_sha256": sha(path), "changes": ["split JALR bad-target compare into 7/8-bit and 8/8-bit XOR-reduction chunks"]}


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
    ap.add_argument("--preserve-early-sums", action="store_true",
                    help="test existing early arithmetic stage boundaries instead of the compare rewrite")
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
    patch = preserve_early_sums(source) if args.preserve_early_sums else patch_source(source)
    make_synth_script(dst / "reproduce.fixed2.tcl", dst / "synth.tcl")
    manifest = {
        "scope": "isolated 180-MHz RTL experiment; no functional or timing pass implied",
        "base": str(base), "source_patch": patch, "source_sha256": sha(source),
        "reproduce_sha256": sha(dst / "reproduce.fixed2.tcl"), "synth_sha256": sha(dst / "synth.tcl"),
        "fdc_sha256": sha(dst / "main170.fdc"),
        "pll_source_sha256": sha(dst / "snapshot/ipcore/cpu170_pll/cpu170_pll.v"),
    }
    (dst / "RTL_CANDIDATE.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
