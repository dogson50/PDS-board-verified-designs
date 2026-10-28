"""Stage the accepted C10 endpoint with the frozen V1 SoC; never alter V1."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
from datetime import datetime
from pathlib import Path


UPSTREAM_COMMIT = "e0e73dcae506f75264b8a3015470fbe2234d2b66"
BASELINE_BIT = "b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as stream:
        stream.write(text)


def quoted(path):
    text = path.resolve().as_posix()
    if any(c in text for c in "{}\n\r"):
        raise ValueError("Unsupported Tcl path")
    return "{" + text + "}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument(
        "--post-max-candidates", type=int, default=300,
        help="C10 postprocessor candidate table depth; 300 preserves upstream bytes",
    )
    parser.add_argument(
        "--npu-hz", type=int, choices=(50, 100), default=50,
        help="independent NPU clock contract; 50 is bring-up, 100 is C10 target",
    )
    args = parser.parse_args()
    if args.post_max_candidates < 16 or args.post_max_candidates > 300:
        raise ValueError("post-max-candidates must be between 16 and 300")
    npu_hz = args.npu_hz
    baseline, output = args.baseline.resolve(), args.output.resolve()
    design = Path(__file__).resolve().parents[1]
    repo = design.parents[1]
    vendor = repo / "third_party/p125-npu"
    source = vendor / "rtl/p125_npu_c10_20261028"
    selected = json.loads((baseline / "selected_build.json").read_text(encoding="utf-8-sig"))
    if selected["sha256"] != BASELINE_BIT:
        raise ValueError("Wrong V1 baseline")
    stage = output / "input/project"
    if stage.exists():
        raise FileExistsError("Refusing to overwrite a candidate")
    publication = json.loads((vendor / "evidence/NPU_C10_20261028/PUBLICATION_MANIFEST.json").read_text())
    upstream = [r for r in publication["files"] if r["path"].startswith("rtl/p125_npu_c10_20261028/")]
    if len(upstream) != 52 or any(sha(vendor / r["path"]) != r["sha256"] for r in upstream):
        raise ValueError("C10 production source/ROM hash mismatch")
    old_stage = baseline / "input/project"
    old_manifest = json.loads((baseline / "INPUT_MANIFEST.json").read_text(encoding="utf-8-sig"))
    for relative, record in old_manifest["files"].items():
        if sha(old_stage / relative) != record["staged_sha256"]:
            raise ValueError("Frozen baseline input changed: " + relative)
    shutil.copytree(old_stage, stage)
    new_rtl = stage / "snapshot/npu/p125_c10"
    shutil.copytree(source, new_rtl)
    post_source = new_rtl / "bbl_npu_yolo_post_candidate.sv"
    post_text = post_source.read_text(encoding="utf-8-sig")
    upstream_post_decl = "parameter integer MAX_CANDIDATES = 300"
    if upstream_post_decl not in post_text:
        raise ValueError("Unexpected C10 postprocessor declaration")
    if args.post_max_candidates != 300:
        post_text = post_text.replace(
            upstream_post_decl,
            f"parameter integer MAX_CANDIDATES = {args.post_max_candidates}",
            1,
        )
        write(post_source, post_text)
    top = stage / "snapshot/source/colorbar2hdmi_ddr_test_125.sv"
    shutil.copy2(design / "project/snapshot/source" / top.name, top)
    text = top.read_text(encoding="utf-8-sig")
    for token in ("p125_graph74_cpu_endpoint u_npu_endpoint", "cpu125_pll u_soc_pll",
                  "ENABLE_NPU = 1", ".ENABLE_R0_RETURN(0)", ".CPU_L2_INDEX_BITS(10)"):
        if token not in text:
            raise ValueError("Unexpected SoC configuration: " + token)
    if npu_hz == 100:
        text = text.replace("npu50_pll u_npu_pll", "npu100_pll u_npu_pll", 1)
    elif "npu50_pll u_npu_pll" not in text:
        raise ValueError("Expected the 50 MHz bring-up PLL instance")
    write(top, text)
    # The historical candidate contains the old 50 MHz file. Replace it with
    # the checked-in parameterized source so the 100 MHz wrapper is present.
    pll_target = stage / "snapshot/npu/integration/npu50_pll.v"
    shutil.copy2(design / "project/snapshot/npu/integration/npu50_pll.v", pll_target)
    # Only relocate frozen absolute initialization paths; leave C10 bytes exact.
    for path in stage.rglob("*"):
        if path.is_file() and path.suffix in (".v", ".sv", ".vh", ".fdc") and new_rtl not in path.parents:
            original = path.read_bytes()
            updated = original.replace(old_stage.as_posix().encode("ascii"), stage.as_posix().encode("ascii"))
            if updated != original:
                path.write_bytes(updated)
    sources = []
    excluded = []
    for line in (baseline / "synth.tcl").read_text(encoding="utf-8-sig").splitlines():
        match = re.fullmatch(r"add_design \{([^}]+)\}(.*)", line)
        if not match:
            continue
        relative = Path(match[1]).relative_to(old_stage)
        name = relative.as_posix()
        if (name.startswith("snapshot/npu/") and relative.name != "npu50_pll.v") or relative.name in (
                "async_fifo_gray.v", "axi_cdc_channel.v"):
            excluded.append(name)
            continue
        if relative.name == "colorbar2hdmi_ddr_test_150.sv":
            relative = top.relative_to(stage)
        sources.append((stage / relative, match[2]))
    for relative in (vendor / "synthesis/c10/sources.f").read_text().splitlines():
        if relative.strip():
            sources.append((new_rtl / Path(relative).name, " -library work"))
    if len([p for p, _ in sources if p.parent == new_rtl]) != 49:
        raise ValueError("Incomplete C10 source list")
    modules = {}
    for path, _ in sources:
        if not path.is_file():
            raise FileNotFoundError(path)
        if path.suffix not in (".v", ".sv"):
            continue
        for raw_name in re.findall(rb"^\s*module\s+(\w+)", path.read_bytes(), re.M):
            name = raw_name.decode("ascii")
            if name in modules:
                raise ValueError("Duplicate module: " + name)
            modules[name] = str(path.relative_to(stage))
    # The published C10 has exact relative ROM paths. Stage each at the build CWD.
    shutil.copy2(new_rtl / "silu.mem", output / "silu.mem")
    (output / "rtl/post").mkdir(parents=True)
    for name in ("cy_exp.mem", "cy_sigmoid.mem"):
        shutil.copy2(new_rtl / "post" / name, output / "rtl/post" / name)
    constraints = [stage / name for name in (
        "main150_npu_d_strict.fdc", "D635_GSHARE_DECONGESTION.fdc", "lcd_touch_pins.fdc")]
    if npu_hz == 100:
        fdc = constraints[0]
        fdc_text = fdc.read_text(encoding="utf-8-sig")
        old = "create_generated_clock -name {npu_clk_50} -source [get_ports {clk_p}] [get_pins {g_npu.u_npu_pll/clkout0}] -master_clock [get_clocks {ref_clk}] -multiply_by {2} -divide_by {5}"
        new = "create_generated_clock -name {npu_clk_100} -source [get_ports {clk_p}] [get_pins {g_npu.u_npu_pll/clkout0}] -master_clock [get_clocks {ref_clk}] -multiply_by {4} -divide_by {5}"
        if old not in fdc_text:
            raise ValueError("NPU50 generated-clock contract not found in staged FDC")
        write(fdc, fdc_text.replace(old, new, 1).replace("NPU 50MHz", "NPU 100MHz", 1))
    includes = [stage / "snapshot/source" / name for name in ("cpu/core", "ethernet", "soc")]
    lines = ["create_project " + quoted(output / "SOC125_P125_C10.pds") +
             " -project_type rtl -force -syn_tool ads -in_process",
             "set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676",
             "set_option max_threads 16"]
    lines += ["add_design " + quoted(path) + options for path, options in sources]
    lines += ["add_constraint " + quoted(path) for path in constraints]
    lines += ["set_option -options {top_module d750_b044_lcd_touch_integration include_path {" +
              " ".join(quoted(p) for p in includes) +
              "} verilog_standard SystemVerilog loop_limit 8192 compiler_directives {SYNTHESIS=1}} [get_filesets design_1]",
              "launch_tasks [get_tasks syn_1] -to_action compile",
              "wait_on_tasks [get_tasks syn_1] -to_action compile",
              "set_option -options {top_module d750_b044_lcd_touch_integration top_library work} [get_filesets design_1]",
              "set_option -options {fanout_guide 64 max_path 1000 nworst 20 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]",
              "launch_tasks [get_tasks syn_1] -to_action synthesize",
              "wait_on_tasks [get_tasks syn_1] -to_action synthesize", "save_project", "exit"]
    write(output / "synth.tcl", "\n".join(lines) + "\n")
    manifest = {
        "created_at": datetime.now().astimezone().isoformat(), "candidate": str(output),
        "baseline": str(baseline), "baseline_bit_sha256": BASELINE_BIT,
        "upstream_url": "https://github.com/dogson50/p125-npu-yolov8-d750",
        "upstream_commit": UPSTREAM_COMMIT, "upstream_source_rom_count": len(upstream),
        "upstream_variant": "c10_geometry_precompute",
        "post_max_candidates": args.post_max_candidates,
        "post_storage_variant": "UPSTREAM_EXACT" if args.post_max_candidates == 300 else "CONTROLLED_C10_POST_DEPTH",
        "npu_clock_contract": "C10_NPU100_UI170" if npu_hz == 100 else "BRINGUP_NPU50",
        "cpu_hz": 125000000, "npu_hz": npu_hz * 1000000, "enable_npu": 1,
        "cpu_cache_changed": False, "r0_diagnostic_return": False,
        "dma_owner": "Existing single V1 DMA4DDR_ctrl_v1; no extra AXI master",
        "firmware_compatibility": "PENDING: old PF26 GUI service must be replaced; MMIO ID is 0x50313700",
        "cdc_io_review": "PENDING: do not reuse PF26-specific mapped endpoint exceptions",
        "excluded_designs": excluded,
        "sources": [str(p.relative_to(stage)) for p, _ in sources],
        "files": {str(p.relative_to(stage)): {"staged_sha256": sha(p)}
                  for p in stage.rglob("*") if p.is_file()},
        "qualification": {k: "PENDING" for k in (
            "rtl_sim", "synthesis", "pnr_multicorner_sta", "bitstream", "board", "user_acceptance")},
        "github_push_allowed": False,
    }
    write(output / "INPUT_MANIFEST.json", json.dumps(manifest, indent=2) + "\n")
    print(json.dumps({"candidate": str(output), "sources": len(sources), "modules": len(modules),
                      "upstream_source_rom_sha256": "PASS_52_FILES"}, indent=2))


if __name__ == "__main__":
    main()
