"""Patch an isolated staged C10 candidate with the measured 2-bank A-bank mapping."""
from __future__ import annotations

import argparse
import hashlib
import json
from datetime import datetime
from pathlib import Path

REPLACEMENT = r'''   wire native_read=rd&&native144[feed_owner];
   wire[3:0]native_pair=4'(r/2)^read_k[3:0];
   wire[8:0]native_shared_ra=9'((exec_stripe[feed_owner][0]?144:0)+
                                 (int'(read_k[7:4])<<4)+int'(native_pair));
   wire native_bank_we=native_put&&(s_lanes[write_owner]==4||1'(r%2)==fill_pixel[write_owner][1]);
   wire[8:0]physical_wa=native_put?native_shared_wa:wa;
   wire[8:0]physical_ra=native_read?native_shared_ra:ra;
   wire[17:0]native_wdata=native_wstage[r%2][4][r/2];
   p125_graph74_abank_row #(
    .USE_LUTRAM((r<8)||(r>=16&&r<24))
   ) u_abank_row(
    .clk,.rst_n,.rd,.write_row,.native_put,.native_bank_we,
    .native_read,.physical_wa,.physical_ra,.native_wdata,.write_data,
    .s_lanes(s_lanes[write_owner]),.fill_pixel(fill_pixel[write_owner][0]),
    .aq(aq[r])
   );
`ifndef SYNTHESIS
   always_ff@(posedge clk)if(rst_n)begin
    if(native_put&&write_row)$fatal(1,"Native/compact A simultaneous write");
    if(native_bank_we&&native_read&&physical_wa==physical_ra)$fatal(1,"Native physical A read/write alias");
   end
`endif
'''

HELPER = r'''

// Candidate-only A-bank row wrapper. The generate branches differ only in RAM inference.
module p125_graph74_abank_row #(
 parameter integer USE_LUTRAM=0, parameter integer DEPTH=512
)(
 input logic clk,input logic rst_n,input logic rd,input logic write_row,
 input logic native_put,input logic native_bank_we,input logic native_read,
 input logic[8:0]physical_wa,input logic[8:0]physical_ra,
 input logic[17:0]native_wdata,input logic[71:0]write_data,
 input logic[2:0]s_lanes,input logic fill_pixel,output logic[71:0]aq
);
 if(USE_LUTRAM)begin:lutram
  (* syn_ramstyle="lut_ram" *) logic[71:0] mem[0:DEPTH-1];
  for(genvar byte_lane=0;byte_lane<8;byte_lane++)begin:byte_enable
   if(byte_lane<2)begin:native_capable
    wire native_we=native_bank_we&&(s_lanes==4||byte_lane==fill_pixel);
    always_ff@(posedge clk)if(write_row||native_we)
     mem[physical_wa][byte_lane*9+:9]<=native_put?native_wdata[byte_lane*9+:9]:write_data[byte_lane*9+:9];
   end else begin:compact_only
    always_ff@(posedge clk)if(write_row)mem[physical_wa][byte_lane*9+:9]<=write_data[byte_lane*9+:9];
   end
  end
  always_ff@(posedge clk)if(rd)aq<=mem[physical_ra];
 end else begin:block_ram
  (* syn_ramstyle="block_ram" *) logic[71:0] mem[0:DEPTH-1];
  for(genvar byte_lane=0;byte_lane<8;byte_lane++)begin:byte_enable
   if(byte_lane<2)begin:native_capable
    wire native_we=native_bank_we&&(s_lanes==4||byte_lane==fill_pixel);
    always_ff@(posedge clk)if(write_row||native_we)
     mem[physical_wa][byte_lane*9+:9]<=native_put?native_wdata[byte_lane*9+:9]:write_data[byte_lane*9+:9];
   end else begin:compact_only
    always_ff@(posedge clk)if(write_row)mem[physical_wa][byte_lane*9+:9]<=write_data[byte_lane*9+:9];
   end
  end
  always_ff@(posedge clk)if(rd)aq<=mem[physical_ra];
 end
endmodule
'''

def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("candidate", type=Path)
    args = parser.parse_args()
    candidate = args.candidate.resolve()
    source = candidate / "input/project/snapshot/npu/p125_c10/p125_graph74_frontend.sv"
    if not source.is_file():
        raise FileNotFoundError(source)
    text = source.read_text(encoding="utf-8-sig")
    marker = '   (* syn_ramstyle="block_ram" *)logic[71:0]mem[0:ADEPTH-1];'
    start = text.find(marker)
    if start < 0:
        raise ValueError("A-bank block RAM marker not found")
    end_marker = "  end else begin:bounded_compact_upper"
    end = text.find(end_marker, start)
    if end < 0 or text.find(marker, end + 1) >= 0:
        raise ValueError("ambiguous A-bank replacement range")
    original_sha = sha(source)
    patched = text[:start] + REPLACEMENT + text[end:]
    patched = patched.replace("\n wire native_put=(|put)&&native144[write_owner];", "\n", 1)
    native_stage = " wire[1:0][4:0][15:0][17:0]native_wstage,native_rstage;"
    if native_stage not in patched:
        raise ValueError("native stage declaration not found")
    patched = patched.replace(
        native_stage,
        native_stage + "\n  wire native_put=(|put)&&native144[write_owner];",
        1,
    )
    if "module p125_graph74_abank_row" not in patched:
        patched += HELPER
    with source.open("w", encoding="utf-8", newline="\n") as stream:
        stream.write(patched)
    record = {
        "updated_at": datetime.now().astimezone().isoformat(),
        "candidate": str(candidate),
        "source": str(source),
        "original_sha256": original_sha,
        "patched_sha256": sha(source),
        "variant": "abank4_hybrid2_full_c10",
        "lutram_rows": list(range(0, 8)) + list(range(16, 24)),
        "block_rows": list(range(8, 16)) + list(range(24, 32)),
        "contract": {
            "depth": 512, "width": 72, "lane_width": 9, "lanes_per_row": 8,
            "read_latency_cycles": 1, "same_address_behavior": "read_first",
            "native_a_path_preserved": True, "graph74_and_ddr_unchanged": True,
        },
        "qualification": {
            "rtl_compile": "PENDING", "full74": "PENDING",
            "quick_soc_synthesis": "PENDING", "pnr_sta": "NOT_STARTED",
            "board": "NOT_STARTED",
        },
    }
    (candidate / "ABANK_HYBRID_MANIFEST.json").write_text(
        json.dumps(record, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(json.dumps(record, indent=2, ensure_ascii=False))
    return 0

if __name__ == "__main__":
    raise SystemExit(main())

