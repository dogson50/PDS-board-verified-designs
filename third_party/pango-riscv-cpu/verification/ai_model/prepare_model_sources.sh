#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
mkdir -p "$ROOT/.build"
fetch_source() {
    local name="$1" url="$2" revision="$3"
    shift 3
    local destination="$ROOT/.build/$name"
    if [[ ! -d "$destination/.git" ]]; then
        git clone --filter=blob:none --no-checkout "$url" "$destination"
    elif [[ -n "$(git -c core.autocrlf=true -C "$destination" status --porcelain)" ]]; then
        echo "Source checkout has changes: $destination" >&2; exit 1;
    fi
    git -c core.autocrlf=true -C "$destination" sparse-checkout init --cone
    git -c core.autocrlf=true -C "$destination" sparse-checkout set "$@"
    git -c core.autocrlf=true -C "$destination" checkout --detach "$revision"
    [[ "$(git -C "$destination" rev-parse HEAD)" == "$revision" ]]
}
fetch_source tflite-micro https://github.com/tensorflow/tflite-micro.git \
    3f787dcff5c4693f3436a65aff1b268538a07bdb \
    tensorflow/lite/micro/kernels tensorflow/lite/micro/types \
    tensorflow/lite/micro/examples/micro_speech
fetch_source gemmlowp https://github.com/google/gemmlowp.git \
    719139ce755a0f31cbf1c37f7f98adcc7fc9f425 fixedpoint internal
fetch_source darknet https://github.com/pjreddie/darknet.git \
    f6afaabcdf85f77e7aff2ec55c020c0e297c77f9 cfg

if ! PYTHONPATH="$ROOT/.build/model-python" python3 -c \
    'import importlib.metadata as m, sys; assert all(m.version(n) == v for n, v in (line.strip().split("==") for line in open(sys.argv[1]) if line.strip()))' \
    "$ROOT/verification/ai_model/requirements-model.txt" 2>/dev/null; then
    curl -fL --retry 2 https://bootstrap.pypa.io/pip/pip.pyz -o "$ROOT/.build/pip.pyz"
    python3 "$ROOT/.build/pip.pyz" install --only-binary=:all: --upgrade \
        --target "$ROOT/.build/model-python" -r "$ROOT/verification/ai_model/requirements-model.txt"
fi
echo MODEL_SOURCES_READY
