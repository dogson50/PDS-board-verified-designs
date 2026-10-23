#!/usr/bin/env python3
"""Audit explicit Boot RAM initialization in PDS's structural mapped netlist."""
import argparse
import hashlib
import json
import re
from collections import Counter
from datetime import datetime
from pathlib import Path


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def audit_npu_roms(candidate, netlist):
    stage = candidate / "input/project"
    manifest = json.loads((candidate / "INPUT_MANIFEST.json").read_text(encoding="utf-8-sig"))
    tables = []
    for relative, width, depth in (
            ("snapshot/npu/pf26/rtl/post/cy_exp.mem", 32, 256),
            ("snapshot/npu/pf26/rtl/post/cy_sigmoid.mem", 16, 256),
            ("snapshot/npu/pf26/rtl/tensor/bbl_upsample_divmod_rom.mem", 12, 4096)):
        path = stage / relative
        tokens = path.read_text(encoding="ascii").split()
        if len(tokens) != depth or any(not re.fullmatch(r"[0-9a-fA-F]+", token) for token in tokens):
            raise ValueError(f"incomplete or unknown NPU ROM contents: {relative}")
        values = [int(token, 16) for token in tokens]
        if any(value >= (1 << width) for value in values):
            raise ValueError(f"NPU ROM width overflow: {relative}")
        digest = sha(path)
        if digest != manifest["files"][relative]["staged_sha256"]:
            raise ValueError(f"frozen NPU ROM hash changed: {relative}")
        if path.name == "bbl_upsample_divmod_rom.mem":
            for address, value in enumerate(values):
                scale, coordinate = divmod(address, 256)
                expected = ((coordinate // scale) << 4) | (coordinate % scale) if scale else 0
                if value != expected:
                    raise ValueError(f"upsample quotient/remainder mismatch at {address}")
        tables.append({"path": relative, "width": width, "depth": depth, "sha256": digest})

    references = []
    for source in (stage / "snapshot/npu/pf26/rtl").rglob("*.sv"):
        for filename in re.findall(r'\$readmemh\("([^"\n]+)"', source.read_text(encoding="utf-8")):
            path = Path(filename)
            if not path.is_absolute() or not path.is_file():
                raise ValueError(f"NPU ROM reference escapes frozen input: {source}: {filename}")
            path.resolve().relative_to(stage.resolve())
            references.append({"source": source.relative_to(stage).as_posix(),
                               "table": path.relative_to(stage).as_posix()})
    mapped = []
    pattern = (r"(?ms)^\s*(GTP_(?:ROM\w+|DRM\w+))\s*(?:/\*.*?\*/\s*)?"
               r"#\((.*?)\)\s+(\S+)\s*\(")
    for match in re.finditer(pattern, netlist):
        primitive, parameters, instance = match.groups()
        if not any(name in instance for name in ("exp_lut", "sigmoid_lut", "init_divmod_rom")):
            continue
        init = re.findall(r"\.(INIT(?:_[0-9A-F]{2})?)\((\d+)'([bh])([0-9a-fA-FxXzZ]+)\)", parameters)
        if not init or any(re.search(r"[xXzZ]", literal) for _, _, _, literal in init):
            raise ValueError(f"missing/unknown mapped NPU ROM INIT: {instance}")
        mapped.append({"instance": instance, "primitive": primitive, "init_blocks": len(init),
                       "init_sha256": hashlib.sha256(repr(init).encode("ascii")).hexdigest()})
    if not references or not mapped:
        raise ValueError("NPU ROM source references or mapped primitives not found")
    return {"status": "PASS_STATIC_ONLY", "tables": tables, "references": references,
            "mapped_primitives": mapped, "upsample_exhaustive_arithmetic_entries": 4096,
            "limitation": "Known mapped INIT and frozen table paths/hashes; not mapped ROM connectivity/equivalence or board computation"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    candidate = args.candidate.resolve()
    netlist = candidate / "prj_tasks/syn_1/synthesize/d750_b044_lcd_touch_integration_syn.vm"
    text = netlist.read_text(encoding="utf-8-sig")
    modules = re.findall(r"(?ms)^module soc_boot_sram\s.*?^endmodule\b", text)
    if len(modules) != 1:
        raise ValueError("expected exactly one mapped Boot SRAM module")
    blocks = re.findall(r"(?s)\b(GTP_DRM\w+)\s*(?:/\*.*?\*/\s*)?#\((.*?)\)\s+(mem_[id]_\w+)\s*\(", modules[0])
    records = []
    images = {"i": {}, "d": {}}
    for kind, parameters, instance in blocks:
        init = dict(re.findall(r"\.(INIT_[0-9A-F]{2})\(([^()]*)\)", parameters))
        if len(init) != 128:
            raise ValueError(f"expected128 explicit INIT values: {instance}")
        values = []
        for key, literal in sorted(init.items()):
            match = re.fullmatch(r"288'b([01xXzZ]{288})", literal)
            if not match:
                raise ValueError(f"unsupported INIT literal: {instance}/{key}")
            values.append(match[1].lower())
        side, suffix = instance.split("_", 2)[1:]
        images[side][suffix] = values
        records.append({"instance": instance, "primitive": kind, "init_blocks": len(init),
                        "known_bits": sum(v.count("0")+v.count("1") for v in values),
                        "unknown_bits": sum(v.count("x")+v.count("z") for v in values),
                        "one_bits": sum(v.count("1") for v in values),
                        "init_sha256": hashlib.sha256("".join(values).encode("ascii")).hexdigest()})
    planes = {side: Counter(tuple(values) for values in image.values())
              for side, image in images.items()}
    counts = {side: sum(counter.values()) for side, counter in planes.items()}
    matched = (bool(counts["i"]) and bool(counts["d"]) and
               planes["i"].keys() == planes["d"].keys() and
               all(planes["i"][key]*counts["d"] == planes["d"][key]*counts["i"]
                   for key in planes["i"]))
    passed = matched and all(row["unknown_bits"] == 0 for row in records)
    npu_roms = audit_npu_roms(candidate, text)
    report = {"updated_at": datetime.now().astimezone().isoformat(), "passed": passed,
              "scope": "Static mapped DRM INIT audit only; not AXI functionality, complete CPU/SoC, timing, bitstream, or board qualification",
              "candidate": str(candidate), "netlist_sha256": sha(netlist),
              "boot_memh_sha256": sha(candidate / "input/project/snapshot/source/soc/boot_image.memh"),
              "id_init_plane_distributions_match": matched,
              "primitive_count_by_side": counts, "unique_init_planes": len(planes["i"]),
              "primitive_count": len(records), "primitives": records,
              "npu_roms": npu_roms,
              "limitation": "Synthesis replicates and renames planes; matching INIT distributions does not prove address/data connectivity or AXI coherence",
              "standalone_module_simulation": "UNSUPPORTED_AFTER_CROSS_BOUNDARY_OPTIMIZATION",
              "github_push_allowed": False}
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({k:v for k,v in report.items() if k not in ("primitives", "npu_roms")}, indent=2))
    print("NPU_ROM_STATIC_INIT_PASS tables=" + str(len(npu_roms["tables"])) +
          " mapped_primitives=" + str(len(npu_roms["mapped_primitives"])))
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
