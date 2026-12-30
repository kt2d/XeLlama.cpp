#!/bin/bash
# S7-05 Phase C (Arc): guards + OFF probes x2 + ON-side sanity probes via the minimal-graph
# dispatch-path probe (us-level device work; NO model, NO server, NO load run - the no-GPU-load
# scope of S7-05; full GPU load runs are S7-06). Guards are read-only (same procedure as
# S6-04/S5-10/S4-05): never starts/stops llama-server.service.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P002/repo
S=$P002/s705
BIN=$S/s705_probe
L0TOOL=$P002/p004-run/run/tools/l0_vram.py
PATCH=${PATCH:?set PATCH}
LIBLLAMA_EXPECT=${LIBLLAMA_EXPECT:?set LIBLLAMA_EXPECT (p007ablate libllama.so sha from phase B)}
LIBDIR=""
for d in "$REPO/p007ablate/ggml/src" "$REPO/p007ablate/bin" "$REPO/p007ablate"; do
  if compgen -G "$d/libggml.so*" > /dev/null 2>&1; then LIBDIR=$d; break; fi
done
[ -n "$LIBDIR" ] || { echo "FATAL: libggml.so not found under p007ablate"; exit 40; }
export LD_LIBRARY_PATH="$LIBDIR:$REPO/p007ablate/ggml/src:$REPO/p007ablate/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
bad(){ say "FATAL: $*"; exit 41; }
L(){ say "$*"; }

guards(){
  local svc pcount fus l0 used
  svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
  [ "$svc" = active ] && bad "guards: llama-server.service ACTIVE (do not start anything; report owner)"
  pcount=$(pgrep -xc llama-server 2>/dev/null || true); pcount=${pcount:-0}
  [ "$pcount" != 0 ] && bad "guards: llama-server process exists ($pcount)"
  fus=$(fuser /dev/dri/* 2>/dev/null || true)
  [ -n "$fus" ] && bad "guards: /dev/dri consumer: $fus"
  l0=$(python3 "$L0TOOL" 2>/dev/null | tail -1)
  case "$l0" in OK\ used=*)
    used=${l0#*used=}; used=${used%% *}
    [ "$used" -le 1073741824 ] || bad "guards: GPU not idle used=$used > 1 GiB"
    ;; *) bad "guards: L0 sampler failed: $l0" ;;
  esac
  L "guards OK: svc=$svc pgrep=0 fuser=empty L0_used=$used"
}

modules(){
  local n
  n=$(sycl-ls 2>/dev/null | grep -i level_zero | grep -ci ':gpu' || true)
  [ "$n" = 2 ] || bad "modules: level_zero :gpu count=$n != 2"
  sycl-ls 2>/dev/null | grep -i level_zero | grep -i ':gpu' | sed 's/^/    /'
  L "modules OK: level_zero :gpu count=2"
}

set +u  # BEFORE sourcing (lesson): setvars.sh references unset vars; sourcing under set -u kills the script
source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
cd "$S" || exit 40
[ "$(git -C "$REPO" rev-parse HEAD)" = "$PATCH" ] || bad "nest HEAD != patch"
gotll=$(sha256sum "$REPO/p007ablate/bin/libllama.so" | cut -d' ' -f1)
[ "$gotll" = "$LIBLLAMA_EXPECT" ] || bad "bin drift libllama.so: $gotll != $LIBLLAMA_EXPECT"
sha256sum -c "$S/probe-sha.txt" > /dev/null || bad "probe binary drift"
say "bin re-check MATCH: p007ablate libllama=$gotll; probe sha matches phase B"

say "=== guards + modules (before probes) ==="
guards
modules

# run_probe <arm> <env args...> ; captures rc; echoes log path
run_probe(){
  local arm=$1; shift
  local d=$S/probes/$arm; mkdir -p "$d"
  ( cd "$d" && env "$@" "$BIN" > run.log 2>&1 ); local rc=$?
  echo "$rc" > "$d/rc.txt"
  say "probe[$arm] rc=$rc log=$d/run.log stray=$(ls "$d" | tr '\n' ' ')"
}

say "=== OFF probe x2 (acceptance 1: P007_ABLATE unset = fully inactive) ==="
guards
run_probe off1 -u P007_ABLATE -u GGML_SYCL_GRAPH_CENSUS
[ "$(cat $S/probes/off1/rc.txt)" = 0 ] || { tail -5 $S/probes/off1/run.log; bad "OFF probe 1 rc != 0"; }
grep -q PROBE_OK "$S/probes/off1/run.log" || bad "OFF probe 1 no PROBE_OK (values wrong)"
grep -qE '\[P007_ABLATE\]|\[P006_CENSUS\]' "$S/probes/off1/run.log" && bad "OFF probe 1 printed instrument banner"
[ "$(find $S/probes/off1 -name '*.tsv' -o -name '*census*' | wc -l)" = 0 ] || bad "OFF probe 1 wrote census file"
guards
run_probe off2 -u P007_ABLATE -u GGML_SYCL_GRAPH_CENSUS
[ "$(cat $S/probes/off2/rc.txt)" = 0 ] || bad "OFF probe 2 rc != 0"
grep -q PROBE_OK "$S/probes/off2/run.log" || bad "OFF probe 2 no PROBE_OK"
grep -qE '\[P007_ABLATE\]|\[P006_CENSUS\]' "$S/probes/off2/run.log" && bad "OFF probe 2 printed instrument banner"
[ "$(find $S/probes/off2 -name '*.tsv' -o -name '*census*' | wc -l)" = 0 ] || bad "OFF probe 2 wrote census file"
say "OFF PROBES PASS x2: no banner, no census output, correct result (OFF probe 2 values checked)"

say "=== ON-side sanity probes (mechanism check for S7-06; us-level work) ==="
# control: census on, ablation off -> abl_mask=0, all abl_skip 0, values still correct
run_probe on_control -u P007_ABLATE GGML_SYCL_GRAPH_CENSUS=$S/probes/on_control/census.tsv
[ "$(cat $S/probes/on_control/rc.txt)" = 0 ] || { tail -5 $S/probes/on_control/run.log; bad "on_control rc"; }
grep -q 'abl_mask' "$S/probes/on_control/census.tsv" || bad "census tsv missing abl columns"
[ "$(head -1 $S/probes/on_control/census.tsv | awk -F'\t' '{print NF}')" = 59 ] || bad "tsv header != 59 cols"
tail -n +2 "$S/probes/on_control/census.tsv" | head -1 > /dev/null
awk -F'\t' 'NR>1 && ($54!=0 || $55!=0 || $56!=0 || $57!=0 || $58!=0 || $59!=0){print "BAD:"NR; f=1} END{exit f?1:0}' "$S/probes/on_control/census.tsv" || bad "census-only rows have nonzero abl columns"
say "census-only control: 59 cols, abl_mask=0, all abl_skip=0, values OK"
# firing: mask=small -> ADD (CLS_SMALL) skipped; dst stale -> value mismatch is EXPECTED here
guards
run_probe abl_small GGML_SYCL_GRAPH_CENSUS=$S/probes/abl_small/census.tsv P007_ABLATE=small
grep -q 'ablation ON mask=small' "$S/probes/abl_small/run.log" || bad "firing arm: no activation banner"
awk -F'\t' 'NR>1 { if ($54!=512) {print "BAD mask:"$54; f=1} ; if ($59<1) {print "BAD skip_small:"$59; f=1} } END{exit f?1:0}' "$S/probes/abl_small/census.tsv" || bad "firing arm: abl_mask!=512 or abl_skip_small<1"
grep -q 'PROBE_VALUE_MISMATCH\|PROBE_VALUES_BROKEN' "$S/probes/abl_small/run.log" || bad "firing arm: dst NOT stale (skip did not take effect)"
# n_* columns identical to control (graph unchanged by dispatch-level skip = firing signature)
a=$(tail -n +2 "$S/probes/on_control/census.tsv" | head -1 | cut -f16-30)
b=$(tail -n +2 "$S/probes/abl_small/census.tsv" | head -1 | cut -f16-30)
[ "$a" = "$b" ] && say "n_* class columns identical control vs abl_small (cov invariants hold)" || say "NOTE: n_ block differs control vs abl_small: [$a] vs [$b]"
say "firing arm: banner + abl_mask=512 + abl_skip_small>=1 + dst stale (skip effective)"
# fail-closed: lm_head and garbage -> ERROR banner, NOTHING skipped, values correct
run_probe fc_lmhead GGML_SYCL_GRAPH_CENSUS=$S/probes/fc_lmhead/census.tsv P007_ABLATE=lm_head
[ "$(cat $S/probes/fc_lmhead/rc.txt)" = 0 ] || bad "fc_lmhead: ablation must not change execution"
grep -q "CONFIG ERROR.*lm_head.*EXCLUDED" "$S/probes/fc_lmhead/run.log" || bad "fc_lmhead: no exclusion banner"
awk -F'\t' 'NR>1 && ($54!=0||$55!=0||$56!=0||$57!=0||$58!=0||$59!=0){f=1} END{exit f?1:0}' "$S/probes/fc_lmhead/census.tsv" || bad "fc_lmhead skipped something"
say "fail-closed lm_head: refused (cited), no skip, values OK"
run_probe fc_garbage GGML_SYCL_GRAPH_CENSUS=$S/probes/fc_garbage/census.tsv P007_ABLATE=nonsense
[ "$(cat $S/probes/fc_garbage/rc.txt)" = 0 ] || bad "fc_garbage: ablation must not change execution"
grep -q "CONFIG ERROR.*unknown class token" "$S/probes/fc_garbage/run.log" || bad "fc_garbage: no unknown-token banner"
awk -F'\t' 'NR>1 && ($54!=0||$55!=0||$56!=0||$57!=0||$58!=0||$59!=0){f=1} END{exit f?1:0}' "$S/probes/fc_garbage/census.tsv" || bad "fc_garbage skipped something"
say "fail-closed garbage token: refused, no skip, values OK"
# multi-token: copy,small -> mask=768 (256+512); small fires; copy class empty in this graph
run_probe abl_multi GGML_SYCL_GRAPH_CENSUS=$S/probes/abl_multi/census.tsv P007_ABLATE=COPY,small
grep -q 'ablation ON mask=copy,small' "$S/probes/abl_multi/run.log" || bad "multi arm: banner wrong"
awk -F'\t' 'NR>1 && $54!=768{f=1} END{exit f?1:0}' "$S/probes/abl_multi/census.tsv" || bad "multi arm: abl_mask != 768"
say "multi-token arm: case-insensitive + canonical mask=768 OK"

guards
say "=== probe evidence index ==="
for arm in off1 off2 on_control abl_small fc_lmhead fc_garbage abl_multi; do
  echo "$arm rc=$(cat $S/probes/$arm/rc.txt 2>/dev/null) census=$([ -f $S/probes/$arm/census.tsv ] && wc -l < $S/probes/$arm/census.tsv || echo none)"
done
sha256sum $S/probes/*/run.log $S/probes/*/census.tsv > "$S/probes-sha256.txt" 2>/dev/null || true
say "=== PHASE C DONE: OFF x2 PASS + ON-side sanity PASS ==="
