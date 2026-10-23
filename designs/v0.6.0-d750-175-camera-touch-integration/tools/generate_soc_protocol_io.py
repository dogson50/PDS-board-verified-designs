#!/usr/bin/env python3
"""Bound slow protocol pad paths without inventing synchronous input phases."""
import argparse
import hashlib
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    args = parser.parse_args()
    root = args.candidate.resolve()
    manifest = json.loads((root / "INPUT_MANIFEST.json").read_text(encoding="utf-8-sig"))
    clock = "soc_clk_" + str(manifest["cpu_hz"] // 1000000)
    outputs = "lcd_blk lcd_res lcd_cs lcd_dc lcd_wr lcd_rd lcd_d[*] touch_scl touch_sda touch_int uart_txd hd_scl hd_sda rstn_out phy0_mdc phy0_mdio led[*]"
    inputs = (("uart_rxd touch_int touch_sda lcd_d[*]", clock),
              ("hd_sda", "cfg_clk"), ("phy0_mdio", "ref_clk"))
    lines = ["# Protocol datapath budgets, not an assertion of synchronous external clocks.",
             "# No false paths: all pad-to-core and core-to-pad flight times below are checked.",
             "# GUI LCD writer must retain >=100ns data/pulse/hold gaps; GT911 uses >=2us gaps.",
             "# MDIO changes at falling MDC and samples at rising MDC, 200ns apart.",
             "# HDMI I2C samples a stable slave bit; 10MHz configuration clock, 400kHz I2C.",
             f"set_max_delay -datapath_only 20.0 -to [get_ports {{{outputs}}}]"]
    for ports, domain in inputs:
        lines.append(f"set_max_delay -datapath_only 20.0 -from [get_ports {{{ports}}}] -to [get_clocks {{{domain}}}]")
    path = root / "soc_protocol_io.scf"
    path.write_text("\n".join(lines) + "\n", encoding="ascii")
    report = {"status": "PREPARED_NOT_TIMING_OR_BOARD_PASS",
              "manifest_sha256": hashlib.sha256((root / "INPUT_MANIFEST.json").read_bytes()).hexdigest(),
              "scf_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
              "delay_budget_ns": 20, "required_gui_lcd_gap_ns": 100,
              "scope": "Slow protocol flight-time bounds; verify actual constraints and endpoint paths after route. DDR dedicated PHY, HDMI pixel and SD/RGMII use their own clock constraints. UART/IRQ synchronization and software stable sampling remain required.",
              "github_push_allowed": False}
    (root / "PROTOCOL_IO_BOUNDS.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(path)


if __name__ == "__main__":
    main()
