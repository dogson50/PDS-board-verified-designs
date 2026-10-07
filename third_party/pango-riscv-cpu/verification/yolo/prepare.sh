#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/.build/yolo"
SOURCE="$ROOT/.build/darknet"
mkdir -p "$OUT"
if [[ ! -d "$SOURCE/.git" ]]; then
    git clone --filter=blob:none --no-checkout https://github.com/pjreddie/darknet.git "$SOURCE"
fi
git -c core.autocrlf=true -C "$SOURCE" sparse-checkout set cfg data src include examples
git -c core.autocrlf=true -C "$SOURCE" checkout --detach f6afaabcdf85f77e7aff2ec55c020c0e297c77f9
if [[ ! -f "$OUT/yolov3-tiny.weights" ]]; then
    curl -fL --retry 2 https://pjreddie.com/media/files/yolov3-tiny.weights -o "$OUT/yolov3-tiny.weights.part"
    mv "$OUT/yolov3-tiny.weights.part" "$OUT/yolov3-tiny.weights"
fi
printf '%s  %s\n' dccea06f59b781ec1234ddf8d1e94b9519a97f4245748a7d4db75d5b7080a42c "$OUT/yolov3-tiny.weights" | sha256sum -c -
if ! PYTHONPATH="$ROOT/.build/yolo-python" python3 -c \
    'import importlib.metadata as m, sys; assert all(m.version(n)==v for n,v in (line.strip().split("==") for line in open(sys.argv[1]) if line.strip()))' \
    "$ROOT/verification/yolo/requirements.txt" 2>/dev/null; then
    [[ -f "$ROOT/.build/pip.pyz" ]] || curl -fL https://bootstrap.pypa.io/pip/pip.pyz -o "$ROOT/.build/pip.pyz"
    python3 "$ROOT/.build/pip.pyz" install --only-binary=:all: --upgrade --target "$ROOT/.build/yolo-python" -r "$ROOT/verification/yolo/requirements.txt"
fi
make -C "$SOURCE" -j2 GPU=0 CUDNN=0 OPENCV=0 OPENMP=0
gcc -shared -fPIC -I"$SOURCE/include" "$ROOT/verification/yolo/darknet_reference.c" \
    -L"$SOURCE" -ldarknet -Wl,-rpath,"$SOURCE" -o "$OUT/darknet_reference.so"
echo YOLO_PREPARE_PASS
