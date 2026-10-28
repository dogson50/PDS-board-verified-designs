#!/usr/bin/env python3
"""Build a conservative graph74 storage lifetime report.

The report is an architectural screen, not a replacement for RTL simulation.
It uses descriptor addresses and sizes to find producer/consumer overlap and
to identify buffers whose consumers are complete before the next phase.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path


WORD_NAMES = {
    "kind": 0,
    "h": 1,
    "w": 2,
    "cin": 5,
    "cout": 6,
    "kernel": 7,
    "segments": 10,
    "src1": 12,
    "dst": 13,
    "weight": 14,
    "bias": 15,
    "bytes": 17,
    "src0": 18,
    "src_seg1": 19,
    "src_seg2": 20,
    "src_seg3": 21,
}


def number(token: str) -> int:
    token = token.strip().lower().rstrip("u")
    return int(token, 16) if token.startswith("0x") else int(token, 10)


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_graph(path: Path) -> list[list[int]]:
    text = path.read_text(encoding="utf-8")
    start = text.index("p125_graph74[74][22]")
    body = text[text.index("={", start) + 2 : text.index("};", start)]
    rows = []
    for row in re.findall(r"\{([^{}]+)\}", body):
        values = [number(x) for x in re.findall(r"0x[0-9a-fA-F]+u?|\d+", row)]
        if len(values) == 22:
            rows.append(values)
    if len(rows) != 74:
        raise ValueError(f"expected 74 descriptor rows, got {len(rows)}")
    return rows


def intervals(rows: list[list[int]]) -> list[dict[str, int | str]]:
    refs: list[dict[str, int | str]] = []
    for op, row in enumerate(rows):
        size = row[WORD_NAMES["bytes"]]
        if not size:
            continue
        if row[WORD_NAMES["kind"]] in (1, 2, 3, 4, 5):
            refs.append({"op": op, "role": "write", "address": row[WORD_NAMES["dst"]],
                         "size": size, "kind": row[WORD_NAMES["kind"]]})
        for name in ("src0", "src1", "src_seg1", "src_seg2", "src_seg3"):
            address = row[WORD_NAMES[name]]
            if address:
                refs.append({"op": op, "role": "read", "address": address,
                             "size": size, "kind": row[WORD_NAMES["kind"]], "source": name})
    return refs


def lifetime_table(rows: list[list[int]]) -> list[dict[str, object]]:
    refs = intervals(rows)
    writes = [r for r in refs if r["role"] == "write"]
    records: list[dict[str, object]] = []
    for write in writes:
        begin = int(write["address"])
        end = begin + int(write["size"])
        consumers = []
        for read in refs:
            if read["role"] != "read":
                continue
            rb = int(read["address"])
            re_ = rb + int(read["size"])
            if max(begin, rb) < min(end, re_):
                consumers.append(int(read["op"]))
        records.append({
            "address": f"0x{begin:08x}",
            "bytes": int(write["size"]),
            "producer_op": int(write["op"]),
            "first_consumer_op": min(consumers) if consumers else None,
            "last_consumer_op": max(consumers) if consumers else None,
            "consumer_count": len(sorted(set(consumers))),
            "overlap_conservative": True,
        })
    return records


def phase_summary(rows: list[list[int]]) -> list[dict[str, object]]:
    phases = (("op0", 0, 1), ("generic_graph", 2, 30),
              ("chain_and_post", 31, 73))
    result = []
    for name, first, last in phases:
        result.append({
            "phase": name,
            "first_op": first,
            "last_op": last,
            "kinds": sorted({rows[i][WORD_NAMES["kind"]] for i in range(first, last + 1)}),
            "weight_addresses": sorted({rows[i][WORD_NAMES["weight"]] for i in range(first, last + 1)
                                         if rows[i][WORD_NAMES["weight"]]}),
            "dst_bytes": sum(rows[i][WORD_NAMES["bytes"]] for i in range(first, last + 1)
                             if rows[i][WORD_NAMES["dst"]]),
        })
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--graph", type=Path, default=Path(__file__).resolve().parents[1] / "software" / "graph74.h")
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    graph = args.graph.resolve()
    rows = parse_graph(graph)
    records = lifetime_table(rows)
    report = {
        "kind": "C10_GRAPH74_STORAGE_LIFETIME_SCREEN",
        "status": "ARCHITECTURAL_SCREEN_ONLY",
        "graph74": str(graph),
        "graph74_sha256": sha256(graph),
        "descriptor_count": len(rows),
        "operator_kind_counts": {str(k): sum(r[0] == k for r in rows) for k in sorted({r[0] for r in rows})},
        "phases": phase_summary(rows),
        "buffer_lifetimes": records,
        "derived_candidates": {
            "phase_exclusive_weight_overlay": {
                "target": "runtime pages 5..8 versus packet payload storage",
                "expected_drm_direction": "up to 10 equivalent DRM if one physical bank is proven phase-exclusive",
                "required_proof": ["packet_phase and weight_phase never overlap", "1R1W port and half-write masks preserved", "full74 DDR transaction identity unchanged"],
                "risk": "high: current RTL already multiplexes these pages; an unsafe change corrupts prefetch or packet state",
            },
            "streamed_feature_ping_pong": {
                "target": "feature_storage_pool and upper SPPF/retirement consumers",
                "expected_drm_direction": "roughly 20-30 equivalent DRM if only two active feature banks remain",
                "required_proof": ["all consumers wait for Fence/ACK", "DDR bandwidth model covers three read clients", "phase and context overlap are disjoint", "full74 Golden and cycle/DDR counts remain valid"],
                "risk": "very high: changes backpressure, DDR traffic and the window reader contract",
            },
        },
        "decision": "Do not modify RTL from this screen alone; use it to choose one isolated single-variable candidate.",
    }
    output = args.report or (graph.parents[3] / "evidence" / "C10_STORAGE_LIFETIME_20261028.json")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
