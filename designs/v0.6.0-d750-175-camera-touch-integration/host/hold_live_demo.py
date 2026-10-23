"""Keep the qualified board/camera reserved and observable for user HDMI acceptance."""
import argparse
import hashlib
import json
import re
import subprocess
import sys
import time
from contextlib import ExitStack
from datetime import datetime
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--board-result", type=Path, required=True)
    parser.add_argument("--bitstream", type=Path, required=True)
    parser.add_argument("--camera-script", type=Path, required=True)
    parser.add_argument("--tools", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--bind-ip", default="169.254.188.46")
    parser.add_argument("--interface-mac", default="A4-0C-66-16-EE-E1")
    args = parser.parse_args()
    board = json.loads(args.board_result.read_text(encoding="utf-8-sig"))
    if (board.get("status") != "UART_BRINGUP_PASS_NOT_COMPLETE_SOC_ACCEPTANCE"
            or not board.get("done_bit_1") or not board.get("coremark_rounds")
            or board.get("tests", {}).get("npu_rtos_irq_golden", {}).get("status") != "PASS"
            or board.get("tests", {}).get("host_camera_with_npu_gui", {}).get("status")
            != "PASS_HOST_TRANSMISSION_AND_CPU_NPU_ONLY"
            or hashlib.sha256(args.bitstream.read_bytes()).hexdigest() != board.get("bit_sha256")):
        raise RuntimeError("A matching fresh qualified board/GUI/CoreMark/NPU result is required")
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=False)
    stop = args.output / "STOP"
    camera_status = args.output / "camera_status.json"
    status_path = args.output / "DEMO_STATUS.json"
    status = {"status": "STARTING", "github_push_allowed": False,
              "physical_hdmi_acceptance": "PENDING_USER_OBSERVATION", "user_approval": "PENDING",
              "bit_sha256": board["bit_sha256"], "gui_sha256": board["gui_firmware_sha256"],
              "qualification_result": str(args.board_result.resolve()), "shared_lock_held": False,
              "cpu_target_hz": board["target_cpu_hz"], "npu_golden_lines": 0,
              "physical_touch_events": 0, "heartbeat_samples": 0,
              "note": "Continues the qualified live image; no JTAG, Flash or SD writes"}
    sys.path.insert(0, str(args.tools.resolve()))
    import board_access_guard
    import serial
    camera = None
    started = time.monotonic()
    def save():
        status["updated_at"] = datetime.now().astimezone().isoformat()
        temporary = status_path.with_suffix(".tmp")
        temporary.write_text(json.dumps(status, indent=2) + "\n", encoding="utf-8")
        for attempt in range(8):
            try:
                temporary.replace(status_path)
                break
            except PermissionError:
                if attempt == 7:
                    raise
                time.sleep(.005 * (attempt + 1))
    def stop_camera():
        if camera is not None and camera.poll() is None:
            stop.touch(exist_ok=True)
            try:
                camera.wait(timeout=10)
            except subprocess.TimeoutExpired:
                subprocess.run(["taskkill", "/PID", str(camera.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15)
                camera.wait(timeout=10)
    try:
        with board_access_guard.exclusive(), ExitStack() as cleanup:
            status["shared_lock_held"] = True
            port = serial.Serial(port=None, baudrate=921600, timeout=.05, write_timeout=5)
            port.dtr, port.rts, port.port = False, False, board["uart_port"]
            with port, (args.output / "live.uart").open("wb") as uart, \
                    (args.output / "camera.log").open("wb") as camera_log:
                command = [sys.executable, "-u", str(args.camera_script.resolve()), "--camera", "0",
                           "--bind-ip", args.bind_ip, "--interface-mac", args.interface_mac,
                           "--target-ip", "169.254.82.2", "--status-json", str(camera_status),
                           "--stop-file", str(stop)]
                camera = subprocess.Popen(command, stdout=camera_log, stderr=subprocess.STDOUT,
                                          creationflags=subprocess.CREATE_NO_WINDOW)
                cleanup.callback(stop_camera)
                status["camera_pid"] = camera.pid
                pending = bytearray()
                last_update, last_npu, last_heartbeat = 0.0, started, started
                while not stop.exists():
                    block = port.read(port.in_waiting or 1)
                    if block:
                        uart.write(block)
                        uart.flush()
                        pending.extend(block)
                    while b"\n" in pending:
                        line, _, remainder = pending.partition(b"\n")
                        pending = bytearray(remainder)
                        text = line.decode("ascii", "replace")
                        if ("SOC_NPU_FAIL" in text or "FREERTOS_EXCEPTION" in text
                                or "GUI_DDR_ACCESS_FAIL" in text
                                or re.search(r"irq_faults=(?!00000000)[0-9a-f]{8}", text)):
                            raise RuntimeError("Live firmware failure: " + text)
                        if "SOC_NPU_RTOS_GOLDEN_PASS" in text:
                            status["npu_golden_lines"] += 1
                            last_npu = time.monotonic()
                        if "FREERTOS_STATUS" in text:
                            status["heartbeat_samples"] += 1
                            last_heartbeat = time.monotonic()
                        if "GT911_TOUCH X=" in text:
                            status["physical_touch_events"] += 1
                            status["last_touch"] = text
                    now = time.monotonic()
                    if camera.poll() is not None:
                        raise RuntimeError("Live camera process exited: " + str(camera.returncode))
                    if now - last_npu > 15 or now - last_heartbeat > 15:
                        raise RuntimeError("Live NPU or FreeRTOS heartbeat stalled")
                    if now - last_update >= 1:
                        if camera_status.exists():
                            current = json.loads(camera_status.read_text(encoding="utf-8"))
                            status["camera"] = current
                            if current.get("status") == "FAIL":
                                raise RuntimeError("Camera reported a failure")
                            if time.time() - current.get("last_frame_unix", time.time()) > 10:
                                raise RuntimeError("Live camera frames stalled")
                            if (current.get("frames_captured", 0) >= 30 and status["npu_golden_lines"] >= 3
                                    and status["heartbeat_samples"] >= 3):
                                status["status"] = "READY_FOR_USER_VIEW_NOT_ACCEPTED"
                        status["elapsed_s"] = now - started
                        save()
                        last_update = now
                status["status"] = "STOPPED_BY_LOCAL_STOP_FILE"
    except Exception as exc:
        status.update(status="FAIL", error=repr(exc))
        raise
    finally:
        stop_camera()
        status["shared_lock_held"] = False
        save()


if __name__ == "__main__":
    main()
