#!/usr/bin/env python3
"""Extract PDS multi-corner summaries and worst reported paths per clock pair."""
import argparse
import hashlib
import json
import re
from pathlib import Path


def summarize_lines(lines):
    groups = {}
    summary = []
    path = None
    summary_mode = None
    for number, line in enumerate(lines, 1):
        heading = re.match(r"(Setup|Hold|Recovery|Removal|Skew|Minimum Pulse Width) Summary\((\w+) Corner\):", line)
        if heading:
            summary_mode = heading.groups()
        row = re.match(r"\s*(\S+)\s+(\S+)\s+(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+(\d+)\s+(\d+)\s*$", line)
        if summary_mode and row:
            launch, capture, worst, total, failing, endpoints = row.groups()
            summary.append(dict(check=summary_mode[0], corner=summary_mode[1],
                                launch=launch, capture=capture, worst_ns=float(worst),
                                total_ns=float(total), failing=int(failing), endpoints=int(endpoints)))
        pulse = re.match(r"\s*(\S+)\s+(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+(\d+)\s+(\d+)\s*$", line)
        if summary_mode and summary_mode[0] == "Minimum Pulse Width" and pulse:
            clock, worst, total, failing, endpoints = pulse.groups()
            summary.append(dict(check=summary_mode[0], corner=summary_mode[1],
                                launch=clock, capture=clock, worst_ns=float(worst),
                                total_ns=float(total), failing=int(failing), endpoints=int(endpoints)))
        if line.startswith("Startpoint "):
            summary_mode = None
            path = {"start": line.split(":", 1)[1].strip(), "line": number, "clocks": []}
        elif path is not None:
            if line.startswith("Endpoint "):
                path["end"] = line.split(":", 1)[1].strip()
            elif line.startswith("Path Type "):
                path["type"] = line.split(":", 1)[1].strip()
            check = re.match(r"\s*(Setup|Hold|Recovery|Removal) time\s", line)
            if check:
                path["check"] = check.group(1)
            clock = re.match(r"\s*Clock (\S+) \((rising|falling) edge\)", line)
            if clock:
                path["clocks"].append(clock.group(1))
            slack = re.match(r"\s*Slack \((MET|VIOLATED)\)\s+(-?\d+\.\d+)", line)
            if slack:
                path["slack_ns"] = float(slack.group(2))
                clocks = path["clocks"]
                pair = (clocks[0], clocks[-1]) if clocks else ("unknown", "unknown")
                key = (path.get("check", "unknown"), path.get("type", "unknown")) + pair
                if key not in groups or path["slack_ns"] < groups[key]["slack_ns"]:
                    groups[key] = path
                path = None
    return {"summary": summary,
            "worst_reported_paths": sorted(groups.values(), key=lambda p: p["slack_ns"])}


def summarize(report, flow_log=None):
    with report.open(encoding="utf-8", errors="replace") as stream:
        result = summarize_lines(stream)
    digest = hashlib.sha256()
    with report.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    required = {(check, corner) for check in ("Setup", "Hold", "Recovery", "Removal")
                for corner in ("Slow", "Fast")}
    present = {(item["check"], item["corner"]) for item in result["summary"]}
    missing = sorted(required - present)
    failing = [item for item in result["summary"]
               if item["failing"] or item["worst_ns"] < 0 or item["total_ns"] < 0]
    result["reported_checks_status"] = "INCOMPLETE" if missing else ("FAIL" if failing else "PASS")
    result["missing_required_summaries"] = [list(item) for item in missing]
    result["unconstrained_io_ports"] = None
    result["constraint_warning_lines"] = None
    result["timing_coverage_status"] = "PENDING_REVIEW"
    if flow_log is not None:
        raw = flow_log.read_bytes()
        encoding = "utf-16" if raw.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8-sig"
        log = raw.decode(encoding, errors="replace")
        result["flow_log"] = str(flow_log.resolve())
        result["flow_log_sha256"] = hashlib.sha256(raw).hexdigest()
        result["unconstrained_io_ports"] = sorted(set(re.findall(
            r"Timing-408[67]: Port '([^']+)' is not constrained", log)))
        result["constraint_warning_lines"] = [line.strip() for line in log.splitlines()
                                               if re.search(r"[ECW]: (?:SDC-|STA-|CommandTiming-)", line)]
    return {"report": str(report.resolve()), "sha256": digest.hexdigest(), **result,
            "note": "Path details are limited by PDS max_path; summary tables are authoritative. No board claim."}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--flow-log", type=Path, help="include unconstrained IO and constraint warnings in the coverage audit")
    args = parser.parse_args()
    result = summarize(args.report, args.flow_log)
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"reported_checks_status": result["reported_checks_status"],
                      "timing_coverage_status": result["timing_coverage_status"],
                      "missing_required_summaries": result["missing_required_summaries"],
                      "unconstrained_io_ports": result["unconstrained_io_ports"],
                      "failing_summary_groups": [x for x in result["summary"] if x["failing"]],
                      "worst_reported_paths": result["worst_reported_paths"][:18]}, indent=2))
