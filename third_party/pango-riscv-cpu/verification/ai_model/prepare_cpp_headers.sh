#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACKAGE=xpack-riscv-none-elf-gcc-13.2.0-2
ARCHIVE="$ROOT/.build/xpack-riscv-headers-source.tar.gz"
OUT="$ROOT/.build/cpp-headers"
mkdir -p "$ROOT/.build" "$OUT"
if [[ ! -f "$ARCHIVE" ]]; then
    curl -fL --retry 2 --connect-timeout 20 \
        "https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/download/v13.2.0-2/$PACKAGE-linux-x64.tar.gz" \
        -o "$ARCHIVE.part"
    mv "$ARCHIVE.part" "$ARCHIVE"
fi
# Publisher's .tar.gz.sha, pinned alongside the matching GCC 13.2 headers.
printf '%s  %s\n' 52545afb900200fbf65fe05f7ce7090b8a42c64091f4f5d43cae6bb68ea2434a "$ARCHIVE" | sha256sum -c -
tar -xzf "$ARCHIVE" -C "$OUT" --strip-components=2 "$PACKAGE/riscv-none-elf/include"
echo CPP_HEADERS_READY
