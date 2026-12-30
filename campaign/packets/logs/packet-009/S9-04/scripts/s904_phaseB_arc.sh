#!/bin/bash
# [TAG_P009] S9-04 phaseB (Arc): host unit suite + device micro-smoke arms + OFF
# inertness + rc=134 fail-CLOSED arms against the real library via the smoke binary.
# No model, no llama-server contact. JIT deltas around smoke arms are recorded and
# DISCLOSED (the build-level JIT=diff-0 acceptance is phaseA's own check).
set -u
W=/mnt/nvme/XeLlama.cpp/.packet002/wt-p009probe
X=/mnt/nvme/XeLlama.cpp/.packet002/xfer-s904
S=$X/evid-B
B=p009probe
mkdir -p "$S"
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
FAIL=0
fail(){ echo "FAIL: $*"; FAIL=$((FAIL+1)); }
NEOCACHE=$HOME/.cache/neo_compiler_cache
neo(){ find "$NEOCACHE" -type f 2>/dev/null | wc -l | tr '\n' ' '; du -sk "$NEOCACHE" 2>/dev/null | cut -f1; }
set +u
source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$W/$B/bin"

say "guards"
pgrep -a llama-server > "$S/guard_server_running.txt" 2>&1 || true
echo "guard: llama-server procs=$(wc -l < "$S/guard_server_running.txt") (expect 0)"

say "host unit suite (p009_probe/build_test.sh)"
( cd "$W" && BUILD_DIR=$B bash p009_probe/build_test.sh "$W" "$S/unit.txt" ) \
  && log "unit suite rc=0" || { fail "unit suite"; tail -30 "$S/unit.txt"; }

say "build s904_smoke (links the BUILT libggml/libggml-sycl)"
icpx -std=c++17 -O1 -fsycl "$W/p009_probe/probe/s904_smoke.cpp" \
  -I "$W/ggml/include" \
  -L "$W/$B/bin" -Wl,-rpath,"$W/$B/bin" \
  -lggml -lggml-base -pthread -o "$X/s904_smoke" 2>&1 | tee "$S/smoke_compile.log"
[ -x "$X/s904_smoke" ] || { fail "smoke compile"; exit 1; }

run_smoke(){ # name [extra env...]  - census+sub paths fixed per name, P009 defaults OFF
  local n=$1; shift
  local ct="$S/$n-census.tsv" st="$S/$n-sub.tsv"
  rm -f "$ct" "$st"
  echo "--- SMOKE $n: extra env: $* ---" | tee -a "$S/arms.log"
  local pre; pre="$(neo)"
  ( cd /home/opencode && env GGML_SYCL_GRAPH_CENSUS="$ct" "$@" timeout 180 "$X/s904_smoke" ) > "$S/$n.out" 2> "$S/$n.err"
  local rc=$?
  local post; post="$(neo)"
  local rows=0; [ -e "$ct" ] && rows=$(( $(wc -l < "$ct") - 1 ))
  echo "  rc=$rc census_rows=$rows sub_exists=$([ -e "$st" ] && echo yes || echo no) neo_pre=[$pre] neo_post=[$post]" | tee -a "$S/arms.log"
}

say "SMOKE off-arm (no P009 env): census rows written, sub stream must NOT exist"
run_smoke off
grep -q SMOKE_OK "$S/off.out" || fail "off arm not SMOKE_OK"
[ -e "$S/off-sub.tsv" ] && fail "off arm created a sub stream"

say "SMOKE sub-arm: sub lines + CHK self-check; zero skip lines"
run_smoke sub P009_CPY_SPLIT="$S/sub-sub.tsv"
grep -q SMOKE_OK "$S/sub.out" || fail "sub arm not SMOKE_OK"
grep -c "^P009_SUB" "$S/sub-sub.tsv" | xargs echo "sub lines:"
grep "^P009_CHK" "$S/sub-sub.tsv" > "$S/sub-chk.txt"
awk -F'\t' '{ if ($3!=$4 || $5!=$6 || $7!=$8) { print "SELFCHECK MISMATCH: " $0; bad=1 } } END { if (bad) exit 1; print "CHK self-check OK ("NR" rows)" }' "$S/sub-chk.txt" | tee -a "$S/arms.log" || fail "CHK self-check"
echo "skip lines (expect 0): $(grep -c '^P009_SKIP' "$S/sub-sub.tsv")" | tee -a "$S/arms.log"

say "SMOKE skip1-arm: P1 skip lines appear ONLY after the TOP_K row (B1 gating)"
run_smoke skip1 P009_CPY_SPLIT="$S/skip1-sub.tsv" P009_SKIP=1
grep -q SMOKE_OK "$S/skip1.out" || fail "skip1 arm not SMOKE_OK"
{
  echo "skip1 skip lines: $(grep -c '^P009_SKIP' "$S/skip1-sub.tsv") (expect 1: gdn cpy on 2nd graphA run)"
  echo "skip1 skip line seqs (must be > top_k row seq): $(grep '^P009_SKIP' "$S/skip1-sub.tsv" | cut -f2)"
  echo "top_k row seqs: $(awk -F'\t' 'NR==1{for(i=1;i<=NF;i++) if($i=="seq") c=i} $30>0 {print $c}' "$S/skip1-census.tsv" | tr '\n' ' ')"
} | tee "$S/skip1-report.txt"

say "SMOKE skip2-arm: P1+P2+P3 skip lines after arming"
run_smoke skip2 P009_CPY_SPLIT="$S/skip2-sub.tsv" P009_SKIP=2
grep -q SMOKE_OK "$S/skip2.out" || fail "skip2 arm not SMOKE_OK"
echo "skip2 skip lines: $(grep -c '^P009_SKIP' "$S/skip2-sub.tsv") (expect 3)" | tee -a "$S/arms.log"

say "SMOKE census-column invariance: off-arm census header must equal p008-fa-meas census (64-col armed / p009 adds NO columns)"
head -1 "$S/off-census.tsv" | awk -F'\t' '{print "census columns in p009 off-arm header:", NF}' | tee -a "$S/arms.log"

say "fail-CLOSED arms (abort BEFORE any census/sub file creation)"
badarm(){ # name census_env_flag env...
  local n=$1; shift
  rm -f "$S/$n-census.tsv" "$S/$n-sub.tsv"
  ( cd /home/opencode && env "$@" timeout 120 "$X/s904_smoke" ) > "$S/$n.out" 2> "$S/$n.err"
  local rc=$?
  local cf=not-created; { [ -e "$S/$n-census.tsv" ] || [ -e "$S/$n-sub.tsv" ]; } && cf=created
  echo "$n rc=$rc files=$cf (expect rc=134 not-created)" | tee -a "$S/arms.log"
  [ "$rc" = "134" ] || fail "$n rc=$rc != 134"
  [ "$cf" = "not-created" ] || fail "$n created files before abort"
  grep -q "CONFIG ERROR" "$S/$n.err" || fail "$n missing CONFIG ERROR banner"
}
CEN="GGML_SYCL_GRAPH_CENSUS=$S/badX-census.tsv"   # per-arm names reuse pattern below
badarm bad1 -u P009_CPY_SPLIT GGML_SYCL_GRAPH_CENSUS="$S/bad1-census.tsv" P009_SKIP=1
badarm bad2 -u GGML_SYCL_GRAPH_CENSUS P009_CPY_SPLIT="$S/bad2-sub.tsv"
badarm bad3 GGML_SYCL_GRAPH_CENSUS="$S/bad3-census.tsv" P009_CPY_SPLIT="$S/bad3-sub.tsv" P009_SKIP=3
badarm bad4 GGML_SYCL_GRAPH_CENSUS="$S/bad4-census.tsv" P009_CPY_SPLIT="$S/bad4-sub.tsv" P007_ABLATE=copy
badarm bad5 GGML_SYCL_GRAPH_CENSUS="$S/bad5-census.tsv" P009_CPY_SPLIT="/nonexistent-dir-s904/sub.tsv"
# bad1/bad3/bad4 create census path via env but the abort must precede opening it:
for n in bad1 bad3 bad4 bad5; do
  rm -f "$S/$n-census.tsv" "$S/$n-sub.tsv"   # cleanup of any created empty files AFTER assertions above already failed if created
done

echo
echo "phaseB FAIL=$FAIL"
exit $FAIL
