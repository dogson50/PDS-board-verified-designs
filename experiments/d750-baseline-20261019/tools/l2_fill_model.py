"""Arithmetic sweep for sequential early-restart hypotheses.

This is not a cycle-accurate simulation. It does not claim that the current RTL
implements early restart; it estimates the latency that a protocol change
would expose for each critical-word offset while preserving the measured
line-fill beat interval.
"""
from pathlib import Path
import argparse, json


def model(misses: int, total_cycles: int, full_latency: int = 26,
          beat_interval: int = 2, beats: int = 8):
    rows = []
    for offset in range(beats):
        # The current bridge returns only after the last beat. A critical-word
        # response at offset k arrives k beat intervals after the first beat.
        equivalent_base_latency = full_latency - (beats - 1) * beat_interval
        cwo_latency = equivalent_base_latency + offset * beat_interval
        gain = full_latency - cwo_latency
        rows.append({
            "critical_word_offset": offset,
            "response_latency_cycles": cwo_latency,
            "latency_gain_cycles": gain,
            "all_misses_upper_bound_cycle_gain": misses * gain,
            "all_misses_upper_bound_fraction": misses * gain / total_cycles,
        })
    return {
        "misses": misses,
        "total_cycles": total_cycles,
        "full_line_latency_cycles": full_latency,
        "beat_interval_cycles": beat_interval,
        "beats": beats,
        "assumption": "arithmetic only; sequential early restart; all savings assumed exposed; fixed non-beat overhead; not measured first-beat latency; no RTL change",
        "offsets": rows,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--result", type=Path,
                    default=Path("experiments/d750-baseline-20261019/evidence/l2_analysis/RESULT.json"))
    ap.add_argument("--output", type=Path)
    args = ap.parse_args()
    raw = json.loads(args.result.read_text())
    out = []
    for item in raw:
        out.append({
            "mode": item["mode"],
            "measured": {"misses": item["probe"]["miss_n"], "cycles": item["cycles"]},
            "model": model(item["probe"]["miss_n"], item["cycles"],
                            full_latency=item["probe"]["miss_max"], beat_interval=2),
        })
    text = json.dumps(out, indent=2)
    if args.output:
        args.output.write_text(text + "\n")
    print(text)


if __name__ == "__main__":
    main()
