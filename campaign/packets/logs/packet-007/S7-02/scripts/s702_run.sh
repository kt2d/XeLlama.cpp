#!/bin/bash
# S7-02 per-run census-v2 driver. usage: bash s702_run.sh <runname>
# runnames: short_verify_on short_decode_on k40_verify_on k40_decode_on  (census ON, TSV v2)
#           short_verify_off short_decode_off k40_verify_off              (census OFF probe, C-4 form)
# One llama-server process per run, one census TSV per census-ON run (serial; no shared TSV).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s702_lib.sh"
RUN=${1:?usage: s702_run.sh RUNNAME}
CURRENT_RUN=$RUN
s702_setvars; s702_env8

case "$RUN" in
  short_verify_on)  variant=dflash; census=1; fixture=$FIXSHORT; npred=64 ;;
  short_decode_on)  variant=nospec; census=1; fixture=$FIXSHORT; npred=64 ;;
  k40_verify_on)    variant=dflash; census=1; fixture=$FIX40;    npred=32 ;;
  k40_decode_on)    variant=nospec; census=1; fixture=$FIX40;    npred=32 ;;
  short_verify_off) variant=dflash; census=0; fixture=$FIXSHORT; npred=64 ;;
  short_decode_off) variant=nospec; census=0; fixture=$FIXSHORT; npred=64 ;;
  k40_verify_off)   variant=dflash; census=0; fixture=$FIX40;    npred=32 ;;
  *) bad "unknown run $RUN" ;;
esac

OD=$S702/runs/$RUN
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
  cdesc="ON: GGML_SYCL_GRAPH_CENSUS=$CTSV (non-empty value; wall=entry+wait per banner)"
else
  cdesc="OFF probe: GGML_SYCL_GRAPH_CENSUS unset in server env (zero-output probe C-4)"
fi
MARK=$OD/.censusdir-marker
touch "$MARK"
conditions "$RUN" "$variant" "$cdesc" "$fixture sha256=$FIXSHA" "$OD"
tl "$RUN start variant=$variant census=$census npred=$npred fixture_sha=${FIXSHA:0:16}"

if [ "$census" = 1 ]; then export GGML_SYCL_GRAPH_CENSUS=$CTSV; else unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true; fi

L "==== $RUN START variant=$variant census=$census npred=$npred"
start_server "$variant" "$OD/server.log"
REC=$OD/requests.jsonl
t0=$SECONDS
tl "$RUN request_send npred=$npred"
PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$ASK" "$RUN" comp "$fixture" "$npred" false 1234 0
rc=$?
tl "$RUN request_done rc=$rc wall_total_s=$((SECONDS - t0))"
L "request rc=$rc wall_total_s=$((SECONDS - t0))"
stop_server

# ---- evidence extraction ----
log=$OD/server.log
banner=$(grep -m1 '\[P006_CENSUS\]' "$log" || true)
if [ "$census" = 1 ]; then
  [ -n "$banner" ] || bad "$RUN: census banner missing although census ON"
  [ -f "$CTSV" ] || bad "$RUN: census TSV missing: $CTSV"
  rows=$(( $(wc -l < "$CTSV") - 1 ))
  cols=$(head -1 "$CTSV" | awk -F'\t' '{print NF}')
  L "census ON evidence: banner='$banner' rows=$rows cols=$cols"
  echo "banner=$banner" > "$OD/census_on_evidence.txt"
  echo "tsv=$CTSV" >> "$OD/census_on_evidence.txt"
  echo "rows=$rows" >> "$OD/census_on_evidence.txt"
  echo "cols=$cols" >> "$OD/census_on_evidence.txt"
  echo "rows_including_header=$(wc -l < "$CTSV")" >> "$OD/census_on_evidence.txt"
  sha256sum "$CTSV" | sed 's/^/sha256:/' >> "$OD/census_on_evidence.txt"
else
  newfiles=$(find "$CEDIR" -newer "$MARK" -type f)
  bannerc=$(grep -c 'P006_CENSUS' "$log" || true)
  predn=$(python3 -c "import json,sys; recs=[json.loads(l) for l in open('$REC')]; print(recs[-1].get('completion_tokens'))" 2>/dev/null || echo ERR)
  {
    echo "probe: census OFF (env unset)"
    echo "census_dir=$CEDIR"
    echo "census_dir_new_files=[$newfiles]"
    echo "server_log_p006_census_lines=$bannerc"
    echo "workload_executed_completion_tokens=$predn"
  } > "$OD/census_off_probe.txt"
  L "census OFF probe: new_files=[$newfiles] banner_lines=$bannerc completion_tokens=$predn"
  { [ -z "$newfiles" ] && [ "$bannerc" = 0 ] && [ "$predn" != ERR ] && [ "$predn" != None ]; } || bad "$RUN: OFF probe unexpected (see $OD/census_off_probe.txt)"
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
