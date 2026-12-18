#!/bin/bash
# [TAG_P007_CENSUS2] build + run the offline classifier coverage test (S7-01 acceptance item 3).
# CPU-only: links libggml-base from an existing build dir (p007census2). No GPU, no server, no model.
# usage: bash build_test.sh <build-dir> [outfile]
set -u
B=${1:?usage: build_test.sh <build-dir> [outfile]}
OUT=${2:-coverage.txt}
SELF=$(cd "$(dirname "$0")" && pwd)   # resolve $0 before any cd (lesson)
LIBDIR=""
for d in "$B/ggml/src" "$B/bin" "$B"; do
  if compgen -G "$d/libggml-base.so*" > /dev/null 2>&1; then LIBDIR=$d; break; fi
done
[ -n "$LIBDIR" ] || { echo "FATAL: libggml-base.so not found under $B"; exit 2; }
BIN=$(mktemp -d)/s701_test_classify
"${CXX:-g++}" -std=c++17 -Wall -Wextra -O1 "$SELF/test_classify.cpp" \
    -I "$SELF/../ggml/include" -I "$SELF/../ggml/src" \
    -L "$LIBDIR" -l:libggml-base.so -o "$BIN" 2>&1 || { echo "compile FAILED"; exit 3; }
LD_LIBRARY_PATH="$LIBDIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$BIN" > "$OUT" 2>&1
rc=$?
echo "test exit=$rc; table: $OUT ($(wc -l < "$OUT") lines)"
tail -6 "$OUT"
exit $rc
