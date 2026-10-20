"""Summarize PDS synthesis timing/resource proxies from XML report DB files."""
from pathlib import Path
import argparse, hashlib, json
import xml.etree.ElementTree as ET


def mhz(value):
    return float(value.replace('MHz', '').strip())


def sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def rows(path):
    table = ET.parse(path).getroot().find("table")
    headers = [x.text for x in table.find("column_headers")]
    return [dict(zip(headers, [x.text for x in row.findall("data")]))
            for row in table.findall("row")]


def summarize(run):
    db = run / "prj_tasks/syn_1/synthesize/report_db"
    fmax = next(x for x in rows(db / "synthesize_report_timing_fmax.db")
                if x["Clock"] == "soc_clk_170")
    setup = next(x for x in rows(db / "synthesize_report_timing_setup.db")
                 if x["Launch Clock"] == "soc_clk_170"
                 and x["Capture Clock"] == "soc_clk_170")
    usage = rows(db / "synthesize_resource_utilization.db")[0]
    result = {
        "run": run.name,
        "report_sha256": {
            "fmax": sha(db / "synthesize_report_timing_fmax.db"),
            "setup": sha(db / "synthesize_report_timing_setup.db"),
            "resource": sha(db / "synthesize_resource_utilization.db"),
        },
        "clock": "soc_clk_170",
        "fmax_mhz": mhz(fmax["Fmax"]),
        "requested_mhz": mhz(fmax["Requested Frequency"]),
        "wns_ns": float(setup["WNS(ns)"]),
        "tns_ns": float(setup["TNS(ns)"]),
        "failing_endpoints": int(setup["Failing Endpoints"]),
        "total_endpoints": int(setup["Total Endpoints"]),
        "resources": {k: usage[k] for k in ("LUT", "FF", "DRM", "APM")},
        "scope": "synthesis proxy only; requires full P&R/STA before performance claim",
    }
    return result


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("runs", nargs="+", type=Path)
    ap.add_argument("--output", type=Path, required=True)
    args = ap.parse_args()
    result = {run.name: summarize(run.resolve()) for run in args.runs}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
