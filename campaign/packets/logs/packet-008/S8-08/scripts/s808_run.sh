#!/bin/bash
# S8-08 per-run driver (packet-008 W3: correctness 3 points + 40k matched speed gate).
# usage: bash s808_run.sh <arm>
# arms (all: env8 + census ON + probe L1 ON; identical instrument load on BOTH arms of the
# matched pair, the ONLY difference is GGML_SYCL_SPARSE_FA_QMAX; needle/dump per arm):
#   w3_warm_dbg_gate  NON-measured window head (CR carry 2 + 3 folded): gate QMAX=4 +
#                     GGML_SYCL_SPARSE_FA_DEBUG=1. Absorbs the declared JIT +1 (union kernel
#                     first ride) + first-gather page-in; OVERFLOW=0 + q-ride coverage checked
#                     HERE before any measured arm. JIT: before=canon, after=steady recorded.
#   w3_k40_dbg_base   non-measured DEBUG base twin (QMAX unset): per-call (n_kv,h_cnt)
#                     selection-count sequence for the D5-1 cross-arm comparison.
#   w3_k40_base       MEASURED matched base (QMAX unset = legacy gate). greedy sha HARD
#                     (D6 chain to S7 genealogy -> deviation = stop-report, CR carry 4).
#   w3_k40_gate       MEASURED matched gate (QMAX=4). greedy sha SOFT: a mismatch is routed
#                     to the README sec.5-1 base-replay control by the BATCH (neither NO-GO
#                     nor accept at this point; CR carry 1).
#   w3_k40_base_replay in-window control run (batch triggers ONLY on gate-arm sha mismatch).
#   w3_short_base/_gate short regression pair (structurally OFF at every q -> sha HARD both).
#   w3_needle_gate    needle 3 arms (S-05 geometry) at gate: anomaly band early-long included.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S808DIR=${S808DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s808}
source "$SELF_DIR/s808_lib.sh"
RUN=${1:?usage: s808_run.sh ARM}
CURRENT_RUN=$RUN
s808_setvars; s808_env8
# instrument env hygiene: always start from unset, then arm-specific exports below
unset GGML_SYCL_FA_PROBE 2>/dev/null || true
unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true
unset GGML_SYCL_SPARSE_FA_QMAX 2>/dev/null || true
unset GGML_SYCL_SPARSE_FA_DEBUG 2>/dev/null || true

case "$RUN" in
  w3_warm_dbg_gate)   variant=dflash; qmax=4; debug=1; probe=1; census=1; fixture=$FIX40;    npred=32
                      greedy_mode=soft; gate_mode=gate; jit_kind=warm
                      base_sha=$SHA_BASE_K40; base_src="S8-03 w1_k40_* requests.jsonl lineage (warm arm: verdict-only)"
                      hard=1200; stall=420; reqto=600 ;;
  w3_k40_dbg_base)    variant=dflash; qmax=0; debug=1; probe=1; census=1; fixture=$FIX40;    npred=32
                      greedy_mode=hard; gate_mode=base; jit_kind=steady
                      base_sha=$SHA_BASE_K40; base_src="S8-03 w1_k40_* requests.jsonl (identical across arms), seed 1234, npred 32, prompt 40087"
                      hard=1200; stall=420; reqto=600 ;;
  w3_k40_base)        variant=dflash; qmax=0; debug=0; probe=1; census=1; fixture=$FIX40;    npred=32
                      greedy_mode=hard; gate_mode=base; jit_kind=steady
                      base_sha=$SHA_BASE_K40; base_src="S8-03 w1_k40_* requests.jsonl (identical across arms), seed 1234, npred 32, prompt 40087"
                      hard=1200; stall=420; reqto=600 ;;
  w3_k40_gate)        variant=dflash; qmax=4; debug=0; probe=1; census=1; fixture=$FIX40;    npred=32
                      greedy_mode=soft; gate_mode=gate; jit_kind=steady
                      base_sha=$SHA_BASE_K40; base_src="matched partner w3_k40_base (D5-2 exact-match discipline; mismatch -> README sec.5-1 control)"
                      hard=1200; stall=420; reqto=600 ;;
  w3_k40_base_replay) variant=dflash; qmax=0; debug=0; probe=1; census=1; fixture=$FIX40;    npred=32
                      greedy_mode=soft; gate_mode=base; jit_kind=steady
                      base_sha=$SHA_BASE_K40; base_src="README sec.5-1 control replay (QMAX unset, same window, same binary)"
                      hard=1200; stall=420; reqto=600 ;;
  w3_short_base)      variant=dflash; qmax=0; debug=0; probe=1; census=1; fixture=$FIXSHORT; npred=64
                      greedy_mode=hard; gate_mode=base; jit_kind=steady
                      base_sha=$SHA_BASE_SHORT; base_src="packet-007/S7-02 short_* requests.jsonl, seed 1234, npred 64 (structurally OFF -> hard)"
                      hard=600;  stall=300; reqto=780 ;;
  w3_short_gate)      variant=dflash; qmax=4; debug=0; probe=1; census=1; fixture=$FIXSHORT; npred=64
                      greedy_mode=hard; gate_mode=gate; jit_kind=steady
                      base_sha=$SHA_BASE_SHORT; base_src="S7-02 short_* lineage; short n_kv < 2*2560 -> no ride at any q -> hard (structural OFF)"
                      hard=600;  stall=300; reqto=780 ;;
  w3_needle_gate)     variant=dflash; qmax=4; debug=0; probe=1; census=1; fixture=NEEDLES;   npred=24
                      greedy_mode=none; gate_mode=gate; jit_kind=steady
                      base_sha=; base_src=
                      hard=1500; stall=420; reqto=700 ;;
  *) bad "unknown arm $RUN" ;;
esac

OD=$S808DIR/runs/$RUN
if [ -e "$OD" ]; then
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  mv "$OD" "$OD.superseded-$TS" && L "superseded existing $OD -> $OD.superseded-$TS"
fi
mkdir -p "$OD"

guards; modules; bin_check
if [ "$fixture" = NEEDLES ]; then
  NS1=$(fixture_check "$NEEDLE_DIR/needle-early-short.txt" "$NEEDLE_EARLY_SHORT_SHA")
  NL1=$(fixture_check "$NEEDLE_DIR/needle-early-long.txt"   "$NEEDLE_EARLY_LONG_SHA")
  NL2=$(fixture_check "$NEEDLE_DIR/needle-late-long.txt"    "$NEEDLE_LATE_LONG_SHA")
  FIXSHA="early-short=$NS1 early-long=$NL1 late-long=$NL2"
elif [ "$fixture" = "$FIX40" ]; then FIXSHA=$(fixture_check "$fixture" "$FIX40_SHA_EXPECT"); else FIXSHA=$(fixture_check "$fixture" "$FIXSHORT_SHA_EXPECT"); fi
L "fixture MATCH ($fixture)"

if [ "$census" = 1 ]; then
  CTSV=$CEDIR/$RUN.tsv
  [ -e "$CTSV" ] && bad "census TSV pre-exists (would mix rows): $CTSV"
  cdesc="census ON: GGML_SYCL_GRAPH_CENSUS=$CTSV"
else
  cdesc="census OFF"
fi
[ "$probe" = 1 ] && pdesc="level 1 (measured-arms canon; mask columns must stay 0)"
if [ "$qmax" = 4 ]; then export GGML_SYCL_SPARSE_FA_QMAX=4; qdesc="4 = relaxed multi-row gate (2..4 ride)"; else qdesc="unset -> 1 = exact legacy Q==1 gate (D6 base arm)"; fi
[ "$debug" = 1 ] && export GGML_SYCL_SPARSE_FA_DEBUG=1
export GGML_SYCL_FA_PROBE=1
export GGML_SYCL_GRAPH_CENSUS=$CTSV
conditions "$RUN" "$variant" "$qdesc" "$pdesc" "$cdesc" "$fixture sha256=$FIXSHA" "$OD"

jit_check "$OD" before "$jit_kind"
PC_B=$(pcache_kb); L "page cache before load: buff/cache=${PC_B} kB"
# effective-env dump (same libs, same arm env, GPU idle, census env removed) BEFORE server launch
qmax_dump_evidence "$OD"
# C5 lesson: the EFFECTIVE value is recorded per arm (arm-scoped env, never a global export)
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
vram > "$OD/vram_postload.txt"; L "vram post-load: $(cat "$OD/vram_postload.txt")"
python3 "$L0TOOL" 2>/dev/null | grep '^MOD' | sed "s/^/$(date -u +%FT%T.%3NZ) /" >> "$OD/vram_poll.tsv"
PC_M=$(pcache_kb); echo "$(date -u +%FT%T.%3NZ) $RUN vram_postload $(cat "$OD/vram_postload.txt") pagecache_kb=$PC_M" >> "$TL"
REC=$OD/requests.jsonl
t0=$SECONDS
start_monitor "$OD" "$hard" "$stall" "${CTSV:-}"
tl "$RUN request_send npred=$npred"
if [ "$fixture" = NEEDLES ]; then
  rc=0
  for n in needle-early-short needle-late-long needle-early-long; do
    PORT="$PORT" REC="$REC" NEEDLE_CODE="$NEEDLE_CODE" timeout "$reqto" \
        python3 "$ASK" "$RUN-$n" chat "$NEEDLE_DIR/$n.txt" "$npred" false 1234 1
    rci=$?; tl "$RUN $n done rc=$rci"
    [ "$rci" != 0 ] && rc=$rci
  done
else
  PORT="$PORT" REC="$REC" NEEDLE_CODE="" timeout "$reqto" python3 "$ASK" "$RUN" comp "$fixture" "$npred" false 1234 0
  rc=$?
fi
tl "$RUN request_done rc=$rc wall_total_s=$((SECONDS - t0))"
L "request rc=$rc wall_total_s=$((SECONDS - t0))"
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
bash "$SELF_DIR/s808_c1_gate.sh" "$CTSV" "$gate_mode" > "$OD/c1_gate.txt" 2>&1
grc=$?
echo "gate_rc=$grc mode=$gate_mode" >> "$OD/c1_gate.txt"
if [ "$grc" != 0 ]; then
  tl "$RUN C1_C4_GATE_STOP rc=$grc"
  bad "$RUN: C1/C4 in-run gate STOP (see $OD/c1_gate.txt) -- batch must not proceed"
fi

if [ "$debug" = 1 ]; then
  debug_evidence "$RUN" "$OD" "$log"
  if [ "$RUN" = w3_warm_dbg_gate ]; then
    # ride coverage on the window head (CR carry 3): every q class that verify actually produces
    # must ride. W1 measured k40 histogram = {q=4 x many, q=2 x few} (q=3 absent at this corpus);
    # so require q=2 AND q=4; q=3 presence is recorded only.
    for q in 2 4; do
      grep -Eq "^q=$q " "$OD/debug_evidence.txt" || { grep -E '^q=[0-9]+ ' "$OD/debug_evidence.txt" | head -5; bad "$RUN: ride coverage: no q=$q sparse rows in DEBUG warm arm (gate not riding? STOP before measured arms)"; }
    done
    tl "$RUN ride_coverage q2=OK q4=OK q3=$(grep -cE '^q=3 ' "$OD/debug_evidence.txt" || true)"
  fi
fi

if [ "$greedy_mode" != none ]; then
  greedy_check "$RUN" "$OD" "$base_sha" "$base_src" "$greedy_mode"
fi

if [ "$fixture" = NEEDLES ]; then
  python3 - "$REC" "$OD/needle_evidence.txt" <<'PYEOF'
import json, sys
rec_path, out_path = sys.argv[1], sys.argv[2]
recs = [json.loads(l) for l in open(rec_path) if l.strip()]
lines, ok = [], len(recs) == 3
for r in recs:
    found = r.get("needle_code_found")
    ok = ok and (found is True)
    band = "anomaly(early,>28672)" if ("early-long" in r["id"] and (r.get("prompt_tokens") or 0) > 28672) else "control"
    lines.append("%s prompt_tokens=%s completion=%s found=%s wall_s=%.1f [%s]" % (
        r["id"], r.get("prompt_tokens"), r.get("completion_tokens"), found,
        r.get("wall_s") or 0.0, band))
lines.append("NEEDLE_VERDICT: " + ("PASS" if ok else "FAIL"))
open(out_path, "w").write("\n".join(lines) + "\n")
print("\n".join(lines))
sys.exit(0 if ok else 1)
PYEOF
  nrc=$?
  echo "needle_rc=$nrc" >> "$OD/needle_evidence.txt"
  if [ "$nrc" != 0 ]; then tl "$RUN NEEDLE_FAIL"; bad "$RUN: needle arms not all found (accuracy point 3 FAILED, see $OD/needle_evidence.txt)"; fi
fi

grep -E 'draft acceptance' "$log" > "$OD/acceptance_lines.txt" || true
L "acceptance lines: $(wc -l < "$OD/acceptance_lines.txt") (last: $(tail -1 "$OD/acceptance_lines.txt" | cut -c1-120))"
grep -c -E 'GGML_ASSERT|UR_RESULT_ERROR' "$log" 2>/dev/null | sed 's/^/assert_or_UR=/' | tee "$OD/assert_scan.txt"
gzip -kf "$log"
guards
tl "$RUN end rc=$rc"
L "==== $RUN END rc=$rc"
exit $rc
