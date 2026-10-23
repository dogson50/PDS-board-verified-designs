#!/usr/bin/env python3
"""Freeze the NPU=1/150 MHz candidate, including all RAM initialization data."""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def tcl_path(path: Path) -> str:
    value = path.resolve().as_posix()
    if any(char in value for char in "{}\n\r"):
        raise ValueError(f"unsupported Tcl path: {path}")
    return "{" + value + "}"


def prepare(seed_project: Path, output: Path, source_list: Path = None,
            scratchpad_banks: int = 4, scratchpad_depth: int = 128,
            cpu_hz: int = 150000000) -> None:
    if cpu_hz not in (125000000, 150000000):
        raise ValueError("only validated 125/150 MHz PLL templates are supported")
    if (scratchpad_banks, scratchpad_depth) not in ((4, 128), (8, 128), (4, 256)):
        raise ValueError("only the baseline and single-parameter A/B variants are supported")
    project = Path(__file__).resolve().parents[1] / "project"
    if output.exists():
        raise FileExistsError(f"refusing to overwrite candidate: {output}")
    if source_list:
        records = json.loads(source_list.read_text(encoding="utf-8"))["sources"]
        sources = [(project / item["path"], item["attributes"]) for item in records]
    else:
        root = ET.parse(seed_project).getroot()
        inputs = root.findall("./members[@category='design_set']//inputs/item[@file]")
        sources = [((seed_project.parent / item.attrib["file"]).resolve(), item.attrib)
                   for item in inputs]
    if not any(path.name == "colorbar2hdmi_ddr_test_150.sv" for path, _ in sources):
        raise ValueError("seed project must select the real 150 MHz top")
    stage = output / "input" / "project"
    output.mkdir(parents=True)
    for folder in ("snapshot/source", "snapshot/ipcore", "snapshot/npu/integration",
                   "snapshot/npu/pf26", "snapshot/npu/tests", "imports"):
        shutil.copytree(project / folder, stage / folder,
                        ignore=shutil.ignore_patterns("__pycache__", "work", "prj_tasks",
                                                     "evidence", "*.log", "*.wlf"))
    constraints = [project / name for name in
                   ("main150_npu_d_strict.fdc", "D635_GSHARE_DECONGESTION.fdc", "lcd_touch_pins.fdc")]
    for path in constraints:
        shutil.copy2(path, stage / path.name)
    frequency_overrides = []
    if cpu_hz == 125000000:
        top_path = stage / "snapshot/source/colorbar2hdmi_ddr_test_150.sv"
        text = top_path.read_text(encoding="utf-8")
        for old, new in (("cpu150_pll u_soc_pll", "cpu125_pll u_soc_pll"),
                         ("150_000_000", "125_000_000"),
                         ("soc_clk_150", "soc_clk_125"), ("150 MHz", "125 MHz")):
            if old not in text:
                raise ValueError("frequency override missing: " + old)
            text = text.replace(old, new)
        top_path.write_text(text, encoding="utf-8")
        fdc_path = stage / "main150_npu_d_strict.fdc"
        text = fdc_path.read_text(encoding="utf-8")
        old = "-multiply_by {6} -divide_by {5}"
        if text.count(old) != 1:
            raise ValueError("unexpected CPU150 generated-clock ratio")
        text = text.replace(old, "-multiply_by {1} -divide_by {1}")
        text = text.replace("soc_clk_150", "soc_clk_125").replace("150 MHz", "125 MHz")
        fdc_path.write_text(text, encoding="utf-8")
        sources = [(project / "imports/d750_125/cpu125_pll.v", attributes)
                   if path.name == "cpu150_pll.v" else (path, attributes)
                   for path, attributes in sources]
        frequency_overrides = ["CPU PLL module and source selection 150->125MHz",
                               "CPU UART/SD and watchdog frequency parameters 150->125MHz",
                               "CPU FDC clock 6/5->1/1 of 125MHz reference; HS SD divider remains 4",
                               "Legacy template filenames retained only inside this frozen candidate"]
    engine_path = stage / "snapshot/npu/integration/npu_engine_subsystem.sv"
    engine = engine_path.read_text(encoding="utf-8")
    for name, old, new in (("NPU_BANKS", 4, scratchpad_banks),
                           ("NPU_DEPTH", 128, scratchpad_depth)):
        literal = f"parameter integer {name} = {old},"
        if engine.count(literal) != 1:
            raise ValueError(f"unexpected source default for {name}")
        engine = engine.replace(literal, f"parameter integer {name} = {new},")
    engine_path.write_text(engine, encoding="utf-8")
    memory_paths = {
        "snapshot/source/soc/boot_image.memh": "snapshot/source/soc/boot_image.memh",
        "rtl/post/cy_exp.mem": "snapshot/npu/pf26/rtl/post/cy_exp.mem",
        "rtl/post/cy_sigmoid.mem": "snapshot/npu/pf26/rtl/post/cy_sigmoid.mem",
        "rtl/tensor/bbl_upsample_divmod_rom.mem":
            "snapshot/npu/pf26/rtl/tensor/bbl_upsample_divmod_rom.mem",
    }
    for relative in memory_paths.values():
        if not (stage / relative).is_file():
            raise FileNotFoundError(stage / relative)
    rewrites = []
    for path in list((stage / "snapshot/source").rglob("*.sv")) + list((stage / "snapshot/npu").rglob("*.sv")):
        content = path.read_text(encoding="utf-8-sig")
        changed = False
        for old, relative in memory_paths.items():
            literal = '"' + old + '"'
            if literal in content:
                content = content.replace(literal, '"' + (stage / relative).as_posix() + '"')
                changed = True
        if changed:
            with path.open("w", encoding="utf-8", newline="\n") as stream:
                stream.write(content)
            rewrites.append(path.relative_to(stage).as_posix())
    top = (stage / "snapshot/source/colorbar2hdmi_ddr_test_150.sv").read_text(encoding="utf-8")
    for required in (f"cpu{cpu_hz // 1000000}_pll u_soc_pll", "ENABLE_NPU = 1", ".ENABLE_R0_RETURN(0)", ".CPU_L2_INDEX_BITS(10)"):
        if required not in top:
            raise ValueError(f"candidate configuration missing: {required}")
    lines = [f"create_project {tcl_path(output / 'SOC150_NPU1.pds')} -project_type rtl -force -syn_tool ads -in_process",
             "set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676",
             "set_option max_threads 16"]
    for path, attributes in sources:
        relative = path.relative_to(project)
        copied = stage / relative
        if not copied.is_file():
            raise FileNotFoundError(copied)
        option = " -verilog" if attributes.get("format") == "verilog" else ""
        lines.append(f"add_design {tcl_path(copied)} -library work{option}")
    lines += [f"add_constraint {tcl_path(stage / path.name)}" for path in constraints]
    includes = " ".join(tcl_path(stage / "snapshot/source" / name) for name in
                        ("cpu/core", "ethernet", "soc"))
    lines += ["set_option -options {top_module d750_b044_lcd_touch_integration include_path {" + includes +
              "} verilog_standard SystemVerilog loop_limit 8192} [get_filesets design_1]",
              "launch_tasks [get_tasks syn_1] -to_action compile",
              "wait_on_tasks [get_tasks syn_1] -to_action compile",
              "set_option -options {top_module d750_b044_lcd_touch_integration top_library work} [get_filesets design_1]",
              "set_option -options {fanout_guide 64 max_path 1000 nworst 1 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]",
              "launch_tasks [get_tasks syn_1] -to_action synthesize",
              "wait_on_tasks [get_tasks syn_1] -to_action synthesize",
              "save_project", "exit"]
    (output / "synth.tcl").write_text("\n".join(lines) + "\n", encoding="utf-8")
    hashes = {}
    for path in stage.rglob("*"):
        if path.is_file():
            relative = path.relative_to(stage)
            original = project / relative
            hashes[relative.as_posix()] = {"source_sha256": sha(original), "staged_sha256": sha(path)}
    manifest = {"created_at": datetime.now().astimezone().isoformat(), "seed_project": str(seed_project),
                "source_list": str(source_list) if source_list else None,
                "cpu_hz": cpu_hz, "npu_hz": 50000000, "enable_npu": 1,
                "sd_hs_actual_hz": cpu_hz // 4,
                "frequency_overrides": frequency_overrides,
                "scratchpad_banks": scratchpad_banks, "scratchpad_depth": scratchpad_depth,
                "scratchpad_override_file": "snapshot/npu/integration/npu_engine_subsystem.sv",
                "r0_diagnostic_return": False, "cpu_cache_changed": False,
                "path_only_rewrites": rewrites, "files": hashes,
                "github_push_allowed": False}
    (output / "INPUT_MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Frozen {len(hashes)} inputs; path-only rewrites: {rewrites}")
    print(f"PDS script: {output / 'synth.tcl'}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed-project", type=Path)
    parser.add_argument("--source-list", type=Path)
    parser.add_argument("--export-source-list", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--scratchpad-banks", type=int, default=4)
    parser.add_argument("--scratchpad-depth", type=int, default=128)
    parser.add_argument("--cpu-hz", type=int, choices=(125000000, 150000000), default=150000000)
    args = parser.parse_args()
    if args.export_source_list:
        if not args.seed_project:
            parser.error("--export-source-list requires --seed-project")
        project = Path(__file__).resolve().parents[1] / "project"
        seed = args.seed_project.resolve()
        inputs = ET.parse(seed).getroot().findall("./members[@category='design_set']//inputs/item[@file]")
        records = [{"path": (seed.parent / item.attrib["file"]).resolve().relative_to(project).as_posix(),
                    "attributes": {k: v for k, v in item.attrib.items() if k != "file"}} for item in inputs]
        with args.export_source_list.open("x", encoding="utf-8") as stream:
            json.dump({"sources": records}, stream, indent=2)
            stream.write("\n")
        print(f"Exported {len(records)} selected sources")
    else:
        if not args.output or not (args.seed_project or args.source_list):
            parser.error("--output and either --seed-project or --source-list are required")
        prepare(args.seed_project.resolve() if args.seed_project else None, args.output.resolve(),
                args.source_list.resolve() if args.source_list else None,
                args.scratchpad_banks, args.scratchpad_depth, args.cpu_hz)
