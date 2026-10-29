"""One physical four-row mirror slot per client; preserve phase and paired read ports."""
import argparse
import hashlib
import json
from pathlib import Path


def change(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError("source anchor changed: " + old)
    return text.replace(old, new)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    repo = Path(__file__).resolve().parents[2]
    rtl = repo / "third_party/p125-npu/rtl/p125_npu_c10_20261028"
    args.out.mkdir(parents=True, exist_ok=False)
    changes = {
        "p125_feature_mirror_packets_external.sv": [
            ("DEPTH=2*WORDS", "DEPTH=WORDS"),
            ("!ready_bank[fill_stripe[0]];", "!ready_bank[fill_stripe[0]]&&fill_stripe==read_stripe;"),
            ("read_stripe[0]*WORDS+raster_i*G+local_g", "raster_i*G+local_g"),
            ("fill_stripe[0]*WORDS+fill_index", "fill_index"),
        ],
        "p125_runtime_mirror_external.sv": [
            ("localparam SLOT=4*MAX_ROW_WORDS", "localparam SLOT=2*MAX_ROW_WORDS"),
            ("!ready_bank[fill_stripe[0]];", "!ready_bank[fill_stripe[0]]&&fill_stripe==read_stripe;"),
            ("int'(fill_stripe[0])*(SLOT/2)+", ""),
            ("int'(read_stripe[0])*(SLOT/2)+", ""),
            ("wa>=2*SLOT||(wa%SLOT)/(SLOT/2)!=int'(fill_stripe[0])", "wa>=2*SLOT"),
        ],
        "p125_mirror_storage_pool.sv": [
            ("localparam BANK_WORDS=2560;", "localparam BANK_WORDS=1280;"),
            ("wire[2:0][127:0]q;wire[2:0][1:0]mq;", "wire[1:0][127:0]q;wire[1:0][1:0]mq;"),
            ("for(genvar p=0;p<3;p++)", "for(genvar p=0;p<2;p++)"),
            ("localparam WORDS=p==2?512:1024", "localparam WORDS=p==1?256:1024"),
        ],
    }
    inputs = {}
    for name, edits in changes.items():
        source = rtl / name
        text = source.read_text()
        for old, new in edits:
            text = change(text, old, new)
        target = args.out / name
        target.write_text(text)
        inputs[name] = {"baseline_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
                        "candidate_sha256": hashlib.sha256(target.read_bytes()).hexdigest()}
    manifest = {
        "status": "UNVERIFIED_CANDIDATE", "source_hashes": inputs,
        "hypothesis": "Remove second four-row mirror slot in every phase, keep two banks/paired reads and both prefix/chain clients",
        "physical_segments_removed_per_bank": "second 1024x128 plus 512x128 replaced by one 256x128 segment",
        "logical_payload_bits_removed": 2 * 1280 * 128,
        "estimated_drm36k_delta_width_aware": -8,
        "ddr_bytes_delta_expected": 0,
        "new_protocol": "next stripe may fill only after previous stripe read is captured; DDR output queues and final B Fence unchanged",
        "reject_if": ["cross-tool port mismatch", "Full74 mismatch or deadlock", "no actual module DRM reduction", "whole-SoC repack cancels benefit"],
        "budget_seconds": {"directed": 90, "full74": 900, "module_synthesis": 180},
    }
    (args.out / "CANDIDATE.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
