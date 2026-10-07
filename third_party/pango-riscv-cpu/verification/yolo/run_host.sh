#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
bash "$ROOT/verification/yolo/prepare.sh"
export PYTHONPATH="$ROOT/.build/yolo-python"
python3 "$ROOT/verification/yolo/host_golden.py" --expected "$ROOT/doc/verification/yolo-host-reference.json"
python3 "$ROOT/verification/yolo/check_darknet.py"
