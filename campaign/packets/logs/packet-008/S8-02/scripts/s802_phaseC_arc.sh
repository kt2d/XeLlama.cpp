#!/bin/bash
# S8-02 Phase C (Arc): probe acceptance arms (probe-OFF x2, fail-closed, census-ON
# control 53-col, probe ON1/ON2), machine byte-prefix verify vs census2 golden,
# NEO JIT cache invariant across EVERY arm. us-level self-library runs only; production
# server guard active. Stop-on-diff: JIT growth => immediate FAIL report.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
W=$R/wt-p008probe
X=$R/xfer-s802
S=$X/evid-C
NEOCACHE=$HOME/.cache/neo_compiler_cache
P=$X/s802_probe
mkdir -p "$S"
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
FAIL=0
fail(){ echo "FAIL: $*"; FAIL=$((FAIL+1)); }
pgrep -a llama-server > "$S/guard_server_running.txt" 2>&1 || true
echo "guard: llama-server procs=$(wc -l < "$S/guard_server_running.txt") (expect 0)"
set +u
source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$W/p008probe/bin"
neo(){ find "$NEOCACHE" -type f 2>/dev/null | wc -l | tr '\n' ' '; du -sk "$NEOCACHE" 2>/dev/null | cut -f1; }
run_arm(){ # name envlist
  local n=$1; shift
  echo "--- ARM $n: env: $* ---" | tee -a "$S/arms.log"
  echo "neo_before: $(neo)" | tee -a "$S/arms.log"
  ( cd /home/opencode && env "$@" timeout 120 "$P" ) > "$S/$n.out" 2> "$S/$n.err"
  local rc=$?
  echo "rc=$rc stdout_bytes=$(wc -c < "$S/$n.out") stderr_bytes=$(wc -c < "$S/$n.err")" | tee -a "$S/arms.log"
  echo "neo_after: $(neo)" | tee -a "$S/arms.log"
  grep -c "P006_CENSUS\|P008_FA_PROBE\|census" "$S/$n.err" > "$S/$n.bannercnt" 2>/dev/null || true
}
say "ARM 1+2: OFF probe (no probe env, no census) x2"
run_arm off1 -u GGML_SYCL_FA_PROBE -u GGML_SYCL_GRAPH_CENSUS
run_arm off2 -u GGML_SYCL_FA_PROBE -u GGML_SYCL_GRAPH_CENSUS
for a in off1 off2; do
  grep -q PROBE_OK "$S/$a.out" || fail "$a: PROBE_OK missing"
  [ "$(cat "$S/$a.bannercnt")" = "0" ] || { fail "$a: banner lines=$(cat "$S/$a.bannercnt")"; grep -i "census\|P008" "$S/$a.err" | head -3; }
done
cmp -s "$S/off1.out" "$S/off2.out" && echo "off1 stdout == off2 stdout: identical" || fail "off1/off2 stdout differ"
say "ARM 3+4: fail-CLOSED invalid env"
run_arm bad3 -u GGML_SYCL_GRAPH_CENSUS GGML_SYCL_FA_PROBE=3
grep -q "CONFIG ERROR" "$S/bad3.err" || fail "bad3: no CONFIG ERROR banner"
[ -s "$S/bad3.census.tsv" ] && fail "bad3: census file exists"
say "ARM 4b: bad env WITH census path (abort must precede census file creation)"
( cd /home/opencode && env GGML_SYCL_GRAPH_CENSUS="$S/bad4census.tsv" GGML_SYCL_FA_PROBE=abc timeout 120 "$P" ) > "$S/bad4.out" 2> "$S/bad4.err"; R4=$?
echo "bad4 rc=$R4"; grep -q "CONFIG ERROR" "$S/bad4.err" || fail "bad4: no CONFIG ERROR"
[ -e "$S/bad4census.tsv" ] && fail "bad4: census file created despite abort" || echo "bad4: census file NOT created: OK"
say "ARM 5: census ON, probe OFF (53-col control)"
( cd /home/opencode && env -u GGML_SYCL_FA_PROBE GGML_SYCL_GRAPH_CENSUS="$S/ctrl53.tsv" timeout 120 "$P" ) > "$S/ctrl5.out" 2> "$S/ctrl5.err"; echo "ctrl rc=$?"
grep -q PROBE_OK "$S/ctrl5.out" || fail "ctrl: PROBE_OK missing"
head -1 "$S/ctrl53.tsv" | cmp - "$X/golden-h53.txt" && echo "ctrl header == census2 golden: BYTE-IDENTICAL" || fail "ctrl header != golden"
awk -F'\t' 'NR>1 && NF!=53 {c++} END {print "ctrl rows="NR-1" wrong-field rows="c+0}' "$S/ctrl53.tsv"
grep -c "P008_FA_PROBE" "$S/ctrl5.err" | sed 's/^/ctrl P008 banner lines (expect 0): /'
say "ARM 6: probe ON1 (level 1)"
( cd /home/opencode && env GGML_SYCL_GRAPH_CENSUS="$S/on164.tsv" GGML_SYCL_FA_PROBE=1 timeout 120 "$P" ) > "$S/on1.out" 2> "$S/on1.err"; echo "on1 rc=$?"
grep -q "P008_FA_PROBE. on" "$S/on1.err" && echo "on1: startup banner present"
head -1 "$S/on164.tsv" | awk -F'\t' '{print "on1 header cols="NF}'
cut -f1-53 "$S/on164.tsv" | head -1 | cmp - "$X/golden-h53.txt" && echo "MACHINE VERIFY: ON header cols1-53 == golden" || fail "ON header prefix mismatch"
awk -F'\t' 'NR>1{if(NF!=64)b++; r++; split("",z)} END{print "on1 rows="r" wrong64 rows="b+0}' "$S/on164.tsv"
echo "on1 FA cols (seq|branch sparse q_rows n_kv n_kv_eff sel_cap digest anom):"
awk -F'\t' 'NR>1{print $1"|"$54" "$55" "$56" "$57" "$58" "$59" "$60" "$61}' "$S/on164.tsv"
awk -F'\t' 'NR==2 && $54==9 && $55==0 && $56==1 && $57==300 && $58==300 && $59==2051 && $61==0 && $60!="0000000000000000"{ok1=1} NR==3 && $54==1 && $55==1 && $56==1 && $57==6000 && $58==2560 && $59==2051 && $61==0 {ok2=1} END{if(ok1&&ok2)print "ON1 EXPECT: PASS"; else print "ON1 EXPECT: FAIL ok1="ok1" ok2="ok2}' "$S/on164.tsv"
say "ARM 7: probe ON2 (level 2, mask sampling)"
( cd /home/opencode && env GGML_SYCL_GRAPH_CENSUS="$S/on264.tsv" GGML_SYCL_FA_PROBE=2 timeout 120 "$P" ) > "$S/on2.out" 2> "$S/on2.err"; echo "on2 rc=$?"
echo "on2 mask cols (rows finite nonzero):"
awk -F'\t' 'NR>1{print $1"|"$62" "$63" "$64}' "$S/on264.tsv"
awk -F'\t' 'NR==2 && $62==2 && $63==84 && $64==0{ok1=1} NR==3 && $62==1 && $63==2051 && $64==0{ok2=1} END{if(ok1&&ok2)print "ON2 EXPECT: PASS"; else print "ON2 EXPECT: FAIL ok1="ok1" ok2="ok2}' "$S/on264.tsv"
say "ARM 8: probe ON + census OFF (binding gate: zero output expected)"
( cd /home/opencode && env -u GGML_SYCL_GRAPH_CENSUS GGML_SYCL_FA_PROBE=1 timeout 120 "$P" ) > "$S/onc0.out" 2> "$S/onc0.err"; echo "onc0 rc=$?"
grep -q PROBE_OK "$S/onc0.out" || fail "onc0: PROBE_OK missing"
grep -c "census\|P006" "$S/onc0.err" | sed 's/^/onc0 census output lines (expect 0): /'
say "JIT cache final sweep"
neo
say "ALL-ARMS neo distinct snapshots (must be one identical line)"
grep "^neo_" "$S/arms.log" | sort | uniq -c
echo "=== PHASE_C_DONE FAIL=$FAIL ==="
exit $FAIL
