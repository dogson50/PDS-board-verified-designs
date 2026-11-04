"""Read the one project-owned toolchain contract from Windows or WSL."""
from __future__ import annotations

import json
import os
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[3]
PROFILE = PROJECT / ".npu-timing-mvp.json"


def contract() -> dict:
    return json.loads(PROFILE.read_text(encoding="utf-8-sig"))["mcp"]["execution_environment"]


def linux_path(path: Path | str) -> str:
    value = str(path).replace("\\", "/")
    if len(value) > 1 and value[1] == ":":
        return "/mnt/" + value[0].lower() + value[2:]
    return value


def tool_environment() -> dict[str, str]:
    cfg = contract()
    env = os.environ.copy()
    directories = list(dict.fromkeys(str(Path(p).parent) for name, p in cfg["required_tools"].items() if name != "pds_shell"))
    env["PATH"] = ":".join(directories) + ":" + env.get("PATH", "")
    env["CXX"] = cfg["required_tools"]["cxx"]
    env["CC"] = str(Path(env["CXX"]).with_name("gcc"))
    return env
