#!/bin/bash
# [TAG_P009] build + run the p009 host self-test suite (S9-04). CPU-only.
# Each scenario runs in its own process (env is parsed into statics once per process).
# usage: bash build_test.sh [REPO_DIR] [outfile]
set -u
B=${1:-.}
OUT=${2:-test-p009.txt}
SELF=$(cd "$(dirname "$0")" && pwd)
REPO=""
for cand in "$B" "$B/../.." "$B/.."; do
    if [ -f "$cand/ggml/src/ggml-sycl/p009_probe.hpp" ]; then REPO=$(cd "$cand" && pwd); break; fi
done
[ -n "$REPO" ] || { echo "FATAL: p009_probe.hpp not found under $B"; exit 2; }
BIN=$(mktemp -d)/s904_test_p009
BUILD_DIR=${BUILD_DIR:-p009probe}
"${CXX:-g++}" -std=c++17 -Wall -Wextra -O1 "$SELF/test_p009.cpp" \
    -I "$REPO/ggml/src/ggml-sycl" -I "$REPO/ggml/include" \
    -L "$REPO/$BUILD_DIR/bin" -Wl,-rpath,"$REPO/$BUILD_DIR/bin" \
    -lggml -lggml-base -pthread -o "$BIN" 2>&1 || { echo "compile FAILED"; exit 3; }
: > "$OUT"
FAILED=0
run(){ # name expected_rc [env assignments...]
  local n=$1 exp=$2; shift 2
  env "${@}" "$BIN" "$n" >> "$OUT" 2>&1
  local rc=$?
  local ok=ok
  [ "$rc" = "$exp" ] || { ok=BAD; FAILED=1; }
  echo "scenario=$n rc=$rc expect=$exp $ok" >> "$OUT"
}
run off   0  -u P009_CPY_SPLIT -u P009_SKIP -u GGML_SYCL_GRAPH_CENSUS
run buckets 0 -u P009_CPY_SPLIT -u P009_SKIP
CENSUS=/tmp/s904_census_unused.tsv
run sub   0  -u P009_SKIP P009_CPY_SPLIT=/tmp/s904_t_sub.tsv GGML_SYCL_GRAPH_CENSUS=$CENSUS
run skip1 0  P009_CPY_SPLIT=/tmp/s904_t_skip1.tsv GGML_SYCL_GRAPH_CENSUS=$CENSUS P009_SKIP=1
run skip2 0  P009_CPY_SPLIT=/tmp/s904_t_skip2.tsv GGML_SYCL_GRAPH_CENSUS=$CENSUS P009_SKIP=2
# fail-CLOSED scenarios: startup_check must abort -> rc=134
run bad_skip_no_split 134 -u P009_CPY_SPLIT P009_SKIP=1 GGML_SYCL_GRAPH_CENSUS=$CENSUS
run bad_no_census     134 -u GGML_SYCL_GRAPH_CENSUS -u P009_SKIP P009_CPY_SPLIT=$CENSUS.x
run bad_skip_val      134 P009_CPY_SPLIT=$CENSUS.x GGML_SYCL_GRAPH_CENSUS=$CENSUS P009_SKIP=2x
run bad_p007_tripwire 134 -u P009_CPY_SPLIT -u P009_SKIP P007_ABLATE=copy
for n in sub skip1 skip2; do
  echo "--- sub stream file /tmp/s904_t_$n.tsv ---" >> "$OUT"
  cat "/tmp/s904_t_$n.tsv" >> "$OUT" 2>&1
done
echo "build_test_p009: FAILED=$FAILED (log: $OUT)"
tail -14 "$OUT"
exit $FAILED
