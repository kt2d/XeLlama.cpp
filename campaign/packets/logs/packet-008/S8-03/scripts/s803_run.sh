#!/bin/bash
# S8-03 per-run driver (packet-008 W1: p008-probe firing + read-width). usage: bash s803_run.sh <arm>
# arms:
#   w1_short_verify_on  w1_short_decode_on  w1_k40_verify_on  w1_k40_decode_on  (probe L1, census ON)
#   w1_k40_base_off   OFF probe + base reproduction: census ON, probe unset; TSV must stay 53-col;
#                     greedy content sha vs S7 genealogy base (CR carry C2; 40k)
#   w1_short_censoff  census OFF + probe unset: zero-file probe (S7-02 C-4 form) + greedy sha (short)
#   w1_short_verify_l2 verification-only SHORT run, probe LEVEL 2 (mask columns on production mask);
#                     NOT a measurement arm (CR carry C4: level 2 only for verification short runs)
# Cross-check: GGML_SYCL_MKL_FA_DEBUG=1 ONLY on w1_k40_decode_on (C5 cap: 1 arm).
# One llama-server process per arm, one census TSV per census-ON arm (serial; no shared TSV).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S803DIR=${S803DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s803}
source "$SELF_DIR/s803_lib.sh"
RUN=${1:?usage: s803_run.sh ARM}
CURRENT_RUN=$RUN
s803_setvars; s803_env8
# instrument env hygiene: always start from unset, then arm-specific exports below
unset GGML_SYCL_FA_PROBE 2>/dev/null || true
unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true
unset GGML_SYCL_MKL_FA_DEBUG 2>/dev/null || true

case "$RUN" in
  w1_short_verify_on)  variant=dflash; probe=1; census=1; fixture=$FIXSHORT; npred=64
                       hard=600;  stall=300; reqto=780;  fa_disp=0 ;;
  w1_short_decode_on)  variant=nospec; probe=1; census=1; fixture=$FIXSHORT; npred=64
                       hard=600;  stall=300; reqto=780;  fa_disp=0 ;;
  w1_k40_verify_on)    variant=dflash; probe=1; census=1; fixture=$FIX40;    npred=32
                       hard=1200; stall=600; reqto=1440; fa_disp=0 ;;
  w1_k40_decode_on)    variant=nospec; probe=1; census=1; fixture=$FIX40;    npred=32
                       hard=1200; stall=600; reqto=1440; fa_disp=1 ;;
  w1_k40_base_off)     variant=dflash; probe=0; census=1; fixture=$FIX40;    npred=32
                       hard=1200; stall=600; reqto=1440; fa_disp=0 ;;
  w1_short_censoff)    variant=dflash; probe=0; census=0; fixture=$FIXSHORT; npred=64
                       hard=600;  stall=300; reqto=780;  fa_disp=0 ;;
  w1_short_verify_l2)  variant=dflash; probe=2; census=1; fixture=$FIXSHORT; npred=8
                       hard=600;  stall=300; reqto=780;  fa_disp=0 ;;
  *) bad "unknown arm $RUN" ;;
esac

OD=$S803DIR/runs/$RUN
if [ -e "$OD" ]; then
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  mv "$OD" "$OD.superseded-$TS" && L "superseded existing $OD -> $OD.superseded-$TS"
fi
mkdir -p "$OD"

guards; modules; bin_check
FIXSHA=$(fixture_check "$fixture" "$([ "$fixture" = "$FIX40" ] && echo "$FIX40_SHA_EXPECT" || echo "$FIXSHORT_SHA_EXPECT")")
L "fixture MATCH $fixture sha256=$FIXSHA"

if [ "$census" = 1 ]; then
  CTSV=$CEDIR/$RUN.tsv
  [ -e "$CTSV" ] && bad "census TSV pre-exists (would mix rows): $CTSV"
  cdesc="census ON: GGML_SYCL_GRAPH_CENSUS=$CTSV"
else
  cdesc="census OFF (zero-output probe, S7-02 C-4 form)"
fi
case "$probe" in
  1) pdesc="level 1 MEASURED arm"; gate_mode=measured ;;
  2) pdesc="level 2 VERIFICATION-ONLY short run (not a measurement arm)"; gate_mode=verification ;;
  0) pdesc="OFF (unset): probe output must be zero (53-col / no P008 banner)"; gate_mode=off ;;
esac
MARK=$OD/.censusdir-marker
touch "$MARK"

# C5 fix (S8-03 desk): exports MUST precede the conditions write (v1 wrote conditions before
# exporting -> ACTUAL lines misreported 'unset'; see conditions.txt CORRECTION blocks in bundle)
if [ "$census" = 1 ]; then export GGML_SYCL_GRAPH_CENSUS=$CTSV; else unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true; fi
case "$probe" in 1|2) export GGML_SYCL_FA_PROBE=$probe ;; *) unset GGML_SYCL_FA_PROBE 2>/dev/null || true ;; esac
if [ "$fa_disp" = 1 ]; then export GGML_SYCL_MKL_FA_DEBUG=1; fi
conditions "$RUN" "$variant" "$pdesc" "$cdesc" "$fixture sha256=$FIXSHA" "$OD"

L "==== $RUN START variant=$variant probe=${probe} census=$census npred=$npred fa_disp=$fa_disp"
tl "$RUN start variant=$variant probe=${probe} census=$census npred=$npred fixture_sha=${FIXSHA:0:16}"
start_server "$variant" "$OD/server.log"
REC=$OD/requests.jsonl
t0=$SECONDS
start_monitor "$OD" "$hard" "$stall" "${CTSV:-}"
tl "$RUN request_send npred=$npred"
PORT="$PORT" REC="$REC" NEEDLE_CODE="" timeout "$reqto" python3 "$ASK" "$RUN" comp "$fixture" "$npred" false 1234 0
rc=$?
tl "$RUN request_done rc=$rc wall_total_s=$((SECONDS - t0))"
L "request rc=$rc wall_total_s=$((SECONDS - t0))"
stop_monitor
stop_server

# ---- evidence extraction ----
log=$OD/server.log
p006c=$(grep -c '\[P006_CENSUS\]' "$log" 2>/dev/null || true); p006c=${p006c:-0}
p008c=$(grep -c 'P008_FA_PROBE' "$log" 2>/dev/null || true); p008c=${p008c:-0}
if [ "$census" = 1 ] && [ "$probe" != 0 ]; then
  # probe-ON arm: 64-col TSV + C1/C4 in-run gate
  [ "$p006c" != 0 ] || bad "$RUN: census banner missing although census ON"
  [ "$p008c" != 0 ] || bad "$RUN: probe startup banner [P008_FA_PROBE] missing although probe ON"
  [ -f "$CTSV" ] || bad "$RUN: census TSV missing: $CTSV"
  rows=$(( $(wc -l < "$CTSV") - 1 ))
  cols=$(head -1 "$CTSV" | awk -F'\t' '{print NF}')
  L "census ON evidence: rows=$rows cols=$cols p006lines=$p006c p008lines=$p008c"
  { echo "banner_lines_p006=$p006c banner_lines_p008=$p008c"; echo "tsv=$CTSV"; echo "rows=$rows"; echo "cols=$cols"; echo "rows_including_header=$(wc -l < "$CTSV")"; sha256sum "$CTSV" | sed 's/^/sha256:/'; } > "$OD/census_on_evidence.txt"
  bash "$SELF_DIR/s803_c1_gate.sh" "$CTSV" "$gate_mode" > "$OD/c1_gate.txt" 2>&1
  grc=$?
  echo "gate_rc=$grc mode=$gate_mode" >> "$OD/c1_gate.txt"
  if [ "$grc" != 0 ]; then
    tl "$RUN C1_C4_GATE_STOP rc=$grc"
    bad "$RUN: C1/C4 in-run gate STOP (see $OD/c1_gate.txt) -- batch must not proceed"
  fi
  if [ "$probe" = 2 ]; then
    awk -F'\t' 'NR>1 && ($62+0||$63+0||$64+0){print "seq" $1 " mask_rows=" $62 " finite=" $63 " nonzero_finite=" $64}' "$CTSV" > "$OD/l2_mask_evidence.txt"
    echo "l2_mask_distinct_rows=$(wc -l < "$OD/l2_mask_evidence.txt")" >> "$OD/l2_mask_evidence.txt"
    L "L2 mask evidence -> $OD/l2_mask_evidence.txt"
  fi
elif [ "$census" = 1 ] && [ "$probe" = 0 ]; then
  # OFF-probe w/ census ON (base reproduction): must be 53-col, zero P008 banner
  [ "$p006c" != 0 ] || bad "$RUN: census banner missing although census ON"
  [ "$p008c" = 0 ] || bad "$RUN: probe banner present although probe OFF ($p008c lines)"
  [ -f "$CTSV" ] || bad "$RUN: census TSV missing: $CTSV"
  rows=$(( $(wc -l < "$CTSV") - 1 ))
  cols=$(head -1 "$CTSV" | awk -F'\t' '{print NF}')
  [ "$cols" = 53 ] || bad "$RUN: probe-OFF census TSV cols=$cols != 53 (probe leaked columns)"
  { echo "banner_lines_p006=$p006c banner_lines_p008=$p008c"; echo "tsv=$CTSV"; echo "rows=$rows"; echo "cols=$cols"; sha256sum "$CTSV" | sed 's/^/sha256:/'; } > "$OD/census_on_evidence.txt"
  predsha=$(python3 -c "import json; print(json.loads(open('$REC').read().strip())['content_sha256'])" 2>/dev/null || echo ERR)
  {
    echo "purpose=CR carry C2 / acceptance 6: OFF-probe base reproduction at production shape (census ON default procedure)"
    echo "content_sha256=$predsha"
    echo "s7_genealogy_base_expect=$SHA_BASE_K40 (source: packet-007 S7-02 k40_* runs/requests.jsonl, seed 1234, npred 32, census-ON binary 12988)"
    [ "$predsha" = "$SHA_BASE_K40" ] && echo "BASE_GREEDY_VERDICT: MATCH" || echo "BASE_GREEDY_VERDICT: MISMATCH"
  } > "$OD/base_reproduce.txt"
  [ "$predsha" = "$SHA_BASE_K40" ] || { tl "$RUN BASE_GREEDY_MISMATCH"; bad "$RUN: greedy content sha != S7 genealogy base (see $OD/base_reproduce.txt)"; }
else
  # census OFF + probe unset: S7-02 C-4 zero-output probe
  newfiles=$(find "$CEDIR" -newer "$MARK" -type f)
  [ "$p006c" = 0 ] || bad "$RUN: census banner lines=$p006c although census OFF"
  [ "$p008c" = 0 ] || bad "$RUN: probe banner lines=$p008c although probe unset"
  predn=$(python3 -c "import json,sys; recs=[json.loads(l) for l in open('$REC')]; print(recs[-1].get('completion_tokens'))" 2>/dev/null || echo ERR)
  predsha=$(python3 -c "import json; print(json.loads(open('$REC').read().strip())['content_sha256'])" 2>/dev/null || echo ERR)
  {
    echo "probe: census OFF + probe unset (both env unset)"
    echo "census_dir=$CEDIR"
    echo "census_dir_new_files=[$newfiles]"
    echo "server_log_p006_census_lines=$p006c server_log_p008_probe_lines=$p008c"
    echo "workload_executed_completion_tokens=$predn"
    echo "content_sha256=$predsha"
    echo "s7_genealogy_base_expect=$SHA_BASE_SHORT (source: packet-007 S7-02 short_* runs/requests.jsonl, seed 1234, npred 64)"
    [ "$predsha" = "$SHA_BASE_SHORT" ] && echo "BASE_GREEDY_VERDICT: MATCH" || echo "BASE_GREEDY_VERDICT: MISMATCH"
  } > "$OD/census_off_probe.txt"
  L "census OFF probe: new_files=[$newfiles] p006=$p006c p008=$p008c completion=$predn sha_match=$([ "$predsha" = "$SHA_BASE_SHORT" ] && echo YES || echo NO)"
  { [ -z "$newfiles" ] && [ "$p006c" = 0 ] && [ "$predn" != ERR ] && [ "$predn" != None ] && [ "$predsha" = "$SHA_BASE_SHORT" ]; } \
    || { tl "$RUN OFF_PROBE_OR_SHA_STOP"; bad "$RUN: OFF probe / greedy sha unexpected (see $OD/census_off_probe.txt)"; }
fi

if [ "$fa_disp" = 1 ]; then
  {
    echo "FA-DISP cross-check (GGML_SYCL_MKL_FA_DEBUG=1; independent of probe: prints per FA call after sparse attempt)"
    echo "fa_disp_lines=$(grep -c '\[FA-DISP\]' "$log" 2>/dev/null || true)"
    echo "-- kernel name histogram:"
    grep '\[FA-DISP\]' "$log" | sed -E 's/.*\[FA-DISP\] #[0-9]+ ([A-Z0-9]+) .*/\1/' | sort | uniq -c
    echo "-- n_kv values (uniq, sorted numeric):"
    grep '\[FA-DISP\]' "$log" | sed -E 's/.*n_kv=([0-9]+).*/\1/' | sort -n | uniq -c | sort -rn | head -20
    echo "-- sample lines (first 6 + last 3):"
    grep '\[FA-DISP\]' "$log" | head -6
    grep '\[FA-DISP\]' "$log" | tail -3
  } > "$OD/fa_disp_evidence.txt"
  L "FA-DISP evidence -> $OD/fa_disp_evidence.txt"
fi

if [ "$variant" = dflash ]; then
  grep -E 'draft acceptance' "$log" > "$OD/acceptance_lines.txt" || true
  L "acceptance lines: $(wc -l < "$OD/acceptance_lines.txt") (last: $(tail -1 "$OD/acceptance_lines.txt" | cut -c1-120))"
fi
grep -c -E 'GGML_ASSERT|UR_RESULT_ERROR' "$log" 2>/dev/null | sed 's/^/assert_or_UR=/' | tee "$OD/assert_scan.txt"
gzip -kf "$log"
guards
tl "$RUN end rc=$rc"
L "==== $RUN END rc=$rc"
exit $rc
