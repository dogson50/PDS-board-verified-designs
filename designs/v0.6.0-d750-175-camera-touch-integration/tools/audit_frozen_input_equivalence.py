#!/usr/bin/env python3
"""Prove RTL identity before reusing subsystem evidence for a constraint-only run."""
import argparse
import hashlib
import json
from datetime import datetime
from pathlib import Path


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def checked_manifest(candidate):
    path = candidate / "INPUT_MANIFEST.json"
    manifest = json.loads(path.read_text(encoding="utf-8-sig"))
    for name, record in manifest["files"].items():
        if sha(candidate / "input/project" / name) != record["staged_sha256"]:
            raise ValueError(f"frozen input changed: {candidate}/{name}")
    return manifest


def normalized(path, candidate):
    return path.read_bytes().replace(candidate.as_posix().encode(), b"@CANDIDATE@")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--reference-sim", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    reference, candidate = args.reference.resolve(), args.candidate.resolve()
    left, right = checked_manifest(reference), checked_manifest(candidate)
    if left["files"].keys() != right["files"].keys():
        raise ValueError("different input file sets")
    for key in ("cpu_hz", "npu_hz", "enable_npu", "scratchpad_banks", "scratchpad_depth",
                "r0_diagnostic_return", "cpu_cache_changed"):
        if left[key] != right[key]:
            raise ValueError(f"different configuration: {key}")
    changed = [name for name in left["files"] if normalized(reference / "input/project" / name, reference)
               != normalized(candidate / "input/project" / name, candidate)]
    if any(Path(name).suffix.lower() not in (".fdc", ".scf") for name in changed):
        raise ValueError(f"nonconstraint inputs differ: {changed}")
    if normalized(reference / "synth.tcl", reference) != normalized(candidate / "synth.tcl", candidate):
        raise ValueError("synthesis source selection or options differ")
    sim = json.loads(args.reference_sim.read_text(encoding="utf-8-sig"))
    if sim.get("input_manifest_sha256") != sha(reference / "INPUT_MANIFEST.json") or not sim.get("passed"):
        raise ValueError("reference simulation is unsuccessful or does not match reference inputs")
    report = {
        "updated_at": datetime.now().astimezone().isoformat(), "status": "PASS_RTL_EQUIVALENT",
        "reference": str(reference), "candidate": str(candidate),
        "reference_manifest_sha256": sha(reference / "INPUT_MANIFEST.json"),
        "candidate_manifest_sha256": sha(candidate / "INPUT_MANIFEST.json"),
        "reference_sim": str(args.reference_sim.resolve()), "reference_sim_sha256": sha(args.reference_sim),
        "checked_files": len(left["files"]), "changed_constraints": changed,
        "scope": "Exact frozen RTL/IP/memory data and synthesis recipe identity after candidate-path normalization; referenced RTL subsystem tests only. New physical implementation, timing coverage and board tests remain required.",
        "github_push_allowed": False,
    }
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
