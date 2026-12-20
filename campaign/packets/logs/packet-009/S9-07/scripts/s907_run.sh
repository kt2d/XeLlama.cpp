#!/bin/bash
# [TAG_P009] S9-07 single run driver (Arc, window W3: 108k decomposition re-run under QMAX=4).
# Usage: bash s907_run.sh <run-name> <mode> <variant> <greedy-expect>
#   mode    = warm | base | off
#             warm = census OFF, NON-measurement warmup (S7-03 pattern); doubles as 108k
#                    OFF-load-path probe (zero-output check identical to the OFF probe form)
#             base = env9 + census ON (measurement arm; census-only, NO P009 probe envs - C2)
#             off  = env9 only, census/P009_* all unset (instrument inertness + OFF leg of the
#                    ON/OFF perturbation ratio, same shape as its ON partner)
#   variant = dflash (verify rounds, spec decode) | nospec (plain decode)
#   greedy-expect = canon | recorded   (canon = HARD match vs S7-03 108k genealogy sha; D2)
# Fixture is s701-108k.txt for every arm; npred=32 (S7-03 verbatim).
# Sequence = s906_run.sh (W2 proven) + S7-03 108k extras (vram poller, monitor, page cache).
# All env assignments are PER-COMMAND (C7); census paths are NEW per run.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s907_lib.sh"
[ $# -eq 4 ] || bad "usage: s907_run.sh <run> <warm|base|off> <dflash|nospec> <canon|recorded>"
CURRENT_RUN=$1; MODE=$2; VARIANT=$3; GREEDY_MODE=$4
[[ "$MODE" =~ ^(warm|base|off)$ ]] || bad "bad mode $MODE"
[[ "$VARIANT" =~ ^(dflash|nospec)$ ]] || bad "bad variant $VARIANT"
NPRED=32
FIXTURE=$FIX108; FIXSHA=$FIX108_SHA_EXPECT
if [ "$GREEDY_MODE" = canon ]; then
  GREEDY_EXPECT=$SHA_BASE_K108; GREEDY_SRC="S7-03 108k lineage (lineage_canon S9-02 S2; 4-arm genealogy k108_*)"
else GREEDY_EXPECT=NONE; GREEDY_SRC="no canon for this arm class (sha recorded only)"; fi

PURPOSE=""
case "$MODE" in
  warm) PURPOSE="warmup (JIT/load evidence; EXCLUDED from measurement); doubles as 108k OFF-load-path probe (S7-03 pattern)";;
  base) PURPOSE="measurement arm (census ON)";;
  off)  PURPOSE="OFF probe arm (instrument inertness + perturbation-ratio OFF leg)";;
esac

s907_setvars
mkdir -p "$S907DIR/runs" "$S907DIR/census"
OD=$S907DIR/runs/$CURRENT_RUN
[ -e "$OD" ] && { TS=$(date -u +%Y%m%dT%H%M%SZ); mv "$OD" "$OD.superseded-$TS"; L "superseded $OD -> $OD.superseded-$TS"; }
mkdir -p "$OD"
TS=$(date -u +%Y%m%dT%H%M%SZ)
CENS=$S907DIR/census/$CURRENT_RUN-$TS.tsv
MARK=$OD/.censusdir-marker
touch "$MARK"
SERVER_LOG=$OD/server.log
REC=$OD/requests.jsonl

say_all(){ guards; modules; bin_check; ask_check; fixture_check "$FIXTURE" "$FIXSHA" >/dev/null && L "fixture sha OK (k108)"; }

# --- env fragment per mode (per-command only) ---
EXTRA=()
CENS_DESC="OFF"
P009_DESC="OFF (inert)"
CENS_FLAG=0
case "$MODE" in
  base) EXTRA=(GGML_SYCL_GRAPH_CENSUS="$CENS"); CENS_DESC="ACTUAL GGML_SYCL_GRAPH_CENSUS=$CENS"; P009_DESC="none (census = p007_census2 rows only; no sub/skip probe loaded)"; CENS_FLAG=1;;
  warm|off) CENS_DESC="unset (instrument OFF arm; census file must NOT be created)"; P009_DESC="all P009_* unset + ENVU tripwire unsets";;
esac

say "run $CURRENT_RUN mode=$MODE variant=$VARIANT fixture=k108 npred=$NPRED"
tl "$CURRENT_RUN begin mode=$MODE variant=$VARIANT fixture=k108"
say_all
jit_check "$OD" before
PC_B=$(pcache_kb); L "page cache before load: buff/cache=${PC_B} kB"
tl "$CURRENT_RUN pagecache_before_kb=$PC_B"

conditions "$CURRENT_RUN" "$VARIANT" "$CENS_DESC" "$P009_DESC" "k108($FIXSHA)" "$OD" "$PURPOSE"

t0=$SECONDS
vram_poll_start "$OD/vram_poll.tsv"
start_server "$VARIANT" "$SERVER_LOG" "${EXTRA[@]}"
qmax_dump_evidence "$OD"
vram > "$OD/vram_postload.txt"; L "vram post-load: $(cat "$OD/vram_postload.txt")"
python3 "$L0TOOL" 2>/dev/null | grep '^MOD' | sed "s/^/$(date -u +%FT%T.%3NZ) /" >> "$OD/vram_poll.tsv"
PC_M=$(pcache_kb); tl "$CURRENT_RUN vram_postload $(cat "$OD/vram_postload.txt") pagecache_kb=$PC_M"
monitor "$CURRENT_RUN" "$CENS_FLAG" "${CENS}" "$SERVER_LOG"

say "ask (fixture=k108 npred=$NPRED)"
tl "$CURRENT_RUN ask_begin"
AT0=$SECONDS
PORT=$PORT REC="$REC" NEEDLE_CODE="" python3 "$ASK" "$CURRENT_RUN" comp "$FIXTURE" "$NPRED" false 1234 0 2>&1 | sed 's/^/[ask] /'
ASK_RC=$?
tl "$CURRENT_RUN ask_end rc=$ASK_RC wall_s=$((SECONDS - AT0))"
stop_server
vram_poll_stop
PC_A=$(pcache_kb); tl "$CURRENT_RUN pagecache_after_kb=$PC_A"

# --- post evidence ---
sha256sum "$SERVER_LOG" | cut -d' ' -f1 > "$OD/server_log_sha.txt"
grep -iE "indexer|index_|kpool" "$SERVER_LOG" | sort -u > "$OD/hparams_indexer.txt" || true
grep -cE "GGML_ASSERT|CHECK failed|signal=ABRT|terminate called" "$SERVER_LOG" > "$OD/assert_scan.txt" || echo 0 > "$OD/assert_scan.txt"
BANNER=$(grep -ci "P009" "$SERVER_LOG" || true); echo "p009_banner_lines=$BANNER" > "$OD/banner_scan.txt"
BANC=$(grep -c 'P006_CENSUS' "$SERVER_LOG" || true)
grep "draft acceptance" "$SERVER_LOG" > "$OD/acceptance_lines.txt" || true

if [ "$MODE" != base ]; then
  NEWF=$(find "$CEDIR" -newer "$MARK" -type f)
  { echo "census_file_exists=$([ -e "$CENS" ] && echo YES || echo NO)"
    echo "census_dir_new_files=[$NEWF]"
    echo "p009_banner_lines=$BANNER (expect 0)"
    echo "p006_census_banner_lines=$BANC (expect 0)"
    echo "OFF_VERDICT: $([ ! -e "$CENS" ] && [ -z "$NEWF" ] && [ "$BANNER" = 0 ] && [ "$BANC" = 0 ] && echo PASS || echo FAIL)"
  } > "$OD/off_inertness.txt"
  grep -q "OFF_VERDICT: PASS" "$OD/off_inertness.txt" || { tl "$CURRENT_RUN OFF_FAIL"; cat "$OD/off_inertness.txt"; bad "off probe failed"; }
  L "off probe PASS (zero census files, zero banners)"
fi

if [ "$MODE" = base ]; then
  BANNER0=$(grep -m1 '\[P006_CENSUS\]' "$SERVER_LOG" || true)
  [ -n "$BANNER0" ] || { tl "$CURRENT_RUN NO_BANNER"; bad "base: census banner missing although census ON"; }
  { echo "banner=$BANNER0"
    echo "census_rows=$(wc -l < "$CENS" 2>/dev/null || echo MISSING)"; } > "$OD/stream_stats.txt"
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
cat "$OD/greedy_sha_evidence.txt" | sed 's/^/[S907] greedy| /'
grep -q "GREEDY_VERDICT: MISMATCH" "$OD/greedy_sha_evidence.txt" && { tl "$CURRENT_RUN GREEDY_MISMATCH"; bad "$CURRENT_RUN greedy MISMATCH (D2 chain broken at 108k)"; }

jit_check "$OD" after
[ "$(cat "$OD/assert_scan.txt")" = 0 ] || { tl "$CURRENT_RUN ASSERT_SCAN_HIT"; bad "assert/abort lines in server log"; }

guards
L "run $CURRENT_RUN END wall_s=$((SECONDS - t0))"
tl "$CURRENT_RUN end wall_s=$((SECONDS - t0))"
[ "$ASK_RC" = 0 ] || bad "ask rc=$ASK_RC"
exit 0
