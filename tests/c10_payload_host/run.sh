#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${C10_PAYLOAD_TEST_OUT:-${ROOT}/evidence/c10_payload_host_20261029}"
SRC="${ROOT}/designs/v0.6.0-d750-175-camera-touch-integration/software/c10_payload.c"
TEST="${ROOT}/tests/c10_payload_host/test_payload_loader.c"
INC="${ROOT}/tests/c10_payload_host/include"

if [ -e "${OUT}" ]; then
  echo "Use a fresh C10_PAYLOAD_TEST_OUT; existing evidence is immutable" >&2
  exit 2
fi
mkdir -p "${OUT}"
gcc -std=c11 -O2 -Wall -Wextra -Werror \
  -DC10_PAYLOAD_HOST_TEST \
  -I"${INC}" -I"${ROOT}/designs/v0.6.0-d750-175-camera-touch-integration/software" \
  "${SRC}" "${TEST}" -o "${OUT}/c10_payload_host_test"

set +e
"${OUT}/c10_payload_host_test" | tee "${OUT}/run.log"
status=${PIPESTATUS[0]}
set -e

sha256sum "${SRC}" "${TEST}" "${OUT}/c10_payload_host_test" > "${OUT}/SHA256SUMS"
if [ "${status}" -eq 0 ]; then result=PASS; else result=FAIL; fi
cat > "${OUT}/RESULT.json" <<EOF
{
  "schema": "c10-payload-host-loader-v1",
  "status": "${result}",
  "qualification": "SIM_ONLY_LOADER_AND_SD_DMA_BACKEND; no RTL or board claim",
  "source": "${SRC}",
  "test": "${TEST}",
  "binary": "${OUT}/c10_payload_host_test",
  "reproduction": "bash tests/c10_payload_host/run.sh",
  "cases": ["SELF_CHECK", "GOOD_LOAD", "GOOD_BYTES", "GOOD_DMA_CHUNKS", "CRC_REJECT", "SIZE_REJECT", "MISSING_FILE_REJECT", "SHORT_READ_REJECT", "FILE_BACKEND_ERROR_REJECT", "DMA_TIMEOUT_REJECT", "DMA_BACKEND_TIMEOUT_PROPAGATES", "ALIGNMENT_REJECT", "WINDOW_REJECT", "CACHED_DMA_REJECT", "CACHED_CROSSING_REJECT", "UNCACHED_BOUNDARY_ACCEPT", "OVERFLOW_REJECT", "SEGMENT_DATA_ZERO_RECONSTRUCTION", "SEGMENT_WRONG_ZERO_KIND_CANNOT_PASS_CRC", "SEGMENT_COVERAGE_REJECT_BEFORE_WRITE", "SEGMENT_ALIGNMENT_REJECT", "SEGMENT_INVALID_KIND_REJECT", "SEGMENT_NULL_REJECT", "SEGMENT_COUNT_REJECT"],
  "note": "The good path exercises formal c10_payload.c with a fixed uncached DDR alias and a fake FatFs f_read -> sdio_read_to_ddr backend."
}
EOF
exit "${status}"
