#!/bin/bash
# S8-07: build + run the offline sparse-FA gate unit test.
# Branch policy: p008-fa is promoted by OWNER DECISION ONLY (plan D6).
# CPU-only: no GPU, no server, no model. fattn-sparse-gate.hpp is pure C++
# (no ggml.h, no <sycl>), so this compiles the EXACT header the backend
# includes, unmodified (S8-02 build_test.sh pattern).
# usage: bash build_test.sh [REPO_DIR] [outfile]
set -u
B=${1:-.}
OUT=${2:-test-s807-gate.txt}
SELF=$(cd "$(dirname "$0")" && pwd)   # resolve $0 before any cd (lesson)
# locate the tree root: REPO arg may be the repo itself (source tree) or a build dir
REPO=""
for cand in "$B" "$B/../.."; do
    if [ -f "$cand/ggml/src/ggml-sycl/fattn-sparse-gate.hpp" ]; then REPO=$(cd "$cand" && pwd); break; fi
done
[ -n "$REPO" ] || { echo "FATAL: fattn-sparse-gate.hpp not found under $B"; exit 2; }
BIN=$(mktemp -d)/s807_test_gate
"${CXX:-g++}" -std=c++17 -Wall -Wextra -O1 "$SELF/test_s807_gate.cpp" \
    -I "$REPO/ggml/src/ggml-sycl" -o "$BIN" 2>&1 || { echo "compile FAILED"; exit 3; }
"$BIN" > "$OUT" 2>&1
rc=$?
echo "test exit=$rc; log: $OUT ($(wc -l < "$OUT") lines)"
tail -6 "$OUT"
exit $rc
