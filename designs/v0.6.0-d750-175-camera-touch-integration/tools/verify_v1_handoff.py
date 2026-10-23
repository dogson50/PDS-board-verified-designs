"""Check the frozen V1 handoff without importing camera/serial or touching hardware."""
import argparse
import hashlib
import json
import subprocess
import sys
from datetime import datetime
from pathlib import Path


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify(git_ref=None):
    design = Path(__file__).resolve().parents[1]
    root = design.parents[1]
    evidence = design / "evidence/soc125_hdmi180_20261023"
    artifacts = design / "artifacts/soc125_field_accepted_20261023"
    accepted = read_json(artifacts / "ACCEPTED_MANIFEST.json")
    count = 0
    for name, expected in accepted["artifacts"].items():
        path = artifacts / name
        if path.stat().st_size != expected["bytes"] or sha(path) != expected["sha256"]:
            raise ValueError("Accepted artifact changed: " + name)
    manifest = evidence / "INPUT_MANIFEST.json"
    if sha(manifest) != accepted["input_manifest_sha256"]:
        raise ValueError("Input manifest changed")
    tracked = set(subprocess.check_output(
        ["git", "-C", str(root), "ls-files", "-z"]).decode("utf-8").split("\0"))
    git_expected = {}
    for name, expected in read_json(manifest)["files"].items():
        path = design / "project" / name
        if sha(path) != expected["source_sha256"]:
            raise ValueError("Accepted source changed: " + name)
        if path.relative_to(root).as_posix() not in tracked:
            raise ValueError("Untracked accepted input: " + name)
        count += 1
        git_expected[path.relative_to(root).as_posix()] = expected["source_sha256"]
    for name, expected in accepted["artifacts"].items():
        git_expected[(artifacts / name).relative_to(root).as_posix()] = expected["sha256"]
    git_expected[manifest.relative_to(root).as_posix()] = accepted["input_manifest_sha256"]
    if git_ref:
        requests = "".join(git_ref + ":" + name + "\n" for name in git_expected)
        process = subprocess.run(["git", "-C", str(root), "cat-file", "--batch"],
                                 input=requests.encode("utf-8"), stdout=subprocess.PIPE, check=True)
        data, offset = process.stdout, 0
        for name, expected in git_expected.items():
            end = data.index(b"\n", offset)
            header = data[offset:end].split()
            if len(header) != 3 or header[1] != b"blob":
                raise ValueError("Missing Git blob: " + name)
            size = int(header[2])
            blob = data[end + 1:end + 1 + size]
            if hashlib.sha256(blob).hexdigest() != expected:
                raise ValueError("Git archive bytes differ from accepted input: " + name)
            offset = end + 2 + size
    build = read_json(artifacts / "selected_build.json")
    loader = artifacts / "loader.bin"
    meta = read_json(artifacts / "LOADER_IMAGE.json")
    if (meta["load_address"] != 0 or meta["cpu_entry"] != "0x2000"
            or meta["prefix_bytes"] != 8192 or loader.read_bytes()[:8192] != bytes(8192)
            or meta["loader_image_sha256"] != sha(loader)
            or build["loader_sha256"] != sha(loader)):
        raise ValueError("Loader mapping/hash mismatch")
    regression = evidence / "sim-gui-config-r4/RESULT.json"
    gui = artifacts / "gui125_r4.bin"
    reg = read_json(regression)
    if (not reg["passed"] or reg["cpu_nominal_hz"] != build["cpu_hz"]
            or reg["input_manifest_sha256"] != sha(manifest)
            or reg["ddr_gui_bundle_sha256"] != sha(gui)):
        raise ValueError("GUI regression mismatch")
    dependencies = [
        "designs/v0.5.0-d750-lcd-touch-freertos-o3/tools/board_access_guard.py",
        "designs/v0.5.0-d750-lcd-touch-freertos-o3/tools/uart_download.py",
        "designs/v0.5.0-d750-lcd-touch-freertos-o3/tools/package_firmware.py",
        "designs/v0.2.0-r0-ethernet-camera-720p/tools/native_winsock_wirepaced_v2_sender.exe",
        "designs/v0.2.0-r0-ethernet-camera-720p/tools/pc_camera_native_winsock.py",
        "designs/v0.2.0-r0-ethernet-camera-720p/tools/pc_video_sender_a092.py",
    ]
    for name in dependencies:
        if name not in tracked or not (root / name).is_file():
            raise ValueError("Missing tracked runtime dependency: " + name)
    sys.path.insert(0, str(root / "designs/v0.5.0-d750-lcd-touch-freertos-o3/tools"))
    import package_firmware
    _, address, application = package_firmware.parse_bundle(gui.read_bytes())
    model_dir = design / "host/models"
    model = read_json(model_dir / "MODEL.json")
    if sha(model_dir / model["file"]) != model["sha256"]:
        raise ValueError("YuNet model checksum mismatch")
    if build["sha256"] != accepted["artifacts"]["d750_b044_lcd_touch_integration.sbit"]["sha256"]:
        raise ValueError("Selected build/bitstream mismatch")
    return dict(status="PASS", recorded_at=datetime.now().astimezone().isoformat(),
                scope="Handoff hashes,526 tracked inputs,metadata,GUI bundle CRC and runtime dependencies; no hardware test",
                source_inputs=count, bit_sha256=build["sha256"], gui_sha256=sha(gui),
                gui_regression_sha256=sha(regression), app_address=hex(address), app_bytes=len(application),
                git_ref_checked=git_ref, git_blobs_checked=len(git_expected) if git_ref else 0,
                hardware_accessed=False, design_binaries_modified=False)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--git-ref", help="Also check exact accepted bytes in a committed Git tree")
    args = parser.parse_args()
    try:
        result = verify(args.git_ref)
    except Exception as exc:
        result = dict(status="FAIL", error=repr(exc), hardware_accessed=False)
    text = json.dumps(result, indent=2) + "\n"
    if args.output:
        args.output.write_text(text, encoding="utf-8")
    print(text)
    sys.exit(0 if result["status"] == "PASS" else 1)
