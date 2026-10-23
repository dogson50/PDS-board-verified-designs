#!/usr/bin/env python3
"""Resolve reviewed CDC endpoints from PDS's structured synthesis netlist export."""
import argparse
import hashlib
import json
import re
import shutil
from datetime import datetime
from pathlib import Path


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def netlist_instances(path):
    instances = {}
    state, current = None, None
    with path.open(encoding="utf-8-sig") as stream:
        for raw in stream:
            line = raw.strip()
            if line == "Inst":
                state, current = "header", None
            elif state == "header":
                name, sep, kind = line.partition(";")
                if not sep or not kind.startswith("GTP_"):
                    raise ValueError(f"invalid PDS instance header: {line}")
                current = {"kind": kind, "pins": set()}
                instances[name] = current
                state = "before_pins"
            elif state == "before_pins" and line == "Pin":
                state = "pins"
            elif state == "pins":
                if not line:
                    state, current = None, None
                else:
                    pin, sep, direction = line.partition(";")
                    if not sep or direction not in {"1", "2", "3"}:
                        raise ValueError(f"invalid PDS pin record: {line}")
                    current["pins"].add(pin)
    return instances


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--hdmi-io-scf", type=Path)
    args = parser.parse_args()
    candidate = args.candidate.resolve()
    netlist = candidate / "prj_tasks/syn_1/synthesize/d750_b044_lcd_touch_integration_syn.netlist"
    instances = netlist_instances(netlist)
    manifest = json.loads((candidate / "INPUT_MANIFEST.json").read_text(encoding="utf-8-sig"))
    cpu_clock = "soc_clk_" + str(manifest["cpu_hz"] // 1000000)
    selections, commands = {}, []

    def select(label, pattern, pin=None, kind=r"GTP_DFF.*", expected=None):
        names = sorted(name for name, record in instances.items()
                       if re.fullmatch(pattern, name) and re.fullmatch(kind, record["kind"]))
        if not names or (expected is not None and len(names) != expected):
            raise ValueError(f"unexpected selection {label}: {len(names)}, expected {expected}")
        if pin and any(pin not in instances[name]["pins"] for name in names):
            raise ValueError(f"missing pin {pin} for {label}")
        objects = [f"{name}/{pin}" if pin else name for name in names]
        selections[label] = {"count": len(objects), "objects": objects}
        if any("{" in value or "}" in value for value in objects):
            raise ValueError("unsupported Tcl delimiter in netlist name")
        return "[get_" + ("pins" if pin else "cells") + " {" + " ".join(objects) + "}]"

    def bounded(source, target, delay, skew=None):
        commands.append(f"set_max_delay -datapath_only {delay:.1f} -from {source} -to {target}")
        if skew is not None:
            commands.append(f"set_max_skew {skew:.1f} -from {source} -to {target}")
        commands.append(f"set_false_path -hold -from {source} -to {target}")

    for channel in ("aw", "w", "ar", "b", "r"):
        prefix = f"u_ddr_axi_cdc/u_{channel}/u_fifo/"
        # PDS splits a logical LUTRAM into packed ram32x2*/ram32x1* cells.
        # A logical WCLK pin did not propagate to those CLK launch points.
        # Cell launch selection retains rd_bin -> RADDR -> rd_data timing.
        source = select(f"{channel}_payload_ram_launch", re.escape(prefix) + r"mem_.*",
                        kind=r"GTP_RAM.*")
        select(f"{channel}_payload_capture", re.escape(prefix) + r"rd_data\[\d+\](?:_inv)?")
        # Packing can replace rd_data[n] by rd_data[n]/opit_0_inv and lose
        # logical-cell endpoint exceptions. Only the write-clock RAM launches
        # cross domains; a capture-clock endpoint survives this replacement.
        # rd_bin -> RADDR and CE paths still launch at read-domain registers.
        capture_clock = "ddrphy_sysclk" if channel in ("aw", "w", "ar") else cpu_clock
        target = "[get_clocks {" + capture_clock + "}]"
        selections[f"{channel}_payload_capture_clock"] = {"clock": capture_clock,
            "reason": "Bound RAM stored-payload launches only; keep read-address/control timing"}
        bounded(source, target, 8.0)

    for label, prefix in (("packet", "u_ethernet_video_link/u_gmii_packet_cdc/"),
                          ("video", "u_dma/g_w0_enabled.u_W0FIFO_VIDEO/w0_ISPbuf_fifo/")):
        for pointer, first in (("wptr", "wptr_gray_rsync1"), ("rptr", "rptr_gray_wsync1")):
            source = select(f"{label}_{pointer}_launch", re.escape(prefix) + pointer +
                            r"_(gray|bin)\[[0-9:]+\](?:_inv)?", "CLK")
            target = select(f"{label}_{pointer}_stage1", re.escape(prefix + first) +
                            r"\[[0-9:]+\](?:_inv)?", "D")
            bounded(source, target, 4.0, 2.0)

    toggle = select("admission_toggle_stage1", r"u_pc_w0_admission/(commit_sync|abort_sync)\[0\]",
                    "D", expected=2)
    abort = select("video_abort_stage1", r"u_dma/g_w0_enabled\.u_W0FIFO_VIDEO/abort_meta_q",
                   "D", expected=1)
    commands.extend((f"set_false_path -to {toggle}", f"set_false_path -to {abort}"))
    ring_source = select("ring_launch", r"u_pc_w0_admission/write_ring\[[0-2]\]", "CLK", expected=3)
    ring_target = select("ring_stage1", r"wr_ring_s1\[[0-2]\]", "D", expected=3)
    bounded(ring_source, ring_target, 4.0, 2.0)
    sof_source = select("sof_launch", r"u_dma/g_w0_enabled\.u_W0FIFO_VIDEO/W0_tuser_r3",
                        "CLK", expected=1)
    sof_target = select("sof_stage1", r"u_dma/g_w0_enabled\.u_W0FIFO_VIDEO/w0fs_r1", "D", expected=1)
    bounded(sof_source, sof_target, 4.0)
    reset = select("fifo_async_reset_entry",
                   r"u_dma/g_w0_enabled\.u_W0FIFO_VIDEO/w0_ISPbuf_fifo/rst_(w|r)_sync\[[01]\]",
                   "P", r"GTP_DFF_P", expected=4)
    commands.append(f"set_false_path -to {reset}")

    output = candidate / "soc150_cdc_review.scf"
    content = ("# Generated exact synthesis endpoints, not packed-cell names.\n"
               "# Same CDC bounds and ownership arguments as soc150_cdc_review.fdc.\n"
               "# RAM cell launches: read-address/control paths must remain timed.\n"
               "# Validate packed endpoints and same-domain coverage after routing.\n" +
               "\n".join(commands) + "\n")
    output.write_text(content, encoding="utf-8")
    report = {"updated_at": datetime.now().astimezone().isoformat(),
              "candidate": str(candidate), "manifest_sha256": sha(candidate / "INPUT_MANIFEST.json"),
              "synthesis_netlist_sha256": sha(netlist), "scf_sha256": sha(output),
              "selections": selections, "constraint_count": len(commands),
              "scope": "Static endpoint resolution only; PDS acceptance, map persistence and full STA still required",
              "github_push_allowed": False}
    if args.hdmi_io_scf:
        original = args.hdmi_io_scf.resolve()
        io_scf = candidate / "soc_hdmi_io_review.scf"
        shutil.copyfile(original, io_scf)
        report["hdmi_io_scf"] = {"source": str(original), "path": str(io_scf),
                                  "sha256": sha(io_scf), "coverage": "PENDING_REVIEW"}
    (candidate / "CDC_SCF_ENDPOINTS.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"constraints": len(commands), "selection_counts":
                      {name: entry.get("count", entry.get("clock")) for name, entry in selections.items()},
                      "scf": str(output)}, indent=2))


if __name__ == "__main__":
    main()
