#!/bin/bash
# S8-04 per-run driver (packet-008 W2: p008-probe firing + read-width at 108k). usage: bash s804_run.sh <arm>
# arms:
#   w2_k108_warm_off   warm-up run (NON-measured): dflash, census ON + probe OFF. Doubles as
#                      (a) OFF-probe column-structure control @108k (53-col TSV, 0 probe banners),
#                      (b) C2 base reproduction @108k (greedy sha vs S7-03 genealogy),
#                      (c) probe-L1 perturbation denominator vs w2_k108_verify_on (census ON both).
#                      JIT before/after snapshots = acceptance 9 warm-up trace record.
#   w2_k108_verify_on  dflash, probe L1 MEASURED. hypothesis cells 11/12 (108k verify).
#   w2_k108_decode_on  nospec, probe L1 MEASURED + [FA-DISP] cross-check (C5 cap: this 1 arm).
#                      hypothesis cells 9/10 (108k decode: sparse gather 2560; sel_cap 2051 to verify).
#   w2_short_censoff   census OFF + probe unset: zero-file probe (S7-02/S8-03 C-4 form) + greedy sha short.
# Level 2 NOT run here (C4: verification short runs only; W1 already measured mask structure).
# One llama-server process per arm, one census TSV per census-ON arm (serial; no shared TSV).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S804DIR=${S804DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s804}
source "$SELF_DIR/s804_lib.sh"
RUN=${1:?usage: s804_run.sh ARM}
CURRENT_RUN=$RUN
s804_setvars; s804_env8
# instrument env hygiene: always start from unset, then arm-specific exports below
unset GGML_SYCL_FA_PROBE 2>/dev/null || true
unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true
unset GGML_SYCL_MKL_FA_DEBUG 2>/dev/null || true

case "$RUN" in
  w2_k108_warm_off)    variant=dflash; probe=0; census=1; fixture=$FIX108;   npred=32
                       base_sha=$SHA_BASE_K108;  base_src="packet-007/S7-03 k108_* runs/requests.jsonl (4 runs identical), seed 1234, npred 32, prompt 109158"
                       hard=2400; stall=600; reqto=1500; fa_disp=0 ;;
  w2_k108_verify_on)   variant=dflash; probe=1; census=1; fixture=$FIX108;   npred=32
                       base_sha=$SHA_BASE_K108;  base_src="packet-007/S7-03 k108_* runs/requests.jsonl (4 runs identical), seed 1234, npred 32, prompt 109158"
                       hard=2400; stall=600; reqto=1500; fa_disp=0 ;;
  w2_k108_decode_on)   variant=nospec; probe=1; census=1; fixture=$FIX108;   npred=32
                       base_sha=$SHA_BASE_K108;  base_src="packet-007/S7-03 k108_* runs/requests.jsonl (4 runs identical incl. nospec), seed 1234, npred 32, prompt 109158"
                       hard=2400; stall=600; reqto=1500; fa_disp=1 ;;
  w2_short_censoff)    variant=dflash; probe=0; census=0; fixture=$FIXSHORT; npred=64
                       base_sha=$SHA_BASE_SHORT; base_src="packet-007/S7-02 short_* runs/requests.jsonl, seed 1234, npred 64"
                       hard=600;  stall=300; reqto=780;  fa_disp=0 ;;
  *) bad "unknown arm $RUN" ;;
esac

OD=$S804DIR/runs/$RUN
if [ -e "$OD" ]; then
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  mv "$OD" "$OD.superseded-$TS" && L "superseded existing $OD -> $OD.superseded-$TS"
fi
mkdir -p "$OD"

guards; modules; bin_check
if [ "$fixture" = "$FIX108" ]; then FIXSHA=$(fixture_check "$fixture" "$FIX108_SHA_EXPECT"); else FIXSHA=$(fixture_check "$fixture" "$FIXSHORT_SHA_EXPECT"); fi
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
  0) pdesc="OFF (unset): probe output must be zero (53-col / no P008 banner)"; gate_mode=off ;;
esac
MARK=$OD/.censusdir-marker
touch "$MARK"

# exports MUST precede the conditions write (S8-03 D3 fix kept)
if [ "$census" = 1 ]; then export GGML_SYCL_GRAPH_CENSUS=$CTSV; else unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true; fi
case "$probe" in 1) export GGML_SYCL_FA_PROBE=1 ;; *) unset GGML_SYCL_FA_PROBE 2>/dev/null || true ;; esac
if [ "$fa_disp" = 1 ]; then export GGML_SYCL_MKL_FA_DEBUG=1; fi
conditions "$RUN" "$variant" "$pdesc" "$cdesc" "$fixture sha256=$FIXSHA" "$OD"

# acceptance 9: JIT snapshot BEFORE (hard: 398 files / 731680 kB; delta = stop-and-report)
jit_check "$OD" before
PC_B=$(pcache_kb); L "page cache before load: buff/cache=${PC_B} kB"

L "==== $RUN START variant=$variant probe=${probe} census=$census npred=$npred fa_disp=$fa_disp"
tl "$RUN start variant=$variant probe=${probe} census=$census npred=$npred fixture_sha=${FIXSHA:0:16}"
vram_poll_start "$OD/vram_poll.tsv"
start_server "$variant" "$OD/server.log"
vram > "$OD/vram_postload.txt"; L "vram post-load: $(cat "$OD/vram_postload.txt")"
python3 "$L0TOOL" 2>/dev/null | grep '^MOD' | sed "s/^/$(date -u +%FT%T.%3NZ) /" >> "$OD/vram_poll.tsv"
PC_M=$(pcache_kb); echo "$(date -u +%FT%T.%3NZ) $RUN vram_postload $(cat "$OD/vram_postload.txt") pagecache_kb=$PC_M" >> "$TL"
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
vram_poll_stop
PC_A=$(pcache_kb); echo "$(date -u +%FT%T.%3NZ) $RUN jit_pre_evidence pagecache_kb=$PC_A" >> "$TL"
# acceptance 9: JIT snapshot AFTER (hard)
jit_check "$OD" after

# ---- evidence extraction ----
log=$OD/server.log
p006c=$(grep -c '\[P006_CENSUS\]' "$log" 2>/dev/null || true); p006c=${p006c:-0}
p008c=$(grep -c 'P008_FA_PROBE' "$log" 2>/dev/null || true); p008c=${p008c:-0}
if [ "$census" = 1 ] && [ "$probe" = 1 ]; then
  # probe-ON arm: 64-col TSV + C1/C4 in-run gate (s803_c1_gate.sh logic byte-identical, R1 scoped)
  [ "$p006c" != 0 ] || bad "$RUN: census banner missing although census ON"
  [ "$p008c" != 0 ] || bad "$RUN: probe startup banner [P008_FA_PROBE] missing although probe ON"
  [ -f "$CTSV" ] || bad "$RUN: census TSV missing: $CTSV"
  rows=$(( $(wc -l < "$CTSV") - 1 ))
  cols=$(head -1 "$CTSV" | awk -F'\t' '{print NF}')
  L "census ON evidence: rows=$rows cols=$cols p006lines=$p006c p008lines=$p008c"
  { echo "banner_lines_p006=$p006c banner_lines_p008=$p008c"; echo "tsv=$CTSV"; echo "rows=$rows"; echo "cols=$cols"; echo "rows_including_header=$(wc -l < "$CTSV")"; sha256sum "$CTSV" | sed 's/^/sha256:/'; } > "$OD/census_on_evidence.txt"
  bash "$SELF_DIR/s804_c1_gate.sh" "$CTSV" "$gate_mode" > "$OD/c1_gate.txt" 2>&1
  grc=$?
  echo "gate_rc=$grc mode=$gate_mode" >> "$OD/c1_gate.txt"
  if [ "$grc" != 0 ]; then
    tl "$RUN C1_C4_GATE_STOP rc=$grc"
    bad "$RUN: C1/C4 in-run gate STOP (see $OD/c1_gate.txt) -- batch must not proceed"
  fi
elif [ "$census" = 1 ] && [ "$probe" = 0 ]; then
  # census ON + probe OFF (warm/OFF-probe control): must be 53-col, zero P008 banner
  [ "$p006c" != 0 ] || bad "$RUN: census banner missing although census ON"
  [ "$p008c" = 0 ] || bad "$RUN: probe banner present although probe OFF ($p008c lines)"
  [ -f "$CTSV" ] || bad "$RUN: census TSV missing: $CTSV"
  rows=$(( $(wc -l < "$CTSV") - 1 ))
  cols=$(head -1 "$CTSV" | awk -F'\t' '{print NF}')
  [ "$cols" = 53 ] || bad "$RUN: probe-OFF census TSV cols=$cols != 53 (probe leaked columns)"
  { echo "banner_lines_p006=$p006c banner_lines_p008=$p008c"; echo "tsv=$CTSV"; echo "rows=$rows"; echo "cols=$cols"; sha256sum "$CTSV" | sed 's/^/sha256:/'; } > "$OD/census_on_evidence.txt"
  echo "purpose=OFF-probe control @108k (warm non-measured; 53-col + zero banner) + perturbation denominator" > "$OD/off_probe_evidence.txt"
else
  # census OFF + probe unset: S7-02 C-4 zero-output probe
  newfiles=$(find "$CEDIR" -newer "$MARK" -type f)
  [ "$p006c" = 0 ] || bad "$RUN: census banner lines=$p006c although census OFF"
  [ "$p008c" = 0 ] || bad "$RUN: probe banner lines=$p008c although probe unset"
  predn=$(python3 -c "import json,sys; recs=[json.loads(l) for l in open('$REC')]; print(recs[-1].get('completion_tokens'))" 2>/dev/null || echo ERR)
  {
    echo "probe: census OFF + probe unset (both env unset)"
    echo "census_dir=$CEDIR"
    echo "census_dir_new_files=[$newfiles]"
    echo "server_log_p006_census_lines=$p006c server_log_p008_probe_lines=$p008c"
    echo "workload_executed_completion_tokens=$predn"
  } > "$OD/census_off_probe.txt"
  L "census OFF probe: new_files=[$newfiles] p006=$p006c p008=$p008c completion=$predn"
  { [ -z "$newfiles" ] && [ "$p006c" = 0 ] && [ "$predn" != ERR ] && [ "$predn" != None ]; } \
    || { tl "$RUN OFF_PROBE_STOP"; bad "$RUN: OFF probe unexpected (see $OD/census_off_probe.txt)"; }
fi

# greedy content sha lineage: HARD on EVERY arm (D5 absolute; C2 field guarantee; S7-03/S8-03 lineage)
greedy_check "$RUN" "$OD" "$base_sha" "$base_src"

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
