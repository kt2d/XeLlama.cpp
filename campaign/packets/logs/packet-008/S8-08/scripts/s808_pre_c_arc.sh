#!/bin/bash
# S8-08 pre-window C (Arc): smoke arms on the MEAS binary (us-level backend init
# only, no graph/model). Verifies both parsers coexist: QMAX strict parse +
# fail-CLOSED, probe fail-CLOSED, dump lines. NEO cache invariant (no kernel ever).
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
W=$R/wt-p008fameas
X=$R/xfer-s808
S=$X/evid-C
NEOCACHE=$HOME/.cache/neo_compiler_cache
SOFTOOL=$X/s808_smoke
mkdir -p "$S"
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
FAIL=0
fail(){ echo "FAIL: $*"; FAIL=$((FAIL+1)); }
pgrep -a llama-server > "$S/guard_server_running.txt" 2>&1 || true
echo "guard: llama-server procs=$(wc -l < "$S/guard_server_running.txt") (expect 0)"
set +u
source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$W/p008fa/bin"
neo(){ find "$NEOCACHE" -type f 2>/dev/null | wc -l | tr '\n' ' '; du -sk "$NEOCACHE" 2>/dev/null | cut -f1; }

say "smoke binary build vs meas libs (same source as S8-07 acceptance smoke)"
g++ -std=c++17 -Wall -O1 "$R/xfer-s807/s807_smoke.cpp" -I "$W/ggml/include" -L "$W/p008fa/ggml/src" -L "$W/p008fa/bin" -Wl,--allow-shlib-undefined -l:libggml.so -l:libggml-base.so -o "$SOFTOOL" && echo "smoke built OK" || { echo "FATAL smoke build"; exit 11; }

run_arm(){ # name expect(env-list) ; rc_expect ok|abort ; grep patterns passed as remaining args
  local n=$1 rcexp=$2; shift 2
  local envs=() pats=()
  for a in "$@"; do case "$a" in -*) envs+=("${a#-}");; *) pats+=("$a");; esac; done
  echo "--- ARM $n env:[${envs[*]:-none}] rc_exp=$rcexp ---" | tee -a "$S/arms.log"
  echo "neo_before: $(neo)" | tee -a "$S/arms.log"
  local out rc
  out=$( cd /home/opencode && env -u GGML_SYCL_SPARSE_FA_QMAX -u GGML_SYCL_FA_PROBE -u GGML_SYCL_SPARSE_FA_DEBUG "${envs[@]}" "$SOFTOOL" 2>&1 ); rc=$?
  echo "rc=$rc" >> "$S/arms.log"; echo "$out" >> "$S/arms.log"
  echo "neo_after: $(neo)" | tee -a "$S/arms.log"
  if [ "$rcexp" = ok ]; then
    [ "$rc" = 0 ] || fail "$n rc=$rc != 0"
    echo "$out" | grep -q SMOKE_OK || fail "$n SMOKE_OK missing"
    echo "$out" | grep -q "CONFIG ERROR" && fail "$n unexpected CONFIG ERROR"
  else
    [ "$rc" != 0 ] || fail "$n rc=0 (expected fail-CLOSED abort)"
    echo "$out" | grep -q SMOKE_OK && fail "$n SMOKE_OK despite CONFIG ERROR"
  fi
  for p in "${pats[@]:-}"; do [ -n "$p" ] && { echo "$out" | grep -q "$p" || fail "$n missing pattern: $p"; }; done
  echo "ARM $n done rc=$rc" | tee -a "$S/arms.log"
}

NB=$(neo)
run_arm A1_unset          ok   "QMAX: 1$"
run_arm A2_qmax1          ok   -GGML_SYCL_SPARSE_FA_QMAX=1 "QMAX: 1$"
run_arm A3_qmax4          ok   -GGML_SYCL_SPARSE_FA_QMAX=4 "QMAX: 4$"
run_arm A4_qmax2          ok   -GGML_SYCL_SPARSE_FA_QMAX=2 "QMAX: 2$"
run_arm A5_qmax0          abort -GGML_SYCL_SPARSE_FA_QMAX=0 "CONFIG ERROR"
run_arm A6_qmax9          abort -GGML_SYCL_SPARSE_FA_QMAX=9 "CONFIG ERROR"
run_arm A7_qmaxabc        abort -GGML_SYCL_SPARSE_FA_QMAX=abc "CONFIG ERROR"
run_arm A8_qmaxspace2     abort -GGML_SYCL_SPARSE_FA_QMAX=" 2" "CONFIG ERROR"
run_arm A9_qmax4_probe1   ok   -GGML_SYCL_SPARSE_FA_QMAX=4 -GGML_SYCL_FA_PROBE=1 "QMAX: 4$" "P008_FA_PROBE"
run_arm A10_probe9        abort -GGML_SYCL_FA_PROBE=9 "CONFIG ERROR"
run_arm A11_dbg4probe1    ok   -GGML_SYCL_SPARSE_FA_QMAX=4 -GGML_SYCL_FA_PROBE=1 -GGML_SYCL_SPARSE_FA_DEBUG=1 "QMAX: 4$" "P008_FA_PROBE"
NA=$(neo)
[ "$NB" = "$NA" ] || fail "NEO cache changed across smoke arms: [$NB] -> [$NA]"
say "result FAIL=$FAIL"; log "PHASE-C-DONE FAIL=$FAIL"
exit $FAIL
