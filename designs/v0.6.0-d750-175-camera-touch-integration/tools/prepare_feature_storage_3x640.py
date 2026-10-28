"""Create an isolated C10 candidate with a 3x640x64 feature-bank mapping.

The transformation is deliberately limited to ``p125_feature_storage_pool``.
It preserves four logical banks, the 0..1919 word address space, one read and
one write per bank, synchronous read latency, read-first collision behavior,
phase ownership, and all protocol checks.  It never edits the upstream RTL or
the source candidate in place.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
from datetime import datetime
from pathlib import Path


MODULE_NAME = "p125_feature_storage_pool"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_utf8(path: Path, text: str) -> None:
    with path.open("w", encoding="utf-8", newline="\n") as stream:
        stream.write(text)


def replace_feature_pool(path: Path) -> tuple[str, str]:
    text = path.read_text(encoding="utf-8-sig")
    module_start = text.index(f"module {MODULE_NAME}(")
    module_end = text.index("\nendmodule", module_start) + len("\nendmodule")
    old = text[module_start:module_end]
    new = r'''module p125_feature_storage_pool(
 input logic clk,rst_n,input logic[1:0]phase,
 input logic[2:0][3:0]s_we,s_re,
 input logic[2:0][3:0][10:0]s_wa,s_ra,
 input logic[2:0][3:0][127:0]s_wd,output logic[2:0][3:0][127:0]s_rd,
 output logic protocol_error
);
 wire[1:0]owner=phase;
 wire[3:0]we=s_we[owner],re=s_re[owner];
 wire[3:0][10:0]wa=s_wa[owner],ra=s_ra[owner];
 wire[3:0][127:0]wd=s_wd[owner];logic[3:0][127:0]q;
 // Each logical 1920x128 bank is three address segments and two 64-bit
 // memories per segment.  The external contract remains 1R1W and 128 bits.
 for(genvar b=0;b<4;b++)begin:bank
  (* syn_ramstyle="block_ram" *)logic[63:0]mem_lo0[0:639];
  (* syn_ramstyle="block_ram" *)logic[63:0]mem_hi0[0:639];
  (* syn_ramstyle="block_ram" *)logic[63:0]mem_lo1[0:639];
  (* syn_ramstyle="block_ram" *)logic[63:0]mem_hi1[0:639];
  (* syn_ramstyle="block_ram" *)logic[63:0]mem_lo2[0:639];
  (* syn_ramstyle="block_ram" *)logic[63:0]mem_hi2[0:639];
  wire[1:0]wseg=(wa[b]<11'd640)?2'd0:(wa[b]<11'd1280)?2'd1:2'd2;
  wire[1:0]rseg=(ra[b]<11'd640)?2'd0:(ra[b]<11'd1280)?2'd1:2'd2;
  wire[9:0]widx=(wa[b]<11'd640)?wa[b]:(wa[b]<11'd1280)?(wa[b]-11'd640):(wa[b]-11'd1280);
  wire[9:0]ridx=(ra[b]<11'd640)?ra[b]:(ra[b]<11'd1280)?(ra[b]-11'd640):(ra[b]-11'd1280);
  always_ff@(posedge clk)begin
   if(we[b]&&wa[b]<11'd1920)begin
    case(wseg)
     2'd0:begin mem_lo0[widx]<=wd[b][63:0];mem_hi0[widx]<=wd[b][127:64];end
     2'd1:begin mem_lo1[widx]<=wd[b][63:0];mem_hi1[widx]<=wd[b][127:64];end
     default:begin mem_lo2[widx]<=wd[b][63:0];mem_hi2[widx]<=wd[b][127:64];end
    endcase
   end
   if(re[b]&&ra[b]<11'd1920)begin
    case(rseg)
     2'd0:q[b]<={mem_hi0[ridx],mem_lo0[ridx]};
     2'd1:q[b]<={mem_hi1[ridx],mem_lo1[ridx]};
     default:q[b]<={mem_hi2[ridx],mem_lo2[ridx]};
    endcase
   end
  end
 end
 for(genvar c=0;c<3;c++)assign s_rd[c]=q;
 (* syn_preserve=1 *)logic[2:0]client_error;
 (* syn_preserve=1 *)logic phase_error;
 assign protocol_error=phase_error||(|client_error);
 always_ff@(posedge clk)begin
  if(!rst_n)phase_error<=0;
  else if(phase>2)phase_error<=1;
 end
 for(genvar c=0;c<3;c++)begin:client_checks
  wire[3:0]bad_address,collision;
  for(genvar b=0;b<4;b++)begin:bank_checks
   assign bad_address[b]=(s_we[c][b]&&s_wa[c][b]>=1920)||
                         (s_re[c][b]&&s_ra[c][b]>=1920);
   assign collision[b]=s_we[c][b]&&s_re[c][b]&&s_wa[c][b]==s_ra[c][b];
  end
  always_ff@(posedge clk)begin
   if(!rst_n)client_error[c]<=0;
   else if((phase!=2'(c)&&(|s_we[c]|| |s_re[c]))||(|bad_address)||(|collision))
    client_error[c]<=1;
  end
 end
endmodule'''
    write_utf8(path, text[:module_start] + new + text[module_end:])
    return sha256(path), sha256(path)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_candidate", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    source = args.source_candidate.resolve()
    output = args.output.resolve()
    source_input = source / "input/project"
    if not source_input.is_dir():
        raise FileNotFoundError(source_input)
    if output.exists():
        raise FileExistsError(f"refusing to overwrite {output}")
    output.mkdir(parents=True)
    shutil.copytree(source_input, output / "input/project")
    for relative in ("synth.tcl", "INPUT_MANIFEST.json"):
        src = source / relative
        if src.is_file():
            text = src.read_text(encoding="utf-8-sig")
            text = text.replace(source.as_posix(), output.as_posix())
            write_utf8(output / relative, text)
    for relative in ("silu.mem", "rtl/post/cy_exp.mem", "rtl/post/cy_sigmoid.mem"):
        src = source / relative
        if src.is_file():
            target = output / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, target)
    rtl = output / "input/project/snapshot/npu/p125_c10/p125_graph74_fabric.sv"
    before = sha256(rtl)
    replace_feature_pool(rtl)
    after = sha256(rtl)
    manifest = {
        "created_at": datetime.now().astimezone().isoformat(),
        "source_candidate": str(source),
        "candidate": str(output),
        "variant": "FEATURE_POOL_4BANK_3X640X64",
        "upstream_source_unchanged": True,
        "changed_file": str(rtl.relative_to(output / "input/project")),
        "source_sha256": before,
        "candidate_sha256": after,
        "logical_contract": {
            "banks": 4,
            "logical_words_per_bank": 1920,
            "logical_width_bits": 128,
            "physical_segments_per_bank": 3,
            "physical_width_bits": 64,
            "read_ports": 1,
            "write_ports": 1,
            "read_latency_cycles": 1,
            "phase_ownership": "unchanged",
            "graph74": "unchanged",
        },
        "expected_drm_delta": "-8 theoretical (32 -> 24 for feature pool); synthesis required",
        "qualification": {
            "rtl_compile": "PENDING",
            "full74_golden": "PENDING",
            "quick_synthesis": "PENDING",
            "pnr_sta": "NOT_STARTED",
            "bitstream": "NOT_STARTED",
            "board": "NOT_STARTED",
        },
    }
    write_utf8(output / "FEATURE_POOL_3X640_MANIFEST.json", json.dumps(manifest, indent=2) + "\n")
    print(json.dumps(manifest, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
