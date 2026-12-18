#!/bin/bash
# [TAG_P006_CENSUS] packet-006 S6-02: build the census microbench (D3 tool) on the Arc rig.
# JIT build (no -fsycl-targets), consistent with the production build mode. Compiling touches no GPU.
# Usage:  bash p006_census/build_microbench.sh [output-path]
set -u
HERE=$(cd "$(dirname "$0")" && pwd)   # resolve $0 before any cd (lesson)
OUT=${1:-"$HERE/microbench_sycl"}
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
echo "toolchain: $(icpx --version | head -1)"
icpx -fsycl -O2 "$HERE/microbench_sycl.cpp" -o "$OUT"
be=$?
echo "microbench build exit=$be out=$OUT"
[ $be -eq 0 ] && ls -la "$OUT"
exit $be
