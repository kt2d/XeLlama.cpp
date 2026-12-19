#!/bin/bash
# [TAG_P008_PROBE] build + run the offline FA-probe CORE unit test (S8-02).
# MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
# CPU-only: no GPU, no server, no model. p008_fa_probe_core.hpp is pure C++ (no ggml.h,
# no <sycl>), so this compiles the EXACT header the backend includes, unmodified.
# usage: bash build_test.sh [REPO_DIR] [outfile]
set -u
B=${1:-.}
OUT=${2:-test-fa-probe.txt}
SELF=$(cd "$(dirname "$0")" && pwd)   # resolve $0 before any cd (lesson)
# locate the tree root: REPO arg may be the repo itself (source tree) or a build dir
REPO=""
for cand in "$B" "$B/../.."; do
    if [ -f "$cand/ggml/src/ggml-sycl/p008_fa_probe_core.hpp" ]; then REPO=$(cd "$cand" && pwd); break; fi
done
[ -n "$REPO" ] || { echo "FATAL: p008_fa_probe_core.hpp not found under $B"; exit 2; }
BIN=$(mktemp -d)/s802_test_fa_probe
"${CXX:-g++}" -std=c++17 -Wall -Wextra -O1 "$SELF/test_fa_probe.cpp" \
    -I "$REPO/ggml/src/ggml-sycl" -o "$BIN" 2>&1 || { echo "compile FAILED"; exit 3; }
env -u GGML_SYCL_FA_PROBE "$BIN" > "$OUT" 2>&1
rc=$?
echo "test exit=$rc; log: $OUT ($(wc -l < "$OUT") lines)"
tail -6 "$OUT"
exit $rc
