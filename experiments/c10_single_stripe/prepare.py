"""Create an isolated single-generic-stripe frontend; never edit upstream RTL."""
import argparse
import hashlib
import json
from pathlib import Path


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError("source anchor changed: " + old)
    return text.replace(old, new)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    repo = Path(__file__).resolve().parents[2]
    source = repo / "third_party/p125-npu/rtl/p125_npu_c10_20261028/p125_graph74_frontend.sv"
    text = source.read_text()
    text = replace_once(text, "localparam ADEPTH=512,AA=$clog2(ADEPTH)",
                        "localparam ADEPTH=256,AA=$clog2(ADEPTH)")
    text = replace_once(text, "int'(exec_stripe[feed_owner][0])*int'(stripe_words[feed_owner])",
                        "int'(!generic_weight_phase&&exec_stripe[feed_owner][0])*int'(stripe_words[feed_owner])")
    text = replace_once(text, "int'(fill_stripe[write_owner][0])*int'(stripe_words[write_owner])",
                        "int'(!generic_weight_phase&&fill_stripe[write_owner][0])*int'(stripe_words[write_owner])")
    text = replace_once(text, "!ready_bank[f][fill_stripe[f][0]];",
                        "!ready_bank[f][fill_stripe[f][0]]&&(!generic_weight_phase||fill_stripe[f]==exec_stripe[f]);")
    text = replace_once(text, "(fill_stripe[write_owner][0]?144:0)",
                        "(!generic_weight_phase&&fill_stripe[write_owner][0]?144:0)")
    text = replace_once(text, "(exec_stripe[feed_owner][0]?144:0)",
                        "(!generic_weight_phase&&exec_stripe[feed_owner][0]?144:0)")
    text = replace_once(text, 'if(native_put&&native_shared_wa>=288)',
                        'if(native_put&&native_shared_wa>=(generic_weight_phase?144:288))')
    args.out.mkdir(parents=True, exist_ok=False)
    target = args.out / source.name
    target.write_text(text)
    result = {
        "hypothesis": "Serialize generic A fill/feed; preserve chain contexts and weights; halve 32 lower A banks.",
        "qualification": "UNVERIFIED_CANDIDATE",
        "source": str(source), "source_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
        "candidate_sha256": hashlib.sha256(target.read_bytes()).hexdigest(),
        "logical_bits_removed": 32 * 256 * 72,
        "theoretical_drm36k_removed": 16,
        "ddr_traffic_delta_expected": 0,
        "reject_if": ["port mismatch", "Full74 mismatch/deadlock", "no material whole-SoC resource benefit"],
        "budgets_seconds": {"directed_per_tool": 90, "full74_run": 900, "module_synthesis": 180},
        "production_rtl_modified": False,
    }
    (args.out / "CANDIDATE.json").write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
