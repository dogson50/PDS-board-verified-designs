"""Remote Windows: one shared lock for qualified volatile JTAG and UART checks."""
import argparse
import hashlib
import json
import math
import re
import socket
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def read_until(port, marker, seconds, path):
    data = bytearray()
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        data.extend(port.read(port.in_waiting or 1))
        if marker in data or b"SOC_BRINGUP_FAIL" in data or b"SOC_BRINGUP_TRAP" in data:
            break
    path.write_bytes(data)
    require(b"SOC_BRINGUP_FAIL" not in data and b"SOC_BRINGUP_TRAP" not in data,
            "Firmware reported a failure/trap; inspect " + str(path))
    require(marker in data, "UART timeout waiting for " + repr(marker))
    return bytes(data)


def config_server_ready():
    try:
        with socket.create_connection(("127.0.0.1", 65420), timeout=.5):
            return True
    except OSError:
        return False


def volatile_program(bitstream, pds_bin, output, result):
    for name in ("cdt_cfg_shell.exe", "cdt_js.exe"):
        require((pds_bin / name).is_file(), "Missing PDS configuration tool: " + name)
    path = bitstream.resolve().as_posix()
    require(not any(character in path for character in "{}\r\n"), "Invalid Tcl bitstream path")
    server = None
    try:
        if not config_server_ready():
            with (output / "server_stdout.log").open("wb") as stdout, \
                    (output / "server_stderr.log").open("wb") as stderr:
                server = subprocess.Popen(
                    [str(pds_bin / "cdt_js.exe"), "-port", "65420", "-work_dir", str(output)],
                    stdout=stdout, stderr=stderr, creationflags=subprocess.CREATE_NO_WINDOW)
            result["config_server_started_pid"] = server.pid
            deadline = time.monotonic() + 10
            while not config_server_ready() and time.monotonic() < deadline:
                require(server.poll() is None, "Configuration server exited")
                time.sleep(.1)
            require(config_server_ready(), "Configuration service unavailable")

        def configure(name, body):
            marker = "V06_" + name.upper() + "_DONE"
            tcl = output / (name + ".tcl")
            tcl.write_text("set rc [catch {\n" + body + "\n} err]\n"
                           "catch {cfg_disconnect}\n"
                           "if {$rc != 0} {puts stderr $err;exit 1}\n"
                           "puts " + marker + "\nflush stdout\nflush stderr\nexit 0\n", encoding="utf-8")
            log_path = output / (name + ".log")
            # Keep partial configuration output even if the vendor shell hangs on exit.
            with log_path.open("wb") as stream:
                command = subprocess.run(
                    [str(pds_bin / "cdt_cfg_shell.exe"), "-file", str(tcl), "-work_dir", str(output)],
                    stdin=subprocess.DEVNULL, stdout=stream, stderr=subprocess.STDOUT,
                    timeout=120, creationflags=subprocess.CREATE_NO_WINDOW)
            raw = log_path.read_bytes()
            log = raw.decode("utf-8", "replace")
            require(command.returncode == 0 and marker in log, "JTAG " + name + " failed")
            return log

        scan = configure("scan", "cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain")
        devices = re.findall(r"(?m)^(PG[A-Z0-9]+)\s*$", scan)
        result["scanned_pango_devices"] = devices
        require(devices == ["PG2L200H"], "Unexpected JTAG chain; no programming started")
        log = configure("program", "cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\n"
                        "cfg_assign_file -file {" + path + "} -device_index 0\n"
                        "cfg_reset_fpga -device_index 0\ncfg_program -device_index 0")
        result["program_command_completed"] = True
        post_scan = configure("post_program_scan",
                              "cfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain")
        result["done_bit_1"] = bool(re.search(
            r"(?:The done bit is|configure situation \(done bit\):)\s*1\b", post_scan, re.I))
        require(result["done_bit_1"], "JTAG DONE was not asserted")
        result["board_programmed"] = True
    finally:
        if server is not None:
            server.terminate()
            try:
                server.wait(timeout=10)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait(timeout=5)


def measure_clock(port, output, target_hz):
    samples, bounds = [], []
    sample_count = max(4, math.ceil(0x100000000 / (target_hz * 10)) + 1)
    for index in range(sample_count):
        if index:
            time.sleep(10)
        port.reset_input_buffer()
        before = time.perf_counter_ns()
        port.write(b"S")
        raw = read_until(port, b"\r\n", 5, output / f"clock_{index}.uart")
        after = time.perf_counter_ns()
        match = re.search(rb"CLK_SAMPLE sequence=([0-9a-f]{8}) cycles=([0-9a-f]{16})\r\n", raw)
        require(match is not None, "Invalid clock response")
        require(int(match[1], 16) == index + 1, "Clock sample sequence mismatch")
        samples.append({"sequence": index + 1, "cycles": int(match[2], 16),
                        "before_ns": before, "after_ns": after})
        if index:
            previous = samples[-2]
            delta = samples[-1]["cycles"] - previous["cycles"]
            require(before > previous["after_ns"] and delta > 0, "Nonmonotonic clock sample")
            bounds.append({"min_hz": delta * 1e9 / (after - previous["before_ns"]),
                           "max_hz": delta * 1e9 / (before - previous["after_ns"]),
                           "delta_cycles": delta})
    low = max(item["min_hz"] for item in bounds)
    high = min(item["max_hz"] for item in bounds)
    require(0 < low <= high and (high - low) / low < .005, "Clock uncertainty exceeds 0.5%")
    require(target_hz * .99 < low and high < target_hz * 1.01, "Measured clock differs from target")
    span = samples[-1]["cycles"] - samples[0]["cycles"]
    require(span > 0xffffffff, "Measurement did not exercise the 64-bit cycle counter")
    return {"status": "PASS", "min_hz": low, "max_hz": high, "mid_hz": (low + high) / 2,
            "counter_span": span, "samples": samples, "bounds": bounds,
            "independent_timebase": "Windows QPC; UART/OS round-trip uncertainty included"}


def capture_uart(port, path, seconds, marker=None):
    data = bytearray()
    marker_bytes = marker.encode("ascii") if isinstance(marker, str) else marker
    deadline = time.monotonic() + seconds
    with path.open("wb") as stream:
        while time.monotonic() < deadline:
            block = port.read(port.in_waiting or 1)
            if block:
                stream.write(block)
                stream.flush()
                data.extend(block)
            if marker_bytes and marker_bytes in data:
                break
    return data.decode("ascii", "replace")


def check_services(text):
    ticks = [int(value, 16) for value in re.findall(r"FREERTOS_STATUS tick=([0-9a-fA-F]{8})", text)]
    faults = [int(value, 16) for value in re.findall(r"irq_faults=([0-9a-fA-F]{8})", text)]
    require(len(ticks) >= 3 and all(a < b for a, b in zip(ticks, ticks[1:])),
            "FreeRTOS heartbeat did not advance")
    require(faults and max(faults) == 0 and "FREERTOS_EXCEPTION" not in text and "SOC_NPU_FAIL" not in text
            and "GUI_DDR_ACCESS_FAIL" not in text, "GUI IRQ/exception/DDR failure")
    return {"ticks": ticks, "irq_faults": faults,
            "physical_touch_coordinate_events": len(re.findall(r"GT911_TOUCH X=", text))}


def run_gui(port, image, output, result, uart_download, rounds):
    result["gui_download"] = uart_download.download_image(port, image, chunk=256)
    print("V06_GUI_DDR_DOWNLOAD_DONE", flush=True)
    text = capture_uart(port, output / "gui_services.uart", 20)
    required = ("APP_DDR_LOAD_OK CRC_OK entry=84300000", "FREERTOS_BOOT",
                "FREERTOS_SCHEDULER_START", "LCD_SERVICE_READY", "GUI_DDR_SB_SH_SW_PASS",
                "GT911_ID=00000039 00000031 00000031 00000000", "CM_OS_SERVICE_READY",
                "SOC_NPU_RTOS_GOLDEN_PASS")
    missing = [marker for marker in required if marker not in text]
    result["gui_missing_markers"] = missing
    require(not missing, "GUI startup missing markers: " + repr(missing))
    result["tests"]["gui_services"] = {"status": "PASS", **check_services(text),
        "scope": "DDR application CRC, RTOS, LCD/GT911 initialization and MMIO; visual/touch acceptance pending"}
    result["tests"]["npu_rtos_irq_golden"] = {"status": "PASS",
        "jobs": re.findall(r"SOC_NPU_RTOS_GOLDEN_PASS jobs=([0-9a-f]+) irq_count=([0-9a-f]+)", text),
        "scope": "Actual periodic native INT8 DDR DMA Golden and IRQ service in FreeRTOS"}
    print("V06_GUI_SERVICES_PASS", flush=True)
    for index in range(rounds):
        port.reset_input_buffer()
        port.write(b"c")
        port.flush()
        text = capture_uart(port, output / f"coremark_{index + 1}.uart", 150, "CM_OS_REPORT_END")
        require("CM_OS_BOTH_PASS" in text and "CM_OS_FAILED" not in text and "SOC_NPU_FAIL" not in text,
                "CoreMark/NPU concurrent failure")
        profile = re.search(r"CM_OS_PROFILE [^\r\n]*cpu_hz=([0-9a-fA-F]+)", text)
        require(profile is not None and int(profile[1], 16) == result["target_cpu_hz"],
                "CoreMark profile frequency differs from implemented CPU")
        runs = []
        for line in re.findall(r"CM_OS_RESULT [^\r\n]+", text):
            fields = dict(re.findall(r"(\w+)=([\w]+)", line))
            mode = fields.pop("mode")
            values = {name: int(value, 16) for name, value in fields.items()}
            require(values["valid"] == 1 and values["ms"] >= 10000 and values["cycles"] > 0,
                    "CoreMark CRC, duration or cycles failed")
            require(values["irq_enabled_ok"] == 1 and values["timed_windows"] > 0
                    and values["timed_ticks"] >= values["ms"], "CoreMark interrupt/tick liveness failed")
            per_mhz = values["iterations"] * 1e6 / values["cycles"]
            measured_hz = result["tests"]["cpu_clock"]["mid_hz"]
            runs.append({"mode": mode, **values, "coremark_per_mhz_from_cycles": per_mhz,
                         "coremark_per_s_using_measured_clock": per_mhz * measured_hz / 1e6})
        require(len(runs) == 2 and {run["mode"] for run in runs} == {"performance", "validation"},
                "Missing or duplicate CoreMark modes")
        result.setdefault("coremark_rounds", []).append({"round": index + 1, "results": runs})
        print("V06_COREMARK_BOTH_PASS round=" + str(index + 1), flush=True)
    text = capture_uart(port, output / "gui_after_coremark.uart", 8)
    result["tests"]["gui_after_coremark"] = {"status": "PASS", **check_services(text)}
    result["coremark"] = "PASS_DUAL_MODE_WITH_GUI_NOT_COMPLETE_SOC_ACCEPTANCE"


def run_camera(port, args, result):
    status_path = args.output / "camera_status.json"
    command = [sys.executable, "-u", str(args.camera_script.resolve()), "--camera", "0",
               "--bind-ip", args.bind_ip, "--interface-mac", args.interface_mac,
               "--target-ip", "169.254.82.2", "--duration", str(args.camera_seconds),
               "--status-json", str(status_path)]
    with (args.output / "camera.log").open("wb") as stream:
        camera = subprocess.Popen(command, stdout=stream, stderr=subprocess.STDOUT,
                                  creationflags=subprocess.CREATE_NO_WINDOW)
        result["camera_pid"] = camera.pid
        print("V06_CAMERA_AND_NPU_CONCURRENT_STARTED", flush=True)
        deadline = time.monotonic() + args.camera_seconds + 45
        data = bytearray()
        try:
            with (args.output / "video_concurrent.uart").open("wb") as uart:
                while camera.poll() is None and time.monotonic() < deadline:
                    block = port.read(port.in_waiting or 1)
                    if block:
                        uart.write(block)
                        uart.flush()
                        data.extend(block)
                require(camera.poll() is not None, "Camera process exceeded its capture deadline")
                require(camera.returncode == 0, "Camera/sender process failed; inspect camera.log")
        finally:
            if camera.poll() is None:
                subprocess.run(["taskkill", "/PID", str(camera.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15)
                camera.wait(timeout=10)
    camera_status = json.loads(status_path.read_text(encoding="utf-8"))
    require(camera_status.get("status") == "PASS" and not camera_status.get("errors")
            and camera_status.get("frames_captured", 0) >= 30, "Real camera transmission did not complete")
    text = data.decode("ascii", "replace")
    require(text.count("SOC_NPU_RTOS_GOLDEN_PASS") >= 3, "Insufficient NPU Golden jobs during video")
    result["tests"]["host_camera_with_npu_gui"] = {
        "status": "PASS_HOST_TRANSMISSION_AND_CPU_NPU_ONLY", **check_services(text),
        "camera_frames": camera_status["frames_captured"], "capture_fps": camera_status["capture_fps"],
        "frames_with_face": camera_status["frames_with_face"],
        "npu_golden_jobs_observed": text.count("SOC_NPU_RTOS_GOLDEN_PASS"),
        "physical_hdmi": "PENDING_USER_OBSERVATION", "r0_network_return": "DISABLED"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("loader", type=Path, help="packaged image starting at address 0")
    parser.add_argument("--selected-build", type=Path, required=True)
    parser.add_argument("--bitstream", type=Path, required=True, help="qualified SRAM-only .sbit")
    parser.add_argument("--pds-bin", type=Path, default=Path("D:/pango/PDS_2025.2-ads/bin"))
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--tools", type=Path,
                        default=Path(__file__).resolve().parents[2] / "v0.5.0-d750-lcd-touch-freertos-o3/tools")
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("--gui-firmware", type=Path)
    parser.add_argument("--gui-regression", type=Path,
                        help="GUI RTL result already bound in selected_build qualification_evidence")
    parser.add_argument("--bench-rounds", type=int, default=1)
    parser.add_argument("--camera-script", type=Path)
    parser.add_argument("--camera-seconds", type=float, default=90)
    parser.add_argument("--bind-ip", default="169.254.188.46")
    parser.add_argument("--interface-mac", default="A4-0C-66-16-EE-E1")
    args = parser.parse_args()
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=False)
    result = {"updated_at": datetime.now().astimezone().isoformat(), "status": "PENDING",
              "volatile_only": True, "flash_written": False, "sd_modified": False,
              "github_push_allowed": False, "user_field_acceptance": "PENDING",
              "coremark": "PENDING", "camera_hdmi": "PENDING", "lcd_touch": "PENDING",
              "shared_lock_acquired": False, "shared_lock_released": False,
              "board_programmed": False, "done_bit_1": False, "tests": {}}
    try:
        build = json.loads(args.selected_build.read_text(encoding="utf-8-sig"))
        require(build.get("timing_status") == "PASS" and build.get("rtl_sim_status") == "PASS",
                "Matching complete timing and RTL verification must pass before board testing")
        require(build.get("timing_coverage_status") == "PASS",
                "Clock/CDC/IO coverage must be reviewed before board testing")
        require(build.get("enable_npu") == 1, "Qualified build must contain the enabled NPU")
        bit_hash = build.get("sha256", "")
        require(re.fullmatch(r"[0-9a-f]{64}", bit_hash) is not None, "Missing bitstream SHA256")
        require(args.bitstream.suffix.lower() == ".sbit", "Only volatile SRAM bitstreams are accepted")
        require(hashlib.sha256(args.bitstream.read_bytes()).hexdigest() == bit_hash,
                "Qualified bitstream SHA256 mismatch")
        image_meta = json.loads(args.loader.with_name("LOADER_IMAGE.json").read_text(encoding="utf-8-sig"))
        image = args.loader.read_bytes()
        require(image_meta.get("load_address") == 0 and image_meta.get("cpu_entry") == "0x2000"
                and image_meta.get("prefix_bytes") == 0x2000, "Unexpected SRAM image mapping")
        require(0x2000 < len(image) <= 0xf000 and image[:0x2000] == bytes(0x2000),
                "Invalid SRAM image bounds or speculative-fetch prefix")
        image_hash = hashlib.sha256(image).hexdigest()
        require(image_meta.get("loader_image_sha256") == image_hash, "Loader image SHA256 mismatch")
        require(build.get("loader_sha256") == image_hash, "Firmware is not the qualified build's test image")
        target_hz = int(build["cpu_hz"])
        require(target_hz in (125_000_000, 150_000_000),
                "This runner supports only the frozen SoC125/150 configurations")
        result.update(bit_sha256=bit_hash, loader_sha256=image_hash, target_cpu_hz=target_hz,
                      selected_build=str(args.selected_build.resolve()))
        sys.path.insert(0, str(args.tools.resolve()))
        import board_access_guard
        import uart_download
        import package_firmware
        import serial
        from serial.tools import list_ports

        gui_image = None
        if args.camera_script:
            require(args.gui_firmware is not None and args.camera_script.is_file()
                    and args.camera_seconds >= 30, "Video concurrent test needs a GUI and at least30 seconds")
        require(bool(args.gui_firmware) == bool(args.gui_regression),
                "GUI firmware and matching regression must be supplied together")
        if args.gui_firmware:
            require(args.bench_rounds >= 1, "GUI qualification requires at least one CoreMark round")
            regression_bytes = args.gui_regression.read_bytes()
            regression = json.loads(regression_bytes.decode("utf-8-sig"))
            require(regression.get("input_manifest_sha256") == build.get("manifest_sha256"),
                    "GUI regression used different RTL inputs")
            gui_image = args.gui_firmware.read_bytes()
            gui_hash = hashlib.sha256(gui_image).hexdigest()
            require(regression.get("passed") is True and regression.get("cpu_nominal_hz") == target_hz
                    and regression.get("ddr_gui_bundle_sha256") == gui_hash,
                    "GUI firmware does not match the qualified RTL regression")
            package_firmware.parse_bundle(gui_image)
            result["gui_firmware_sha256"] = gui_hash
            result["gui_regression_sha256"] = hashlib.sha256(regression_bytes).hexdigest()

        ports = [port for port in list_ports.comports()
                 if port.vid == 0x10c4 and port.pid == 0xea60 and port.serial_number == "0001"]
        require(len(ports) == 1, "Expected unique board CP210x UART")
        with board_access_guard.exclusive():
            result["shared_lock_acquired"] = True
            port = serial.Serial(port=None, baudrate=921600, timeout=.02, write_timeout=5)
            port.dtr, port.rts, port.port = False, False, ports[0].device
            with port:
                result["uart_port"] = port.port
                print("V06_BOARD_LOCK_AND_UART_ACQUIRED", flush=True)
                require(hashlib.sha256(args.bitstream.read_bytes()).hexdigest() == bit_hash,
                        "Bitstream changed before acquiring the shared lock")
                volatile_program(args.bitstream, args.pds_bin, args.output, result)
                deadline = time.monotonic() + 2
                boot_capture = bytearray()
                while time.monotonic() < deadline:
                    boot_capture.extend(port.read(port.in_waiting or 1))
                (args.output / "jtag_boot.uart").write_bytes(boot_capture)
                print("V06_VOLATILE_PROGRAM_DONE_1", flush=True)
                # Address zero and 256-byte packets match the real-UART RTL regression.
                uart_download.download_image(port, image, address=0, chunk=256, run=True)
                result["tests"]["sram_loader"] = {"status": "PASS", "bytes": len(image), "address": 0}
                boot = read_until(port, b"CLK_PROBE_READY\r\n", args.timeout, args.output / "bringup.uart")
                require(b"DDR_CACHED_RW_PASS" in boot and b"uncached_address=90020000" in boot,
                        "DDR coverage requires both cached access and the uncached physical memory stress window")
                for name, marker in (("ddr_stress", b"DDR_STRESS_PASS"),
                                     ("npu_arithmetic", b"NPU_ARITHMETIC_GOLDEN_PASS"),
                                     ("npu_raw_gemm", b"NPU_RAW_GEMM_GOLDEN_PASS"),
                                     ("npu_native_dma_irq_pending", b"NPU_GOLDEN_PASS")):
                    require(marker in boot, "Missing test marker " + repr(marker))
                    result["tests"][name] = {"status": "PASS", "evidence": "bringup.uart"}
                result["tests"]["cpu_clock"] = measure_clock(port, args.output, target_hz)
                if gui_image is not None:
                    run_gui(port, gui_image, args.output, result, uart_download, args.bench_rounds)
                if args.camera_script:
                    run_camera(port, args, result)
        result["shared_lock_released"] = True
        result["status"] = "UART_BRINGUP_PASS_NOT_COMPLETE_SOC_ACCEPTANCE"
    except Exception as exc:
        result["status"] = "FAIL_OR_RESOURCE_BUSY"
        result["error"] = type(exc).__name__ + ": " + str(exc)
    finally:
        if result["shared_lock_acquired"]:
            result["shared_lock_released"] = True
        (args.output / "RESULT.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(result, indent=2))
    return 0 if result["status"] == "UART_BRINGUP_PASS_NOT_COMPLETE_SOC_ACCEPTANCE" else 1


if __name__ == "__main__":
    raise SystemExit(main())
