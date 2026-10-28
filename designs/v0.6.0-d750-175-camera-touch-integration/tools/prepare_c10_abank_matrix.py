"""Create four isolated PDS A-bank mapping candidates without touching C10 RTL."""
from __future__ import annotations

import argparse
import json
import shutil
from pathlib import Path


def write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as stream:
        stream.write(text)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--pds", default=r"A:/pango/PDS_2025.2-ads/bin/pds_shell.exe")
    args = parser.parse_args()
    root = args.root.resolve()
    source = Path(__file__).resolve().parents[1] / "tests/c10_abank_storage.sv"
    if root.exists():
        raise FileExistsError(root)
    root.mkdir(parents=True)
    for banks in (4, 8):
        for use_lutram, style in ((0, "block"), (1, "lutram")):
            name = f"abank{banks}_{style}"
            out = root / name
            out.mkdir()
            shutil.copy2(source, out / "c10_abank_storage.sv")
            write(out / "top.sv", f'''module c10_abank_compare_top(
    input logic clk, input logic wr_valid, input logic [8:0] wr_addr,
    input logic [255:0] wr_be, input logic [2303:0] wr_data,
    input logic rd_valid, input logic [8:0] rd_addr,
    output logic [2303:0] rd_data
);
    c10_abank_storage #(.BANKS({banks}), .USE_LUTRAM({use_lutram})) u_dut(.*);
endmodule
''')
            fdc = out / "abank.fdc"
            write(fdc, "\n".join([
                "create_clock -name {clk} [get_ports {clk}] -period {10.0} -waveform {0 5.0}",
                "set_input_delay -clock [get_clocks {clk}] -max 1.0 [get_ports {wr_valid rd_valid wr_addr[*] rd_addr[*] wr_be[*] wr_data[*]}]",
                "set_output_delay -clock [get_clocks {clk}] -max 1.0 [get_ports {rd_data[*]}]",
                "",
            ]))
            tcl = "\n".join([
                f"create_project {{{(out / 'abank.pds').as_posix()}}} -project_type rtl -force -syn_tool ads -in_process",
                "set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676",
                "set_option max_threads 16",
                f"add_design {{{(out / 'c10_abank_storage.sv').as_posix()}}}",
                f"add_design {{{(out / 'top.sv').as_posix()}}}",
                f"add_constraint {{{fdc.as_posix()}}}",
                f"set_option -options {{top_module c10_abank_compare_top include_path {{{(out).as_posix()}}} verilog_standard SystemVerilog compiler_directives {{SYNTHESIS=1}}}} [get_filesets design_1]",
                "launch_tasks [get_tasks syn_1] -to_action compile",
                "wait_on_tasks [get_tasks syn_1] -to_action compile",
                "set_option -options {top_module c10_abank_compare_top top_library work} [get_filesets design_1]",
                "set_option -options {fanout_guide 64 max_path 1000 nworst 20 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]",
                "launch_tasks [get_tasks syn_1] -to_action synthesize",
                "wait_on_tasks [get_tasks syn_1] -to_action synthesize",
                "save_project",
                "exit",
                "",
            ])
            write(out / "synth.tcl", tcl)
            write(out / "MANIFEST.json", json.dumps({
                "variant": name, "banks": banks, "use_lutram": bool(use_lutram),
                "logical_rows": 32, "depth": 512, "width_per_row": 72,
                "read_latency_cycles": 1, "same_address_behavior": "read_first",
                "scope": "isolated A-bank mapping; not full C10 qualification",
                "pds": args.pds,
            }, indent=2) + "\n")
    print(root)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
