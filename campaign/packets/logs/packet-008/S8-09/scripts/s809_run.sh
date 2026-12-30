#!/bin/bash
# S8-09 per-run driver (packet-008 W4: 108k matched speed gate, primary gate >=10%).
# usage: bash s809_run.sh <arm>
# arms (measured pair: env8 + census ON + probe L1 ON on BOTH arms; identical instrument load,
# the ONLY difference is GGML_SYCL_SPARSE_FA_QMAX):
#   w4_warm_gate        NON-measured window head: gate QMAX=4 + GGML_SYCL_SPARSE_FA_DEBUG=1.
#                       108k warm (page-in of the wide gather) + JIT steady record + DEBUG
#                       OVERFLOW=0 / q-coverage check at 108k gate ctx (Delta-2 precedent) AND
#                       the gate-mode C1 fail-safe on a REAL 108k TSV BEFORE any measured arm
#                       (the W3 Δ1 discovery path working as designed). JIT before=canon,
#                       after=steady recorded. greedy sha soft (verdict-only).
#   w4_k108_base        MEASURED matched base (QMAX unset = legacy gate). greedy sha HARD
#                       (D6 chain to the S7-03/S8-04 108k genealogy a2433232..f3df72 ->
#                       deviation = stop-report, dispatch-mandated).
#   w4_k108_gate        MEASURED matched gate (QMAX=4). greedy sha SOFT: a mismatch is routed
#                       to the README sec.5-1 base-replay control by the BATCH (neither NO-GO
#                       nor accept at this point; CR carry 1 / owner F-02 ruling).
#   w4_k108_base_replay in-window control run (batch triggers ONLY on gate-arm sha mismatch;
#                       same window, same binary, QMAX unset -- README sec.5-1 canonical triage).
# No needle/short arms in W4 (window saving: needles 3/3 already closed at W3; short is
# structurally OFF at every q and closed at W3 too).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S809DIR=${S809DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s809}
source "$SELF_DIR/s809_lib.sh"
RUN=${1:?usage: s809_run.sh ARM}
CURRENT_RUN=$RUN
s809_setvars; s809_env8
# instrument env hygiene: always start from unset, then arm-specific exports below
# (CR-S807-07: arm-scoped env only -- this script IS the arm process, nothing leaks).
unset GGML_SYCL_FA_PROBE 2>/dev/null || true
unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true
unset GGML_SYCL_SPARSE_FA_QMAX 2>/dev/null || true
unset GGML_SYCL_SPARSE_FA_DEBUG 2>/dev/null || true

case "$RUN" in
  w4_warm_gate)      variant=dflash; qmax=4; debug=1; probe=1; census=1; fixture=$FIX108; npred=32
                      greedy_mode=soft; gate_mode=gate; jit_kind=warm
                      base_sha=$SHA_BASE_K108; base_src="S7-03/S8-04 k108 lineage (warm arm: verdict-only)"
                      hard=2400; stall=600; reqto=1500 ;;
  w4_k108_base)      variant=dflash; qmax=0; debug=0; probe=1; census=1; fixture=$FIX108; npred=32
                      greedy_mode=hard; gate_mode=base; jit_kind=steady
                      base_sha=$SHA_BASE_K108; base_src="packet-007/S7-03 k108_* requests.jsonl (4 runs identical), reproduced by S8-04 4/4 arms, seed 1234, npred 32, prompt 109158"
                      hard=2400; stall=600; reqto=1500 ;;
  w4_k108_gate)      variant=dflash; qmax=4; debug=0; probe=1; census=1; fixture=$FIX108; npred=32
                      greedy_mode=soft; gate_mode=gate; jit_kind=steady
                      base_sha=$SHA_BASE_K108; base_src="matched partner w4_k108_base (D5-2 exact-match discipline; mismatch -> README sec.5-1 control)"
                      hard=2400; stall=600; reqto=1500 ;;
  w4_k108_base_replay) variant=dflash; qmax=0; debug=0; probe=1; census=1; fixture=$FIX108; npred=32
                      greedy_mode=soft; gate_mode=base; jit_kind=steady
                      base_sha=$SHA_BASE_K108; base_src="README sec.5-1 control replay (QMAX unset, same window, same binary)"
                      hard=2400; stall=600; reqto=1500 ;;
  *) bad "unknown arm $RUN" ;;
esac

OD=$S809DIR/runs/$RUN
if [ -e "$OD" ]; then
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  mv "$OD" "$OD.superseded-$TS" && L "superseded existing $OD -> $OD.superseded-$TS"
fi
mkdir -p "$OD"

guards; modules; bin_check
FIXSHA=$(fixture_check "$fixture" "$FIX108_SHA_EXPECT")
L "fixture MATCH ($fixture)"

if [ "$census" = 1 ]; then
  CTSV=$CEDIR/$RUN.tsv
  [ -e "$CTSV" ] && bad "census TSV pre-exists (would mix rows): $CTSV"
  cdesc="census ON: GGML_SYCL_GRAPH_CENSUS=$CTSV"
else
  cdesc="census OFF"
fi
[ "$probe" = 1 ] && pdesc="level 1 (measured-arms canon; mask columns must stay 0 -- C4)"
if [ "$qmax" = 4 ]; then export GGML_SYCL_SPARSE_FA_QMAX=4; qdesc="4 = relaxed multi-row gate (2..4 ride)"; else qdesc="unset -> 1 = exact legacy Q==1 gate (D6 base arm)"; fi
[ "$debug" = 1 ] && export GGML_SYCL_SPARSE_FA_DEBUG=1
export GGML_SYCL_FA_PROBE=1
export GGML_SYCL_GRAPH_CENSUS=$CTSV
conditions "$RUN" "$variant" "$qdesc" "$pdesc" "$cdesc" "$fixture sha256=$FIXSHA" "$OD"

jit_check "$OD" before "$jit_kind"
PC_B=$(pcache_kb); L "page cache before load: buff/cache=${PC_B} kB"
# effective-env dump (same libs, same arm env, GPU idle, census env removed) BEFORE server launch
qmax_dump_evidence "$OD"
# Delta-3/C5: the EFFECTIVE value is recorded per arm (arm-scoped env, never a global export)
if [ "$qmax" = 4 ]; then
  grep -q 'GGML_SYCL_SPARSE_FA_QMAX: 4' "$OD/qmax_dump.txt" || bad "$RUN: effective dump lacks QMAX: 4"
else
  grep -q 'GGML_SYCL_SPARSE_FA_QMAX: 1' "$OD/qmax_dump.txt" || bad "$RUN: effective dump lacks QMAX: 1 (unset parse)"
fi
# env8 mechanical check on the EFFECTIVE parsed values (C5 lesson: a missing SPARSE_FA=1 silently kills sparse)
for pair in 'GGML_SYCL_SPARSE_FA: 1$' 'GGML_SYCL_FA_DPAS_SG8: 1$' 'GGML_SYCL_SPARSE_FA_PREFILL: 32$' 'GGML_SYCL_FA_ONEDNN: 0$' 'GGML_SYCL_DPAS_GEMM: 0$'; do
  grep -Eq "$pair" "$OD/qmax_dump.txt" || bad "$RUN: effective dump lacks env8 value /$pair/"
done

L "==== $RUN START variant=$variant qmax=$qmax debug=$debug probe=$probe npred=$npred"
tl "$RUN start variant=$variant qmax=$qmax debug=$debug npred=$npred fixture_sha=${FIXSHA:0:16}"
start_server "$variant" "$OD/server.log"
vram_poll_start "$OD/vram_poll.tsv"
vram > "$OD/vram_postload.txt"; L "vram post-load: $(cat "$OD/vram_postload.txt")"
echo "$(date -u +%FT%T.%3NZ) $RUN vram_postload $(cat "$OD/vram_postload.txt") pagecache_kb=$(pcache_kb)" >> "$TL"
REC=$OD/requests.jsonl
t0=$SECONDS
start_monitor "$OD" "$hard" "$stall" "${CTSV:-}"
tl "$RUN request_send npred=$npred"
PORT="$PORT" REC="$REC" NEEDLE_CODE="" timeout "$reqto" python3 "$ASK" "$RUN" comp "$fixture" "$npred" false 1234 0
rc=$?
tl "$RUN request_done rc=$rc wall_total_s=$((SECONDS - t0))"
L "request rc=$rc wall_total_s=$((SECONDS - t0))"
vram_poll_stop
stop_monitor
stop_server
jit_check "$OD" after "$jit_kind"

# ---- evidence extraction ----
log=$OD/server.log
p006c=$(grep -c '\[P006_CENSUS\]' "$log" 2>/dev/null || true); p006c=${p006c:-0}
p008c=$(grep -c 'P008_FA_PROBE' "$log" 2>/dev/null || true); p008c=${p008c:-0}
[ "$p006c" != 0 ] || bad "$RUN: census banner missing although census ON"
[ "$p008c" != 0 ] || bad "$RUN: probe startup banner missing although probe ON"
[ -f "$CTSV" ] || bad "$RUN: census TSV missing: $CTSV"
rows=$(( $(wc -l < "$CTSV") - 1 ))
cols=$(head -1 "$CTSV" | awk -F'\t' '{print NF}')
[ "$cols" = 64 ] || bad "$RUN: census TSV cols=$cols != 64"
L "census evidence: rows=$rows cols=$cols p006lines=$p006c p008lines=$p008c"
{ echo "banner_lines_p006=$p006c banner_lines_p008=$p008c"; echo "tsv=$CTSV"; echo "rows=$rows"; echo "cols=$cols"; sha256sum "$CTSV" | sed 's/^/sha256:/'; } > "$OD/census_on_evidence.txt"
# gate: BYTE-IDENTICAL copy of s808_c1_gate.sh (dual mode; gate mode = Delta-1 legal-pair table
# {q1:{1,2},q2:{1,8},q3:{1,9},q4:{1,9}} + sparse&{4,5,6,7} FATAL + sparse&(4<q<32) FATAL;
# base mode = S8-04 canon byte-exact incl. gate-leak FATAL). OUT-OF-TABLE ride => STOP.
bash "$SELF_DIR/s808_c1_gate.sh" "$CTSV" "$gate_mode" > "$OD/c1_gate.txt" 2>&1
grc=$?
echo "gate_rc=$grc mode=$gate_mode" >> "$OD/c1_gate.txt"
if [ "$grc" != 0 ]; then
  tl "$RUN C1_C4_GATE_STOP rc=$grc"
  bad "$RUN: C1/C4 in-run gate STOP (see $OD/c1_gate.txt) -- batch must not proceed"
fi

if [ "$debug" = 1 ]; then
  debug_evidence "$RUN" "$OD" "$log"
  if [ "$RUN" = w4_warm_gate ]; then
    # ride coverage at 108k (CR carry 3): the 108k verify corpus produces q=4 rounds x11 + one
    # fully-rejected q=1 round (S8-04 measured: 176 dense q4 rows/dev = 11x16 + 16 q1 rows).
    # REQUIRE q=4 rides; q=1 legacy-leg presence recorded (expected 32 = 16x2 dev); q=2/3 presence
    # recorded only (absent in this corpus by the acceptance pattern -- NOT a failure).
    grep -Eq "^q=4 " "$OD/debug_evidence.txt" || { grep -E '^q=[0-9]+ ' "$OD/debug_evidence.txt" | head -5; bad "$RUN: ride coverage: no q=4 sparse rows in DEBUG warm arm (gate not riding at 108k? STOP before measured arms)"; }
    tl "$RUN ride_coverage q4=OK q1=$(grep -cE '^q=1 ' "$OD/debug_evidence.txt" || true) q2=$(grep -cE '^q=2 ' "$OD/debug_evidence.txt" || true) q3=$(grep -cE '^q=3 ' "$OD/debug_evidence.txt" || true)"
  fi
fi

if [ "$greedy_mode" != none ]; then
  greedy_check "$RUN" "$OD" "$base_sha" "$base_src" "$greedy_mode"
fi

grep -E 'draft acceptance' "$log" > "$OD/acceptance_lines.txt" || true
L "acceptance lines: $(wc -l < "$OD/acceptance_lines.txt") (last: $(tail -1 "$OD/acceptance_lines.txt" | cut -c1-120))"
grep -c -E 'GGML_ASSERT|UR_RESULT_ERROR' "$log" 2>/dev/null | sed 's/^/assert_or_UR=/' | tee "$OD/assert_scan.txt"
gzip -kf "$log"
guards
tl "$RUN end rc=$rc"
L "==== $RUN END rc=$rc"
exit $rc
