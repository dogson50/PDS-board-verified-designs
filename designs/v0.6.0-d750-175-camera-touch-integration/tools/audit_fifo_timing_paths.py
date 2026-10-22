#!/usr/bin/env python3
"""Audit reported FIFO exceptions and preserved local read-address paths."""
import argparse
import hashlib
import json
import re
from collections import Counter
from pathlib import Path


def records(path):
    current = None
    with path.open(encoding="utf-8", errors="replace") as stream:
        for number, line in enumerate(stream, 1):
            if line.startswith("Startpoint "):
                if current:
                    yield current
                current = {"start": line.split(":", 1)[1].strip(), "line": number}
            elif current:
                for prefix, key in (("Endpoint ", "end"), ("Timing Exception ", "exception"),
                                    ("Exception constraint line number:", "constraint_line")):
                    if line.startswith(prefix):
                        current[key] = line.split(":", 1)[1].strip()
                match = re.match(r"\s*Slack \((MET|VIOLATED)\)\s+(-?\d+\.\d+)", line)
                if match:
                    current["slack_ns"] = float(match[2])
        if current:
            yield current


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("exceptions", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    exceptions, local, protocols = [], [], []
    for item in records(args.exceptions):
        if "20.000ns" in item.get("exception", ""):
            protocols.append(item)
        if re.search(r"u_ddr_axi_cdc/u_(aw|w|ar|b|r)/u_fifo/", item["start"]):
            if "/mem" in item["start"] or "/rd_data" in item.get("end", ""):
                exceptions.append(item)
    for item in records(args.report):
        if re.search(r"u_ddr_axi_cdc/u_(aw|w|ar|b|r)/u_fifo/rd_bin\[", item["start"]):
            if "/rd_data" in item.get("end", ""):
                local.append(item)
    unexpected = [item for item in exceptions
                  if not ("/mem" in item["start"] and item["start"].endswith("/CLK"))]
    report = {
        "status": "REPORTED_PATH_SCOPE_PASS" if exceptions and not unexpected and local else "REVIEW_REQUIRED",
        "scope": "Reported paths only; max_path limits completeness. Must also compare endpoint totals and effective constraints.",
        "files": {str(path): hashlib.sha256(path.read_bytes()).hexdigest()
                  for path in (args.report, args.exceptions)},
        "fifo_exception_count": len(exceptions),
        "fifo_exception_start_counts": dict(Counter(item["start"] for item in exceptions)),
        "unexpected_read_address_or_control_exceptions": unexpected,
        "local_read_address_path_count": len(local),
        "worst_local_read_address_paths": sorted(local, key=lambda item: item.get("slack_ns", 1e10))[:20],
        "slow_protocol_exception_count": len(protocols),
        "slow_protocol_startpoints": sorted({item["start"] for item in protocols}),
        "slow_protocol_endpoints": sorted({item.get("end", "") for item in protocols}),
        "slow_protocol_worst_paths": sorted(protocols, key=lambda item: item.get("slack_ns", 1e10))[:10],
        "github_push_allowed": False,
    }
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({key: value for key, value in report.items()
                      if key not in {"files", "fifo_exception_start_counts", "worst_local_read_address_paths",
                                     "slow_protocol_startpoints", "slow_protocol_endpoints", "slow_protocol_worst_paths"}}, indent=2))


if __name__ == "__main__":
    main()
