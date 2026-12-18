#!/bin/bash
# [TAG_P007_ABLATE] build + run the offline P007_ABLATE parser/state test (S7-05 acceptance ① aid).
# CPU-only: no GPU, no server, no model. The parser header machinery is enum-only; the build dir
# argument is optional and only used for include-path alignment with the tree under test.
# usage: bash build_test.sh [BUILD_DIR] [outfile]
set -u
B=${1:-.}
OUT=${2:-test-ablate.txt}
SELF=$(cd "$(dirname "$0")" && pwd)   # resolve $0 before any cd (lesson)
REPO=$(cd "$SELF/.." && pwd)
BIN=$(mktemp -d)/s705_test_ablate
"${CXX:-g++}" -std=c++17 -Wall -Wextra -O1 "$SELF/test_ablate.cpp" \
    -I "$REPO/ggml/include" -I "$REPO/ggml/src" -o "$BIN" 2>&1 || { echo "compile FAILED"; exit 3; }
unset P007_ABLATE
env -u P007_ABLATE "$BIN" > "$OUT" 2>&1
rc=$?
echo "test exit=$rc; log: $OUT ($(wc -l < "$OUT") lines)"
tail -8 "$OUT"
exit $rc
