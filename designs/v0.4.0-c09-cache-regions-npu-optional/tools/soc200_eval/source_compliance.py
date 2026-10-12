"""Read-only CoreMark source and score-qualification audit.

``audit_build`` accepts JSON paths or dictionaries. Relative paths are resolved
against their containing manifest (or ``base_dir`` for an in-memory manifest).
A local source manifest is an identity receipt, not independent upstream proof.
Canonical verification requires a local Git object at the declared upstream
commit; no network, compiler, firmware rewrite or simulation is invoked.

Preprocessing records use ``preprocessing``: {input_path: {path, sha256,
input_sha256, command_sha256, macros: {path, sha256}}}. They describe retained
compiler outputs, not inferred macro values. Formal board evidence is optional;
absent evidence and every simulation remain non-official.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import subprocess
from typing import Any


NOT_COLLECTED = "not_collected"
BENCHMARK_FILES = (
    "core_list_join.c", "core_matrix.c", "core_state.c", "core_util.c",
    "core_main.c", "coremark.h",
)
REQUIRED_PORT_FILES = ("core_portme.c", "core_portme.h")
CRC_FIELDS = ("seedcrc", "crclist", "crcmatrix", "crcstate", "crcfinal")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def _load(value: Any) -> tuple[dict, Path, dict]:
    if value is None:
        return {}, Path.cwd(), {"status": NOT_COLLECTED}
    if isinstance(value, dict):
        return value, Path(value.get("base_dir", Path.cwd())).resolve(), {
            "status": "provided_in_memory",
            "sha256": hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest(),
        }
    path = Path(value).resolve()
    data = json.loads(path.read_text(encoding="utf-8-sig"))
    if not isinstance(data, dict):
        raise ValueError(f"Manifest must contain an object: {path}")
    return data, path.parent, {"status": "collected", "path": str(path), "sha256": sha256(path)}


def _resolve(path: str, base: Path) -> Path:
    result = Path(path)
    return result.resolve() if result.is_absolute() else (base / result).resolve()


def _hash_record(path: Path, expected: Any = None) -> dict:
    record = {"path": str(path), "expected_sha256": expected or NOT_COLLECTED}
    if not path.is_file():
        return {**record, "actual_sha256": NOT_COLLECTED, "status": "missing"}
    actual = sha256(path)
    return {**record, "actual_sha256": actual,
            "status": "unverified" if not expected else "pass" if actual == expected else "fail"}


def _artifact(value: Any, base: Path) -> dict:
    if not isinstance(value, dict) or not value.get("path"):
        return {"status": NOT_COLLECTED}
    return _hash_record(_resolve(value["path"], base), value.get("sha256"))


def _aggregate(statuses: list[str]) -> str:
    if any(s in {"fail", "missing"} for s in statuses):
        return "fail"
    if not statuses or NOT_COLLECTED in statuses:
        return NOT_COLLECTED
    return "pass" if all(s == "pass" for s in statuses) else "unverified"


def _category(name: str) -> str:
    if name == "core_main.c":
        return "core_main"
    if name in BENCHMARK_FILES:
        return "algorithm"
    if name in REQUIRED_PORT_FILES or name == "ee_printf.c":
        return "port"
    if Path(name).suffix.lower() in {".s", ".asm"}:
        return "startup"
    if Path(name).suffix.lower() in {".ld", ".lds"}:
        return "linker"
    return "build_header"


def _canonical(manifest: dict, base: Path, upstream: dict) -> tuple[dict, dict]:
    """Verify SHA256 references using immutable local Git blobs, not booleans."""
    declared = manifest.get("files", {})
    repository = manifest.get("git_repository")
    reference = manifest.get("upstream", {})
    identity = {"status": "unverified", "upstream": reference or NOT_COLLECTED,
                "method": "local_git_commit_objects", "network_used": False}
    if not repository:
        identity["reason"] = "No independent local Git commit objects supplied."
        return identity, declared
    if (not reference.get("repo") or not re.fullmatch(r"[0-9a-f]{40}", reference.get("commit", ""))
            or reference != upstream):
        identity["reason"] = "Canonical upstream identity does not match the build pin."
        identity["status"] = "fail"
        return identity, declared
    repo = _resolve(repository, base)
    verified = {}
    receipts = []
    git_env = {**os.environ, "GIT_NO_LAZY_FETCH": "1", "GIT_NO_REPLACE_OBJECTS": "1",
               "GIT_TERMINAL_PROMPT": "0"}
    for name in dict.fromkeys((*BENCHMARK_FILES, *declared)):
        item = declared.get(name)
        expected = item.get("sha256") if isinstance(item, dict) else item
        git_path = item.get("git_path", name) if isinstance(item, dict) else name
        try:
            result = subprocess.run(
                ["git", "--no-replace-objects", "-c", "protocol.allow=never", "-C", str(repo),
                 "show", f"{reference['commit']}:{git_path}"],
                capture_output=True, check=False, timeout=30, env=git_env,
            )
            actual = hashlib.sha256(result.stdout).hexdigest() if result.returncode == 0 else NOT_COLLECTED
        except (OSError, subprocess.TimeoutExpired):
            actual = NOT_COLLECTED
        status = "pass" if expected and actual == expected else "fail"
        receipts.append({"file": name, "git_path": git_path, "expected_sha256": expected or NOT_COLLECTED,
                         "blob_sha256": actual, "status": status})
        verified[name] = {"sha256": expected or NOT_COLLECTED,
                          "independent_verification": status}
    identity.update(status=_aggregate([r["status"] for r in receipts]),
                    git_repository=str(repo), objects=receipts,
                    trust_boundary="Upstream repository/commit identity is the supplied frozen pin; Git blob bytes are independently checked locally.")
    return identity, verified


def _macros(command: list) -> dict:
    definitions = {}
    undefinitions = []
    actions = []
    index = 0
    while index < len(command):
        argument = command[index]
        if argument in {"-D", "-U"}:
            index += 1
            if index == len(command):
                break
            payload, action = command[index], argument
        elif argument.startswith(("-D", "-U")):
            action, payload = argument[:2], argument[2:]
        else:
            index += 1
            continue
        name, _, value = payload.partition("=")
        if action == "-D":
            definitions[name] = value if "=" in payload else "1"
        else:
            definitions.pop(name, None)
            undefinitions.append(name)
        actions.append({"action": action, "name": name, "value": value if action == "-D" else None})
        index += 1
    return {"status": "collected" if command else NOT_COLLECTED,
            "definitions": definitions, "undefinitions": undefinitions, "ordered_actions": actions,
            "scope": "command_line_only; includes and translation-unit directives are not inferred"}


def _preprocessing(build: dict, base: Path, inputs: list[dict], command: list) -> dict:
    records = build.get("preprocessing", {})
    command_hash = hashlib.sha256(json.dumps(command, separators=(",", ":")).encode()).hexdigest()
    normalized = {str(_resolve(k, base)): v for k, v in records.items()}
    output = []
    for item in inputs:
        if Path(item["path"]).suffix.lower() != ".c":
            continue
        evidence = normalized.get(item["path"])
        if not isinstance(evidence, dict):
            output.append({"input": item["path"], "status": NOT_COLLECTED,
                           "preprocessed": NOT_COLLECTED, "effective_macros": NOT_COLLECTED})
            continue
        preprocessed = _artifact(evidence, base)
        macros = _artifact(evidence.get("macros"), base)
        binding = (evidence.get("input_sha256") == item["actual_sha256"]
                   and evidence.get("command_sha256") == command_hash
                   and evidence.get("build_input_sha256") == build.get("input_sha256"))
        output.append({"input": item["path"], "preprocessed": preprocessed,
                       "effective_macros": macros, "input_and_command_bound": binding,
                       "status": _aggregate([preprocessed["status"], macros["status"], "pass" if binding else "fail"])})
    return {"status": _aggregate([r["status"] for r in output]),
            "command_sha256": command_hash, "translation_units": output}


def _command_inputs(command: list, base: Path, inputs: list[dict]) -> dict:
    pinned = {item["path"] for item in inputs}
    referenced = []
    index = 1
    while index < len(command):
        arg = command[index]
        path = None
        if arg in {"-T", "-include"} and index + 1 < len(command):
            index += 1
            path = command[index]
        elif arg.startswith("-T") and len(arg) > 2:
            path = arg[2:]
        elif not arg.startswith("-") and Path(arg).suffix.lower() in {".c", ".s", ".asm"}:
            path = arg
        if path:
            resolved = str(_resolve(path, base))
            referenced.append({"path": resolved, "status": "pass" if resolved in pinned else "fail"})
        index += 1
    return {"status": _aggregate([r["status"] for r in referenced]), "referenced_inputs": referenced}


def _firmware_artifacts(build: dict, base: Path, command: list) -> dict:
    elf = None
    if "-o" in command and command.index("-o") + 1 < len(command):
        elf = _resolve(command[command.index("-o") + 1], base)
    records = {}
    for kind, extension in (("elf", ".elf"), ("binary", ".bin"), ("memh", ".memh")):
        explicit = build.get("artifacts", {}).get(kind)
        if explicit:
            records[kind] = _artifact(explicit, base)
        elif elf and build.get(f"{kind}_sha256"):
            records[kind] = {**_hash_record(elf.with_suffix(extension), build[f"{kind}_sha256"]),
                             "path_inferred_from_elf_output": True}
        else:
            records[kind] = {"status": NOT_COLLECTED}
    return records


def _gate(passed: bool, reason: str, evidence: Any = NOT_COLLECTED) -> dict:
    return {"status": "pass" if passed else "fail", "reason": reason, "evidence": evidence}


def _finite_positive(value: Any) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and value > 0


def _qualification(build: dict, run: dict, run_base: Path, source: dict,
                   preprocessing: dict, timer_findings: dict, policy: dict,
                   firmware_artifacts: dict) -> dict:
    rules = policy.get("coremark", {})
    minimum = rules.get("minimum_duration_seconds")
    # The only accepted clock is explicitly measured on the DUT, never nominal
    # build frequency or host elapsed time. Missing kind is not presumed board.
    kind = run.get("kind", "simulation")
    cycles = run.get("cycles")
    clock = run.get("measured_clock_hz")
    elapsed = cycles / clock if _finite_positive(cycles) and _finite_positive(clock) else NOT_COLLECTED
    board = run.get("board", {})
    board_log = _artifact(board.get("run_artifact"), run_base)
    board_artifacts = {name: _artifact(board.get("artifacts", {}).get(name), run_base)
                       for name in ("rtl", "bitstream")}
    clock_receipt = _artifact(board.get("clock_measurement_artifact"), run_base)
    identities = board.get("identities", {})
    identity_fields = ("rtl_sha256", "bitstream_sha256", "firmware_sha256")
    bound = all(re.fullmatch(r"[0-9a-f]{64}", identities.get(k, "")) for k in identity_fields)
    bound = bound and identities.get("firmware_sha256") == build.get("binary_sha256")
    bound = bound and all(board_artifacts[k]["status"] == "pass"
                          and board_artifacts[k].get("actual_sha256") == identities.get(f"{k}_sha256")
                          for k in board_artifacts)
    timer = run.get("timer", {})
    timer_receipt = _artifact(timer.get("review_artifact"), run_base)
    preferred_width = policy.get("counters", {}).get("preferred_width_bits")
    wide_counter = (isinstance(preferred_width, int) and isinstance(timer.get("width_bits"), int)
                    and not isinstance(timer["width_bits"], bool) and timer["width_bits"] >= preferred_width)
    reviewed_overflow = (timer.get("overflow_safe") is True
                         and type(timer.get("width_bits")) is int and timer["width_bits"] > 0
                         and isinstance(timer.get("overflow_strategy"), str)
                         and bool(timer["overflow_strategy"].strip())
                         and timer_receipt["status"] == "pass")
    reviewed_narrow_counter = (reviewed_overflow and isinstance(timer.get("width_bits"), int)
                               and isinstance(preferred_width, int) and 0 < timer["width_bits"] < preferred_width)
    snapshot_ok = timer.get("rv32_split_read") is not True or timer.get("consistent_snapshot") is True
    timer_ok = ((wide_counter or reviewed_overflow) and snapshot_ok
                and reviewed_overflow
                and timer.get("seconds_conversion") == "fractional"
                and timer_receipt["status"] == "pass"
                and (timer_findings["low_word_only_detected"] is not True or reviewed_narrow_counter)
                and timer_findings["integer_seconds_division_detected"] is not True)
    seed_rules = rules.get("required_seed_sets", {})
    validation = run.get("validation_runs", {})
    seeds_ok = bool(seed_rules) and all(validation.get(k, {}).get("seeds") == v for k, v in seed_rules.items())
    crc_ok = bool(seed_rules)
    crc_receipts = {}
    for name in seed_rules:
        record = validation.get(name, {})
        actual, expected = record.get("crc", {}), record.get("expected_crc", {})
        receipt = _artifact(record.get("run_artifact"), run_base)
        expected_receipt = _artifact(record.get("expected_crc_artifact"), run_base)
        crc_receipts[name] = {"observed": receipt, "reference": expected_receipt}
        crc_ok = (crc_ok and receipt["status"] == "pass" and all(
            key in actual and key in expected and actual[key] == expected[key]
            and actual[key] not in (None, [], "", NOT_COLLECTED) for key in CRC_FIELDS)
            and expected_receipt["status"] == "pass"
            and record.get("expected_crc_source_commit") == build.get("upstream", {}).get("commit"))
    command = build.get("command", [])
    environment = run.get("environment", {})
    context_ok = (bool(command) and bool(build.get("compiler_sha256"))
                  and any(a.startswith("-march=") for a in command)
                  and isinstance(run.get("iterations"), int) and not isinstance(run.get("iterations"), bool)
                  and run["iterations"] > 0 and run["iterations"] == build.get("iterations")
                  and _finite_positive(run.get("retired"))
                  and all(environment.get(k) not in (None, "", NOT_COLLECTED)
                          for k in ("code_location", "data_location", "cache_state", "window_begin", "window_end")))
    gates = {
        "canonical_benchmark_source": _gate(source["canonical_benchmark"] == "pass", "Benchmark algorithm/main/header bytes must match independently pinned upstream objects."),
        "actual_build_inputs": _gate(source["build_inputs"] == "pass" and source["required_inputs"] == "pass", "Actual algorithm, port, startup and linker inputs must be present and hash-matched."),
        "command_inputs_pinned": _gate(source["command_inputs"] == "pass", "Source/startup/linker/forced-include argv inputs must occur in the actual hash manifest."),
        "actual_firmware_artifact": _gate(firmware_artifacts["binary"]["status"] == "pass", "Board firmware identity must refer to an existing hash-matched binary artifact."),
        "effective_macros_and_preprocessing": _gate(preprocessing["status"] == "pass", "Retain macro dumps and preprocessed translation units bound to actual inputs and argv."),
        "board_execution": _gate(kind == "board" and board_log["status"] == "pass" and bound, "A simulation flag or unbound result cannot substitute for RTL/bitstream/firmware-bound board execution.", {"run": board_log, "identities": identities, "artifacts": board_artifacts}),
        "minimum_dut_duration": _gate(_finite_positive(minimum) and isinstance(elapsed, (int, float)) and elapsed >= minimum and clock_receipt["status"] == "pass", "Duration is DUT cycles divided by measured DUT clock; retain clock measurement evidence and ignore host wall time.", {"elapsed_seconds": elapsed, "minimum_seconds": minimum if minimum is not None else NOT_COLLECTED, "clock_measurement": clock_receipt}),
        "reliable_long_timer": _gate(timer_ok, "Require a reviewed wide counter or explicit safe overflow strategy, consistent RV32 split reads and fractional seconds conversion.", timer_receipt),
        "prescribed_seeds": _gate(seeds_ok, "Performance and validation seeds must match policy; absent seeds are not collected.", {"required": seed_rules or NOT_COLLECTED, "observed": {k: v.get("seeds", NOT_COLLECTED) for k, v in validation.items()}}),
        "all_crc": _gate(crc_ok, "Each prescribed run requires every CRC, matching expected canonical values and a retained run artifact.", crc_receipts or NOT_COLLECTED),
        "build_storage_cache_window": _gate(context_ok, "Require compiler identity, ISA/argv, code/data locations, Cache state and measurement boundaries."),
    }
    official = all(gate["status"] == "pass" for gate in gates.values())
    # Deliberately ignore incoming official_valid_result, even from old runners.
    return {"official_valid_result": official, "classification": "formal_board" if official else "internal_research",
            "run_kind": kind, "elapsed_seconds": elapsed, "gates": gates,
            "blocking_gates": [name for name, gate in gates.items() if gate["status"] != "pass"],
            "incoming_official_claim": run.get("official_valid_result", NOT_COLLECTED),
            "host_elapsed_time_used": False}


def audit_build(build_manifest: Any, source_manifest: Any = None,
                canonical_manifest: Any = None, run_evidence: Any = None,
                policy: Any = None) -> dict:
    """Audit existing bytes and evidence without modifying a build or old proof.

    Hash receipts demonstrate byte identity, not that arbitrary supplied board
    logs or upstream pins are authentic. Those artifacts remain reviewable and
    are reported explicitly; callers must freeze their trusted inputs.
    """
    build, base, build_receipt = _load(build_manifest)
    local, local_base, local_receipt = _load(source_manifest)
    canonical, canonical_base, canonical_receipt = _load(canonical_manifest)
    run, run_base, run_receipt = _load(run_evidence)
    if policy is None:
        default = Path(__file__).with_name("policy.json")
        policy = default if default.is_file() else None
    rules, _, policy_receipt = _load(policy)
    inputs = []
    for name, expected in build.get("input_sha256", {}).items():
        record = _hash_record(_resolve(name, base), expected)
        record.update(name=Path(name).name, category=_category(Path(name).name))
        inputs.append(record)
    canonical_identity, canonical_files = _canonical(canonical, canonical_base, build.get("upstream", {}))
    local_files = local.get("files", {})
    local_manifest_files = []
    for name, expected in local_files.items():
        if isinstance(expected, dict):
            local_path = expected.get("path", name)
            expected_hash = expected.get("sha256")
        else:
            local_path, expected_hash = name, expected
        # In-memory manifests can describe the actual build inputs without
        # duplicating their base directory. On-disk manifests resolve locally.
        actual_input = next((r for r in inputs if r["name"] == name), None)
        path = Path(actual_input["path"]) if actual_input else _resolve(local_path, local_base)
        local_manifest_files.append({"name": name, **_hash_record(path, expected_hash)})
    sources = []
    for item in inputs:
        name = item["name"]
        declared_local = local_files.get(name)
        local_hash = declared_local.get("sha256") if isinstance(declared_local, dict) else declared_local
        declared_canonical = canonical_files.get(name)
        canonical_hash = declared_canonical.get("sha256") if isinstance(declared_canonical, dict) else declared_canonical
        normative_status = NOT_COLLECTED if not canonical_hash else "pass" if item["actual_sha256"] == canonical_hash else "fail"
        if canonical_hash and canonical_identity["status"] != "pass":
            normative_status = "unverified" if normative_status == "pass" else normative_status
        local_status = NOT_COLLECTED if not local_hash else "pass" if item["actual_sha256"] == local_hash else "fail"
        sources.append({**item, "local_reference_sha256": local_hash or NOT_COLLECTED,
                        "local_reference_status": local_status,
                        "normative_reference_sha256": canonical_hash or NOT_COLLECTED,
                        "normative_status": normative_status,
                        "declared_port_adaptation": local.get("local_changes", {}).get(name, NOT_COLLECTED)})
    by_name = {s["name"]: s for s in sources}
    required = [by_name.get(name, {}).get("status", NOT_COLLECTED) for name in (*BENCHMARK_FILES, *REQUIRED_PORT_FILES)]
    required += ["pass" if any(s["category"] == category and s["status"] == "pass" for s in sources) else NOT_COLLECTED for category in ("startup", "linker")]
    benchmark = _aggregate([by_name.get(name, {}).get("normative_status", NOT_COLLECTED) for name in BENCHMARK_FILES])
    if canonical_identity["status"] != "pass" and benchmark != "fail":
        benchmark = "unverified"
    source_status = {
        "build_inputs": _aggregate([s["status"] for s in sources]),
        "required_inputs": _aggregate(required),
        "local_pin": _aggregate([by_name.get(name, {}).get("local_reference_status", NOT_COLLECTED) for name in BENCHMARK_FILES]),
        "local_manifest_integrity": _aggregate([r["status"] for r in local_manifest_files]),
        "canonical_benchmark": benchmark,
        "note": "Source integrity is independent of CRC, disabled profiling hooks and official score qualification.",
    }
    command = build.get("command", [])
    if not isinstance(command, list) or not all(isinstance(v, str) for v in command):
        raise ValueError("build command must be an argv string array, not shell text")
    command_inputs = _command_inputs(command, base, inputs)
    source_status["command_inputs"] = command_inputs["status"]
    firmware_artifacts = _firmware_artifacts(build, base, command)
    preprocessing = _preprocessing(build, base, inputs, command)
    hooks = []
    port_text = ""
    for item in inputs:
        path = Path(item["path"])
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        if item["name"] in REQUIRED_PORT_FILES:
            port_text += text + "\n"
        if "COREMARK_PROFILE_MARKERS" in text:
            hooks.append({"path": str(path), "ifdef_present": bool(re.search(r"#\s*ifdef\s+COREMARK_PROFILE_MARKERS", text)),
                          "note": "-DCOREMARK_PROFILE_MARKERS=0 still satisfies #ifdef; only actual preprocessing proves effective removal."})
    low32 = bool(re.search(r"csrr[^\n]*\bmcycle\b", port_text) and not re.search(r"\bmcycleh\b", port_text)
                 and re.search(r"typedef\s+ee_u32\s+CORE_TICKS", port_text))
    timer_findings = {"status": "observed_source_pattern" if port_text else NOT_COLLECTED,
                      "low_word_only_detected": low32 if port_text else NOT_COLLECTED,
                      "integer_seconds_division_detected": bool(re.search(r"return\s+ticks\s*/\s*COREMARK_CLOCK_HZ", port_text)),
                      "scope": "Static source pattern; no claim of compiler-effective semantics without preprocessing."}
    qualification = _qualification(build, run, run_base, source_status, preprocessing, timer_findings, rules, firmware_artifacts)
    categories = {}
    for category in ("algorithm", "core_main", "port", "startup", "linker", "build_header"):
        members = [r for r in sources if r["category"] == category]
        categories[category] = {"status": _aggregate([r["status"] for r in members]),
                                "normative_status": _aggregate([r["normative_status"] for r in members]),
                                "files": [r["path"] for r in members] or NOT_COLLECTED}
    return {"schema_version": "1.0", "audit_kind": "read_only_existing_source_and_evidence",
            "manifests": {"build": build_receipt, "source": local_receipt, "canonical": canonical_receipt,
                          "run": run_receipt, "policy": policy_receipt},
            "declared_upstream": build.get("upstream", NOT_COLLECTED),
            "canonical_provenance": canonical_identity, "source_integrity": source_status,
            "sources": sources, "categories": categories, "command_input_binding": command_inputs,
            "local_manifest_files": local_manifest_files,
            "firmware_artifacts": firmware_artifacts,
            "missing_required_sources": [n for n in (*BENCHMARK_FILES, *REQUIRED_PORT_FILES) if n not in by_name],
            "macros": {"command_line": _macros(command), "effective": preprocessing["status"],
                       "profile_markers_build_field": build.get("profile_markers", NOT_COLLECTED),
                       "source_hooks": hooks, "preprocessing": preprocessing},
            "timing_source_findings": timer_findings,
            "qualification": qualification, "official_valid_result": qualification["official_valid_result"]}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-manifest", required=True)
    parser.add_argument("--source-manifest")
    parser.add_argument("--canonical-manifest")
    parser.add_argument("--run-evidence")
    parser.add_argument("--policy")
    parser.add_argument("--output")
    args = parser.parse_args()
    report = audit_build(args.build_manifest, args.source_manifest, args.canonical_manifest, args.run_evidence, args.policy)
    output = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if args.output:
        target = Path(args.output)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(output, encoding="utf-8")
    else:
        print(output, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
