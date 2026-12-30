#!/bin/bash
# [TAG_P009] S9-06 single measurement run (Arc, window W2: decomposition re-run short/40k x verify/decode).
# Usage: bash s906_run.sh <run-name> <mode> <variant> <fixture> <greedy-expect>
#   mode    = base | off
#             base = env9 + census ON (measurement arm; census-only, NO P009 probe envs - C2)
#             off  = env9 only, census/P009_* all unset (instrument inertness + OFF leg of the
#                    ON/OFF perturbation ratio, same shape as its ON partner)
#   variant = dflash (verify rounds, spec decode) | nospec (plain decode)
#   fixture = short | k40
#   greedy-expect = canon | recorded   (canon = HARD match vs S7 genealogy sha; D2 continuation)
# Delta vs s905_run.sh: modes base|off only (no k5a); acceptance_lines.txt captured from the
# server log (verify-round revalidation input); otherwise the proven W1 sequence verbatim.
# All env assignments are PER-COMMAND (C7); census paths are NEW per run.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s906_lib.sh"
[ $# -eq 5 ] || bad "usage: s906_run.sh <run> <base|off> <dflash|nospec> <short|k40> <canon|recorded>"
CURRENT_RUN=$1; MODE=$2; VARIANT=$3; FIXKEY=$4; GREEDY_MODE=$5
[[ "$MODE" =~ ^(base|off)$ ]] || bad "bad mode $MODE"
[[ "$VARIANT" =~ ^(dflash|nospec)$ ]] || bad "bad variant $VARIANT"
NPRED=64
if [ "$FIXKEY" = k40 ]; then FIXTURE=$FIX40; FIXSHA=$FIX40_SHA_EXPECT; NPRED=32
else FIXTURE=$FIXSHORT; FIXSHA=$FIXSHORT_SHA_EXPECT; fi
if [ "$GREEDY_MODE" = canon ]; then
  if [ "$FIXKEY" = k40 ]; then GREEDY_EXPECT=$SHA_BASE_K40; GREEDY_SRC="S7-02 k40 lineage (lineage_canon S9-02; chain closed W1 by A0_k40 MATCH)"; else GREEDY_EXPECT=$SHA_BASE_SHORT; GREEDY_SRC="S7-02 short lineage (lineage_canon S9-02; chain closed W1 by A0_short MATCH)"; fi
else GREEDY_EXPECT=NONE; GREEDY_SRC="no canon for this arm class (sha recorded only)"; fi

s906_setvars
mkdir -p "$S906DIR/runs" "$S906DIR/census"
OD=$S906DIR/runs/$CURRENT_RUN
[ -e "$OD" ] && { TS=$(date -u +%Y%m%dT%H%M%SZ); mv "$OD" "$OD.superseded-$TS"; L "superseded $OD -> $OD.superseded-$TS"; }
mkdir -p "$OD"
TS=$(date -u +%Y%m%dT%H%M%SZ)
CENS=$S906DIR/census/$CURRENT_RUN-$TS.tsv
SERVER_LOG=$OD/server.log
REC=$OD/requests.jsonl

say_all(){ guards; modules; bin_check; ask_check; fixture_check "$FIXTURE" "$FIXSHA" >/dev/null && L "fixture sha OK ($FIXKEY)"; }

# --- env fragment per mode (per-command only) ---
EXTRA=()
CENS_DESC="OFF"
P009_DESC="OFF (inert)"
case "$MODE" in
  base) EXTRA=(GGML_SYCL_GRAPH_CENSUS="$CENS"); CENS_DESC="ACTUAL GGML_SYCL_GRAPH_CENSUS=$CENS"; P009_DESC="none (census = p007_census2 rows only; no sub/skip probe loaded)";;
  off)  CENS_DESC="unset (instrument OFF arm)"; P009_DESC="all P009_* unset + ENVU tripwire unsets";;
esac

say "run $CURRENT_RUN mode=$MODE variant=$VARIANT fixture=$FIXKEY npred=$NPRED"
tl "$CURRENT_RUN begin mode=$MODE variant=$VARIANT fixture=$FIXKEY"
say_all
jit_check "$OD" before

conditions "$CURRENT_RUN" "$VARIANT" "$CENS_DESC" "$P009_DESC" "$FIXKEY($FIXSHA)" "$OD"

t0=$SECONDS
start_server "$VARIANT" "$SERVER_LOG" "${EXTRA[@]}"
qmax_dump_evidence "$OD"

say "ask (fixture=$FIXKEY npred=$NPRED)"
tl "$CURRENT_RUN ask_begin"
AT0=$SECONDS
PORT=$PORT REC="$REC" NEEDLE_CODE="" python3 "$ASK" "$CURRENT_RUN" comp "$FIXTURE" "$NPRED" false 1234 0 2>&1 | sed 's/^/[ask] /'
ASK_RC=$?
tl "$CURRENT_RUN ask_end rc=$ASK_RC wall_s=$((SECONDS - AT0))"
stop_server

# --- post evidence ---
sha256sum "$SERVER_LOG" | cut -d' ' -f1 > "$OD/server_log_sha.txt"
grep -iE "indexer|index_|kpool" "$SERVER_LOG" | sort -u > "$OD/hparams_indexer.txt" || true
grep -cE "GGML_ASSERT|CHECK failed|signal=ABRT|terminate called" "$SERVER_LOG" > "$OD/assert_scan.txt" || echo 0 > "$OD/assert_scan.txt"
BANNER=$(grep -ci "P009" "$SERVER_LOG" || true); echo "p009_banner_lines=$BANNER" > "$OD/banner_scan.txt"
grep "draft acceptance" "$SERVER_LOG" > "$OD/acceptance_lines.txt" || true

if [ "$MODE" = off ]; then
  { echo "census_file_exists=$([ -e "$CENS" ] && echo YES || echo NO)"
    echo "p009_banner_lines=$BANNER (expect 0)"
    echo "OFF_VERDICT: $([ ! -e "$CENS" ] && [ "$BANNER" = 0 ] && echo PASS || echo FAIL)"
  } > "$OD/off_inertness.txt"
  grep -q "OFF_VERDICT: PASS" "$OD/off_inertness.txt" || { tl "$CURRENT_RUN OFF_FAIL"; cat "$OD/off_inertness.txt"; bad "off probe failed"; }
  L "off probe PASS (zero census files, zero banner)"
fi

if [ "$MODE" = base ]; then
  { echo "census_rows=$(wc -l < "$CENS" 2>/dev/null || echo MISSING)"; } > "$OD/stream_stats.txt"
  [ -s "$CENS" ] || { tl "$CURRENT_RUN STREAM_MISSING"; bad "base: census missing/empty"; }
fi

# greedy content sha (HARD for canon arms; recorded otherwise)
{
  predsha=$(python3 -c "import json; print(json.loads(open('$REC').read().splitlines()[-1])['content_sha256'])" 2>/dev/null || echo ERR)
  echo "content_sha256=$predsha"
  echo "expect=$GREEDY_EXPECT ($GREEDY_SRC)"
  if [ "$GREEDY_EXPECT" = NONE ]; then echo "GREEDY_VERDICT: RECORDED"; 
  elif [ "$predsha" = "$GREEDY_EXPECT" ]; then echo "GREEDY_VERDICT: MATCH"; else echo "GREEDY_VERDICT: MISMATCH"; fi
} > "$OD/greedy_sha_evidence.txt"
cat "$OD/greedy_sha_evidence.txt" | sed 's/^/[S906] greedy| /'
grep -q "GREEDY_VERDICT: MISMATCH" "$OD/greedy_sha_evidence.txt" && { tl "$CURRENT_RUN GREEDY_MISMATCH"; bad "$CURRENT_RUN greedy MISMATCH (D2 chain broken)"; }

jit_check "$OD" after
[ "$(cat "$OD/assert_scan.txt")" = 0 ] || { tl "$CURRENT_RUN ASSERT_SCAN_HIT"; bad "assert/abort lines in server log"; }

guards
L "run $CURRENT_RUN END wall_s=$((SECONDS - t0))"
tl "$CURRENT_RUN end wall_s=$((SECONDS - t0))"
[ "$ASK_RC" = 0 ] || bad "ask rc=$ASK_RC"
exit 0
