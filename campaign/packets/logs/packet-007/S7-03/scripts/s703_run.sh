#!/bin/bash
# S7-03 per-run driver (108k). usage: bash s703_run.sh <runname>
# runnames: k108_warm        warmup run (census OFF, NON-measurement; JIT/load evidence; also serves as
#                            108k-load-path OFF probe: zero-output check identical to C-4 form)
#           k108_verify_on   measurement (dflash, census ON -> TSV v2)
#           k108_decode_on   measurement (nospec,  census ON -> TSV v2)
#           k108_verify_off  optional 108k perturbation-ratio arm (census OFF probe, run only if time budget allows)
# One llama-server process per run, one census TSV per census-ON run (serial; no shared TSV).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s703_lib.sh"
RUN=${1:?usage: s703_run.sh RUNNAME}
CURRENT_RUN=$RUN
s703_setvars; s703_env8

case "$RUN" in
  k108_warm)       variant=dflash; census=0; npred=32; purpose="warmup (JIT/load evidence; EXCLUDED from measurement); doubles as 108k OFF-load-path probe" ;;
  k108_verify_on)  variant=dflash; census=1; npred=32; purpose="measurement verify arm (DFlash production shape)" ;;
  k108_decode_on)  variant=nospec; census=1; npred=32; purpose="measurement plain-decode arm" ;;
  k108_verify_off) variant=dflash; census=0; npred=32; purpose="perturbation-ratio OFF arm (census unset probe)" ;;
  *) bad "unknown run $RUN" ;;
esac

OD=$S703/runs/$RUN
if [ -e "$OD" ]; then
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  mv "$OD" "$OD.superseded-$TS" && L "superseded existing $OD -> $OD.superseded-$TS"
fi
mkdir -p "$OD"

guards; modules; bin_check
FIXSHA=$(fixture_check "$FIX108" "$FIX108_SHA_EXPECT")
L "fixture MATCH $FIX108 sha256=$FIXSHA"

if [ "$census" = 1 ]; then
  CTSV=$CEDIR/$RUN.tsv
  [ -e "$CTSV" ] && bad "census TSV pre-exists (would mix rows): $CTSV"
  cdesc="ON: GGML_SYCL_GRAPH_CENSUS=$CTSV (non-empty value; wall=entry+wait per banner)"
else
  CTSV=-
  cdesc="OFF probe: GGML_SYCL_GRAPH_CENSUS unset in server env (zero-output probe C-4 form)"
fi
MARK=$OD/.censusdir-marker
touch "$MARK"
conditions "$RUN" "$purpose" "$variant" "$cdesc" "$FIX108 sha256=$FIXSHA" "$OD"

# --- pre-run evidence: JIT cache snapshot + page cache state ---
neo_snap > "$OD/jit_before.txt"; L "jit before: $(cat "$OD/jit_before.txt")"
PC_B=$(pcache_kb); L "page cache before load: buff/cache=${PC_B} kB"
echo "$(date -u +%FT%T.%3NZ) $RUN jit_pre $(cat "$OD/jit_before.txt") pagecache_kb=$PC_B" >> "$TL"

if [ "$census" = 1 ]; then export GGML_SYCL_GRAPH_CENSUS=$CTSV; else unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true; fi

L "==== $RUN START variant=$variant census=$census npred=$npred"
tl "$RUN start variant=$variant census=$census npred=$npred fixture_sha=${FIXSHA:0:16}"
vram_poll_start "$OD/vram_poll.tsv"
start_server "$variant" "$OD/server.log"
monitor "$RUN" "$census" "$CTSV" "$OD/server.log"
# post-load (pre-request) VRAM + page cache (load evidence)
vram > "$OD/vram_postload.txt"; L "vram post-load: $(cat "$OD/vram_postload.txt")"
python3 "$L0TOOL" 2>/dev/null | grep '^MOD' | sed "s/^/$(date -u +%FT%T.%3NZ) /" >> "$OD/vram_poll.tsv"
PC_M=$(pcache_kb); echo "$(date -u +%FT%T.%3NZ) $RUN vram_postload $(cat "$OD/vram_postload.txt") pagecache_kb=$PC_M" >> "$TL"

REC=$OD/requests.jsonl
t0=$SECONDS
tl "$RUN request_send npred=$npred"
PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$ASK" "$RUN" comp "$FIX108" "$npred" false 1234 0
rc=$?
tl "$RUN request_done rc=$rc wall_total_s=$((SECONDS - t0))"
L "request rc=$rc wall_total_s=$((SECONDS - t0))"
stop_server
vram_poll_stop
neo_snap > "$OD/jit_after.txt"; L "jit after: $(cat "$OD/jit_after.txt")"
PC_A=$(pcache_kb); echo "$(date -u +%FT%T.%3NZ) $RUN jit_post $(cat "$OD/jit_after.txt") pagecache_kb=$PC_A" >> "$TL"

# ---- evidence extraction ----
log=$OD/server.log
banner=$(grep -m1 '\[P006_CENSUS\]' "$log" || true)
if [ "$census" = 1 ]; then
  [ -n "$banner" ] || bad "$RUN: census banner missing although census ON"
  if [ ! -f "$CTSV" ]; then
    echo "banner=$banner" > "$OD/census_on_evidence.txt"
    echo "tsv=MISSING rc=$rc (partial run - see monitor.txt)" >> "$OD/census_on_evidence.txt"
    bad "$RUN: census TSV missing: $CTSV (rc=$rc)"
  fi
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
