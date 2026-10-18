#!/usr/bin/env python3
"""Verify the checked-in D750 release layout and its immutable evidence."""
from __future__ import annotations
import hashlib, json, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXPECTED_BIT = "89a49046ca96af5225f8c041b645aae85308128dd3ceadb09e49f1a0766885ed"

def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()

def fail(msg: str) -> None:
    print(f"FAIL: {msg}")
    raise SystemExit(1)

required = [
    ROOT / "README.md",
    ROOT / "bitstream/D750_D715_HOLD_MARGIN_100_50.sbit",
    ROOT / "archives/frozen_source.zip",
    ROOT / "archives/frozen_project.zip",
    ROOT / "evidence/reports/RESULT.json",
    ROOT / "evidence/reports/timing_summary.txt",
    ROOT / "evidence/board/COREMARK_RESULT.json",
    ROOT / "evidence/board/clock_board/RESULT.json",
    ROOT / "evidence/board/stress_board_r2/RESULT.json",
    ROOT / "evidence/cache_sim/CACHE_HIT_RATE_RESULT.json",
]
for p in required:
    if not p.is_file():
        fail(f"missing {p.relative_to(ROOT)}")

for p in ROOT.rglob("*"):
    if not p.is_dir():
        continue
    if p.name in {"prj_tasks", "work", "__pycache__", "svg_render_profile", "project_compile"} or p.name.endswith("_modelsim_work"):
        fail(f"forbidden generated directory {p.relative_to(ROOT)}")

bit = ROOT / "bitstream/D750_D715_HOLD_MARGIN_100_50.sbit"
if sha256(bit) != EXPECTED_BIT:
    fail("bitstream SHA256 does not match the board evidence")

result = json.loads((ROOT / "evidence/reports/RESULT.json").read_text(encoding="utf-8"))
if result.get("candidate") != "D750_D715_HOLD_MARGIN_100_50":
    fail("unexpected candidate in RESULT.json")
if not result.get("physical_timing_passed") or result.get("board_gate") != "passed":
    fail("RESULT.json does not declare timing and board gates passed")
if result.get("target", {}).get("cpu_frequency_mhz") != 170.0:
    fail("unexpected CPU frequency")
if result.get("bitstream", {}).get("sha256") != EXPECTED_BIT:
    fail("RESULT.json bitstream hash mismatch")

board = json.loads((ROOT / "evidence/board/COREMARK_RESULT.json").read_text(encoding="utf-8"))
if not board.get("passed") or len(board.get("records", [])) != 2:
    fail("CoreMark board gate is incomplete")
stress = json.loads((ROOT / "evidence/board/stress_board_r2/RESULT.json").read_text(encoding="utf-8"))
if not stress.get("passed"):
    fail("DDR stress gate did not pass")

print("PASS: D750 release layout, hashes, timing gate and board evidence are consistent")
