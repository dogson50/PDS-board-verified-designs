#!/usr/bin/env bash
set -euo pipefail
source_dir="$1"
output_dir="$2"
[[ -d "${source_dir}" && ! -e "${output_dir}" ]] || exit 2
mkdir -- "${output_dir}"
# Copy only generated sources; the qualified executable and objects stay put.
for suffix in cpp h mk; do
  cp -- "${source_dir}"/*."${suffix}" "${output_dir}/"
done
make -C "${output_dir}" -f Vtb_segment_window.mk -j4 OPT_FAST=-O3 OPT_SLOW=-O1
