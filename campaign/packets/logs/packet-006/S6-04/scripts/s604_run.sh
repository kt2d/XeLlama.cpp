#!/bin/bash
# S6-04 per-run census driver. usage: bash s604_run.sh <runname>
# runnames: short_verify_on short_verify_off short_decode_on k40_verify_on k40_verify_off k40_decode_on
# One llama-server process per run, one census TSV per run (serial; no shared TSV).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s604_lib.sh"
RUN=${1:?usage: s604_run.sh RUNNAME}
s604_setvars; s604_env8

case "$RUN" in
  short_verify_on)  variant=dflash; census=1; fixture=$P002/p005-run/s510/fixtures/greedy-a.txt; npred=64 ;;
  short_verify_off) variant=dflash; census=0; fixture=$P002/p005-run/s510/fixtures/greedy-a.txt; npred=64 ;;
  short_decode_on)  variant=nospec; census=1; fixture=$P002/p005-run/s510/fixtures/greedy-a.txt; npred=64 ;;
  k40_verify_on)    variant=dflash; census=1; fixture=$FIX/s604-40k.txt; npred=32 ;;
  k40_verify_off)   variant=dflash; census=0; fixture=$FIX/s604-40k.txt; npred=32 ;;
  k40_decode_on)    variant=nospec; census=1; fixture=$FIX/s604-40k.txt; npred=32 ;;
  *) bad "unknown run $RUN" ;;
esac

OD=$S604/runs/$RUN
if [ -e "$OD" ]; then
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  mv "$OD" "$OD.superseded-$TS" && L "superseded existing $OD -> $OD.superseded-$TS"
fi
mkdir -p "$OD"

guards; modules; bin_check
[ -f "$fixture" ] || bad "fixture missing: $fixture"
FIXSHA=$(sha256sum "$fixture" | cut -d' ' -f1)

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

if [ "$census" = 1 ]; then export GGML_SYCL_GRAPH_CENSUS=$CTSV; else unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true; fi

L "==== $RUN START variant=$variant census=$census npred=$npred"
start_server "$variant" "$OD/server.log"
REC=$OD/requests.jsonl
t0=$SECONDS
PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$ASK" "$RUN" comp "$fixture" "$npred" false 1234 0
rc=$?
L "request rc=$rc wall_total_s=$((SECONDS - t0))"
stop_server

# ---- evidence extraction ----
log=$OD/server.log
banner=$(grep -m1 '\[P006_CENSUS\]' "$log" || true)
if [ "$census" = 1 ]; then
  [ -n "$banner" ] || bad "$RUN: census banner missing although census ON"
  [ -f "$CTSV" ] || bad "$RUN: census TSV missing: $CTSV"
  rows=$(( $(wc -l < "$CTSV") - 1 ))
  L "census ON evidence: banner='$banner' rows=$rows"
  echo "banner=$banner" > "$OD/census_on_evidence.txt"
  echo "tsv=$CTSV" >> "$OD/census_on_evidence.txt"
  echo "rows=$rows" >> "$OD/census_on_evidence.txt"
  echo "rows_including_header=$(wc -l < "$CTSV")" >> "$OD/census_on_evidence.txt"
  sha256sum "$CTSV" | sed 's/^/sha256:/' >> "$OD/census_on_evidence.txt"
else
  newfiles=$(find "$CEDIR" -newer "$MARK" -type f)
  bannerc=$(grep -c 'P006_CENSUS' "$log" || true)
  predn=$(python3 -c "import json,sys; recs=[json.loads(l) for l in open('$REC')]; print(recs[-1].get('completion_tokens'))" 2>/dev/null || echo ERR)
  {
    echo "probe: census OFF (env unset)"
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
guards; modules
L "==== $RUN END rc=$rc"
exit $rc
