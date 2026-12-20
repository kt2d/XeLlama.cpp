#!/bin/bash
# [TAG_P009_ABLATE] build + run the p009-ablate host self-test suite (S9-09a). CPU-only.
# Each scenario runs in its own process (env is parsed into statics once per process).
# usage: bash build_test_p009_ablate.sh [REPO_DIR] [outfile]
set -u
B=${1:-.}
OUT=${2:-test-p009-ablate.txt}
SELF=$(cd "$(dirname "$0")" && pwd)
REPO=""
for cand in "$B" "$B/../.." "$B/.."; do
    if [ -f "$cand/ggml/src/ggml-sycl/p009_ablate.hpp" ]; then REPO=$(cd "$cand" && pwd); break; fi
done
[ -n "$REPO" ] || { echo "FATAL: p009_ablate.hpp not found under $B"; exit 2; }
BIN=$(mktemp -d)/s909a_test_ablate
BUILD_DIR=${BUILD_DIR:-p009ablate}
"${CXX:-g++}" -std=c++17 -Wall -Wextra -O1 "$SELF/test_p009_ablate.cpp" \
    -I "$REPO/ggml/src/ggml-sycl" -I "$REPO/ggml/src" -I "$REPO/ggml/include" \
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
CENSUS=/tmp/s909a_census_unused.tsv
run off  0  -u P009_ABLATE -u P009_SKIP -u GGML_SYCL_GRAPH_CENSUS -u P007_ABLATE -u P007_MEAS_MODE
run fa   0  -u P009_SKIP P009_ABLATE=fa GGML_SYCL_GRAPH_CENSUS=$CENSUS
run fa_ws 0 -u P009_SKIP P009_ABLATE=" FA , fa " GGML_SYCL_GRAPH_CENSUS=$CENSUS
run fa_emptyfld 0 -u P009_SKIP P009_ABLATE="fa,,fa" GGML_SYCL_GRAPH_CENSUS=$CENSUS
# fail-CLOSED scenarios: startup_check must abort -> rc=134 (no files are owned by this
# instrument; the runner-side smoke phaseB additionally proves census-file non-creation)
run bad_lm_head     134 -u P009_SKIP P009_ABLATE=lm_head GGML_SYCL_GRAPH_CENSUS=$CENSUS
run bad_copy        134 -u P009_SKIP P009_ABLATE=copy    GGML_SYCL_GRAPH_CENSUS=$CENSUS
run bad_idx_topk    134 -u P009_SKIP P009_ABLATE=idx_topk GGML_SYCL_GRAPH_CENSUS=$CENSUS
run bad_gdn_conv    134 -u P009_SKIP P009_ABLATE=gdn_conv GGML_SYCL_GRAPH_CENSUS=$CENSUS
run bad_small       134 -u P009_SKIP P009_ABLATE=small   GGML_SYCL_GRAPH_CENSUS=$CENSUS
run bad_unknown     134 -u P009_SKIP P009_ABLATE=zzz     GGML_SYCL_GRAPH_CENSUS=$CENSUS
run bad_no_token    134 -u P009_SKIP P009_ABLATE=","     GGML_SYCL_GRAPH_CENSUS=$CENSUS
run bad_mix         134 -u P009_SKIP P009_ABLATE=fa,copy GGML_SYCL_GRAPH_CENSUS=$CENSUS
run bad_no_census   134 -u P009_SKIP -u GGML_SYCL_GRAPH_CENSUS P009_ABLATE=fa
run bad_with_skip   134 P009_SKIP=1 P009_ABLATE=fa GGML_SYCL_GRAPH_CENSUS=$CENSUS
# banner discipline on the armed scenarios (stdout captured in $OUT):
grep -q "armed: mask=fa" "$OUT" || { echo "BAD: no startup banner on armed scenario"; FAILED=1; }
grep -c "CONFIG ERROR" "$OUT" | xargs echo "CONFIG ERROR banners (expect 10):"
[ "$(grep -c 'CONFIG ERROR' "$OUT")" = "10" ] || FAILED=1
echo "build_test_p009_ablate: FAILED=$FAILED (log: $OUT)"
tail -20 "$OUT"
exit $FAILED
