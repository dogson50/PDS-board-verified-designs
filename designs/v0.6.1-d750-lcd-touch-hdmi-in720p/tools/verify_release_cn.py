#!/usr/bin/env python3
"""验证 v0.6.1 发布目录的 bit、固件、时序和证据清单。

这个脚本只读文件，不连接板卡，也不会启动 PDS。队友在不同电脑上
可以先运行它，确认下载的文件确实属于同一个冻结版本。
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> int:
    release = json.loads((ROOT / "evidence/RELEASE.json").read_text(encoding="utf-8"))
    bit = ROOT / release["bitstream"]
    firmware = ROOT / release["firmware"]
    assert bit.is_file(), bit
    assert firmware.is_file(), firmware
    assert sha256(bit) == release["bit_sha256"], "bit SHA256 mismatch"
    assert sha256(firmware) == release["firmware_sha256"], "firmware SHA256 mismatch"

    timing = json.loads((ROOT / release["timing_report"]).read_text(encoding="utf-8"))
    assert timing["all_12_pass"] and timing["report_text"] == "Design Summary : All Constraints Met."

    # SHA256SUMS 不把自身写入自身清单；其余每个条目都必须存在且匹配。
    sums = json.loads((ROOT / "SHA256SUMS.json").read_text(encoding="utf-8-sig"))
    for name, expected in sums.items():
        path = ROOT / name
        assert path.is_file(), f"missing release file: {name}"
        assert sha256(path) == expected, f"SHA256SUMS mismatch: {name}"

    hardware = json.loads((ROOT / "evidence/HARDWARE_CHECK.json").read_text(encoding="utf-8"))
    assert hardware["done_bit"] and hardware["program_success_marker"]
    assert hardware["physical_hdmi_user_confirmed"]
    print("RELEASE_PASS")
    print(f"bit_sha256={release['bit_sha256']}")
    print(f"firmware_sha256={release['firmware_sha256']}")
    print(f"files_checked={len(sums)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
