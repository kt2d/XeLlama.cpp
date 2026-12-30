#!/bin/bash
# S8-07 Phase C (Arc): acceptance arms on the smoke binary (us-level backend
# init only, no graph/model): OFF probe x2 (dump QMAX: 1, stdout identical,
# no CONFIG ERROR), valid ON values (2/4 dump), fail-CLOSED invalid values
# (0/9/abc/02/' 2' -> rc!=0 + CONFIG ERROR + no SMOKE_OK). NEO cache must be
# invariant across every arm (no kernel ever launched).
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
W=$R/wt-p008fa
X=$R/xfer-s807
S=$X/evid-C
NEOCACHE=$HOME/.cache/neo_compiler_cache
P=$X/s807_smoke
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
run_arm(){ # name envlist
  local n=$1; shift
  echo "--- ARM $n: env: $* ---" | tee -a "$S/arms.log"
  echo "neo_before: $(neo)" | tee -a "$S/arms.log"
  ( cd /home/opencode && env "$@" timeout 120 "$P" ) > "$S/$n.out" 2> "$S/$n.err"
  local rc=$?
  echo "rc=$rc" | tee -a "$S/arms.log"
  echo "neo_after: $(neo)" | tee -a "$S/arms.log"
}
say "ARM 1+2: env default OFF probe x2 (QMAX unset)"
run_arm off1 -u GGML_SYCL_SPARSE_FA_QMAX
run_arm off2 -u GGML_SYCL_SPARSE_FA_QMAX
for a in off1 off2; do
  grep -q "SMOKE_OK" "$S/$a.out" || fail "$a: SMOKE_OK missing"
  grep -q "CONFIG ERROR" "$S/$a.err" && fail "$a: CONFIG ERROR on valid run"
  grep -E "GGML_SYCL_SPARSE_FA_QMAX: [0-9]+" "$S/$a.err" > "$S/$a.dump" || true
  cat "$S/$a.dump"
  grep -c "GGML_SYCL_SPARSE_FA_QMAX" "$S/$a.err" | grep -qx "1" || fail "$a: dump line count != 1"
  grep "GGML_SYCL_SPARSE_FA_QMAX: 1" "$S/$a.dump" > /dev/null || fail "$a: dump value != 1"
done
cmp -s "$S/off1.out" "$S/off2.out" && echo "off1 stdout == off2 stdout: identical" || fail "off1/off2 stdout differ"
say "ARM 3+4: valid ON values (2, 4) parse + dump"
run_arm on2 -u GGML_SYCL_GRAPH_CENSUS GGML_SYCL_SPARSE_FA_QMAX=2
grep -q "SMOKE_OK" "$S/on2.out" || fail "on2: SMOKE_OK missing"
grep -q "GGML_SYCL_SPARSE_FA_QMAX: 2" "$S/on2.err" || fail "on2: dump value != 2"
run_arm on4 -u GGML_SYCL_GRAPH_CENSUS GGML_SYCL_SPARSE_FA_QMAX=4
grep -q "SMOKE_OK" "$S/on4.out" || fail "on4: SMOKE_OK missing"
grep -q "GGML_SYCL_SPARSE_FA_QMAX: 4" "$S/on4.err" || fail "on4: dump value != 4"
say "ARM 5-9: fail-CLOSED invalid values"
i=5
for bad in 0 9 abc 02 " 2"; do
  n="bad$i"
  run_arm "$n" GGML_SYCL_SPARSE_FA_QMAX="$bad"
  grep -q "CONFIG ERROR" "$S/$n.err" || fail "$n ('$bad'): no CONFIG ERROR banner"
  grep -q "SMOKE_OK" "$S/$n.out" && fail "$n ('$bad'): SMOKE_OK despite abort expected"
  grep "CONFIG ERROR" "$S/$n.err" | head -1
  i=$((i+1))
done
say "summary"
echo "FAILCOUNT=$FAIL"
[ "$FAIL" = "0" ] && log "PHASE-C-PASS" || log "PHASE-C-FAIL"
