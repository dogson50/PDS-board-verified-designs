"""Run in Ubuntu-A: production SD writer/W2 AXI/DDR/R2 CRC closure, not SD-card qualification."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import time


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--payload", type=Path, default=Path("/mnt/a/PDS-D750-c10-payload-staging-20261029/C10_GRAPH74_FEATURE.BIN"))
    args = parser.parse_args()
    repo = Path(__file__).resolve().parents[1]
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    project = repo / "designs/v0.6.0-d750-175-camera-touch-integration/project"
    ddr = project / "imports/b044/ddr"
    sources = [ddr / name for name in ("DMA4DDR_ctrl_v1.v", "uiFDMA.v", "WFIFOdma_v1.v",
               "RFIFOdma_v1.v", "sfifo.v", "dma_stream_packer.v", "uisetvbuf.v",
               "WFIFO_VIDEO.v", "RFIFO_VIDEO.v")]
    sources += [project / "snapshot/source/soc/sd_dma_axis_writer.v",
                project / "snapshot/npu/tests/shared_dma_fixture.sv",
                repo / "tests/tb_sd_dma_axi_ddr.sv"]
    # Verilator 5.020 resolves hierarchical references before pruning the
    # inactive controller generate branch. Include its real definitions too.
    sources += [project / ("snapshot/source/sd/" + n) for n in
                ("AXI2SD.v", "sd_sectors_high.v", "sdcmd_ctrl.v")]
    sources.append(repo / "designs/v0.5.0-cpu-ethernet-hdmi-integrated/project/tests/sd_card_read_model.sv")
    data = args.payload.read_bytes()[:2048]
    payload_sha = hashlib.sha256(data).hexdigest()
    if len(data) != 2048 or payload_sha != "a7a0ff89196d7788ceb4f204840358c36c56b3131fb0cbadcdd146feeaa015da":
        raise RuntimeError("payload input changed; establish a new expected SHA/CRC")
    (out / "feature_2k.memh").write_text("".join("%08x\n" % int.from_bytes(data[i:i+4], "little") for i in range(0, 2048, 4)))
    tool_version = subprocess.check_output(["verilator", "--version"], text=True).strip()
    command = ["verilator", "--binary", "--timing", "-Wno-fatal", "-j", "8", "--Mdir", "obj", "-o", "sim",
               "--top-module", "tb_sd_dma_axi_ddr"] + [str(p) for p in sources]
    result = {"status": "PENDING", "scope": "RTL_WRITER_PRODUCTION_DMA_AXI_DDR_MODEL_READBACK_ONLY_NOT_SD_CONTROLLER_PHY_OR_BOARD",
              "tool": tool_version, "payload": str(args.payload), "payload_slice": "first 2048 bytes",
              "payload_slice_sha256": payload_sha, "payload_file_sha256": sha(args.payload),
              "source_sha256": {str(p): sha(p) for p in sources}, "compile_command": command, "runs": []}
    started = time.monotonic()
    with (out / "compile.log").open("w") as log:
        compile_result = subprocess.run(command, cwd=out, stdout=log, stderr=subprocess.STDOUT, timeout=180)
    result["compile_exit_code"] = compile_result.returncode
    result["compile_seconds"] = round(time.monotonic() - started, 3)
    if compile_result.returncode == 0:
        for name, flags, marker, expected_failure in (
            ("nominal", [], "SD_AXI_DDR_READBACK_CRC_PASS", False),
            ("bresp_error", ["+inject_bresp"], "SD_AXI_DDR_EXPECTED_BRESP_ERROR_PASS", False),
            ("corrupt_readback", ["+corrupt_readback"], "DDR readback mismatch word=4", True),
        ):
            cmd = [str(out / "obj/sim")] + flags
            with (out / (name + ".log")).open("w") as log:
                run = subprocess.run(cmd, cwd=out, stdout=log, stderr=subprocess.STDOUT, timeout=30)
            log_text = (out / (name + ".log")).read_text(errors="replace")
            passed = ((run.returncode != 0) if expected_failure else (run.returncode == 0)) and marker in log_text
            result["runs"].append({"name": name, "command": cmd, "exit_code": run.returncode, "expected_failure": expected_failure, "passed": passed})
            print(name, "PASS" if passed else "FAIL", flush=True)
            if not passed:
                print(log_text[-3000:], flush=True)
                break
    result["status"] = "PASS_RTL_AXI_DDR_MODEL" if len(result["runs"]) == 3 and all(x["passed"] for x in result["runs"]) else "FAIL"
    if (out / "metrics.json").is_file():
        result["nominal_metrics"] = json.loads((out / "metrics.json").read_text())
    (out / "RESULT.json").write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2), flush=True)
    return 0 if result["status"] == "PASS_RTL_AXI_DDR_MODEL" else 1


if __name__ == "__main__":
    raise SystemExit(main())
