"""Native SD pin/card model -> production AXI2SD/FIFO/DMA -> DDR byte/CRC closure."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import time
import zlib


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    repo = Path(__file__).resolve().parents[1]
    project = repo / "designs/v0.6.0-d750-175-camera-touch-integration/project"
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    payload = repo / "evidence/C10_SD_CONTROLLER_DDR_20261029/payload.bin"
    if not payload.exists():
        payload = repo / "evidence/C10_SD_AXI_DDR_20261029/feature_2k.bin"
    if not payload.exists():
        payload = Path("A:/PDS-D750-c10-payload-staging-20261029/C10_GRAPH74_FEATURE.BIN")
    data = payload.read_bytes()[:512]
    if len(data) != 512:
        raise RuntimeError("missing real payload")
    (out / "payload.bin").write_bytes(data)
    (out / "feature_512_bytes.memh").write_text("".join("%02x\n" % b for b in data))
    (out / "feature_2k.memh").write_text("".join("%08x\n" % int.from_bytes(data[i:i+4], "little") for i in range(0,512,4)))
    original = repo / "designs/v0.5.0-cpu-ethernet-hdmi-integrated/project/tests/sd_card_read_model.sv"
    text = original.read_text()
    anchor = " reg cmd_oe=0,cmd_out=1,dat_oe=0;"
    if text.count(anchor) != 1 or text.count("value=((n/2)*37)^lba^8'h5a;") != 1:
        raise RuntimeError("native card model changed")
    text = text.replace(anchor, ' reg [7:0] payload[0:511];\n initial $readmemh("feature_512_bytes.memh",payload);\n' + anchor)
    text = text.replace("value=((n/2)*37)^lba^8'h5a;", "value=payload[n/2];")
    text = text.replace("17: begin response(17,0,0);", '17: begin if(arg!=32\'h123)$fatal(1,"wrong SD LBA");response(17,0,0);')
    model = out / "sd_payload_card_model.sv"
    model.write_text(text)
    ddr = project / "imports/b044/ddr"
    sources = [ddr / name for name in ("DMA4DDR_ctrl_v1.v", "uiFDMA.v", "WFIFOdma_v1.v",
        "RFIFOdma_v1.v", "sfifo.v", "dma_stream_packer.v", "uisetvbuf.v", "WFIFO_VIDEO.v", "RFIFO_VIDEO.v")]
    sources += [project / "snapshot/source/soc/sd_dma_axis_writer.v",
                project / "snapshot/npu/tests/shared_dma_fixture.sv"]
    sources += [project / ("snapshot/source/sd/" + n) for n in ("AXI2SD.v", "sd_sectors_high.v", "sdcmd_ctrl.v")]
    sources += [model, repo / "tests/tb_sd_dma_axi_ddr.sv"]
    ini = out / "modelsim.ini"
    ini.write_text("[Library]\nwork = " + (out / "work").as_posix() + "\n")
    bin_dir = Path("A:/modletech64_2020.4/win64")
    result = {"scope": "RTL_SD_CONTROLLER_CARD_MODEL_AXI_DDR_MODEL_NOT_PHY_OR_BOARD",
              "soc_clock_hz": 125000000, "sd_data_clock_hz": 6250000,
              "status": "PENDING", "payload_source": str(payload), "payload_sha256": sha(out / "payload.bin"),
              "payload_bytes": 512, "crc32": "%08x" % zlib.crc32(data),
              "sources": {str(p): sha(p) for p in sources}, "card_base_sha256": sha(original), "steps": []}
    commands = [([bin_dir / "vlib.exe", "work"], "vlib"),
                ([bin_dir / "vlog.exe", "-sv", "-modelsimini", ini, "-work", "work"] + sources, "compile")]
    for name, flags in (("nominal", []), ("bresp", ["+inject_bresp"]), ("corrupt", ["+corrupt_readback"])):
        commands.append(([bin_dir / "vsim.exe", "-batch", "-modelsimini", ini, "-onfinish", "stop",
            "work.tb_sd_dma_axi_ddr", "-gWITH_SD=1", "-gSD_EXPECTED_CRC=" + str(zlib.crc32(data))] + flags +
            ["-do", "onerror {quit -code 1}; run -all; quit -code 0"], name))
    for cmd, name in commands:
        started = time.monotonic()
        with (out / (name + ".log")).open("w") as log:
            try:
                code = subprocess.run([str(x) for x in cmd], cwd=str(out), stdout=log,
                                      stderr=subprocess.STDOUT, timeout=90).returncode
            except subprocess.TimeoutExpired:
                code = 124
        log_text = (out / (name + ".log")).read_text(errors="replace")
        passed = code == 0
        if name == "nominal":
            passed = passed and "SD_CONTROLLER_AXI_DDR_CRC_PASS" in log_text and "** Fatal" not in log_text
        if name == "bresp":
            passed = passed and "SD_AXI_DDR_EXPECTED_BRESP_ERROR_PASS" in log_text and "** Fatal" not in log_text
        if name == "corrupt":
            passed = "DDR readback mismatch word=4" in log_text
        result["steps"].append({"name": name, "command": [str(x) for x in cmd],
                                "exit_code": code, "seconds": round(time.monotonic()-started,3), "passed": passed})
        (out / "RESULT.json").write_text(json.dumps(result,indent=2)+"\n")
        print(name, "PASS" if passed else "FAIL", code, flush=True)
        if not passed:
            print(log_text[-2500:])
            break
    result["status"] = "PASS_RTL_SD_CONTROLLER_DDR_MODEL" if len(result["steps"]) == 5 and all(
        s["passed"] for s in result["steps"]) else "FAIL_OR_TIMEOUT"
    if (out / "metrics.json").exists():
        result["metrics"] = json.loads((out / "metrics.json").read_text())
    (out / "RESULT.json").write_text(json.dumps(result,indent=2)+"\n")
    print(result["status"], flush=True)
    return 0 if result["status"].startswith("PASS") else 1


if __name__ == "__main__":
    raise SystemExit(main())
