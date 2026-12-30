#!/bin/bash
# S7-07 per-run driver (108k W4 ablation). usage: bash s707_run.sh <runname>
# runnames (W4 run table; K3 idx_topk NOT run -- R3 retreat confirmed S7-06, plan R3 no re-hash):
#   k108_warm     warmup for the NEW p007ablate bin (census OFF, NON-measurement; JIT/load evidence;
#                 census-off + ablate-off zero-output probe, C-4 form)
#   k108_base     measurement (census ON, P007_ABLATE unset; matched baseline; C1 PASS-BASE)
#   k108_K2_fa    measurement (census ON, P007_ABLATE=fa; C1 PASS-FIRING mask=32)
# One llama-server process per run, one census TSV per census-ON run (serial; no shared TSV).
# rc: 0 ok | 2 window-halt BAD | 3 C1 non-firing window-HALT | 4 R3 retreat (arm not ablatable)
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s707_lib.sh"
RUN=${1:?usage: s707_run.sh RUNNAME}
CURRENT_RUN=$RUN
s707_setvars; s707_env8
s707_runspec "$RUN"

OD=$S707/runs/$RUN
if [ -e "$OD" ]; then
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  mv "$OD" "$OD.superseded-$TS" && L "superseded existing $OD -> $OD.superseded-$TS"
fi
mkdir -p "$OD"

guards; bin_check
FIXSHA=$(fixture_check "$FIX108" "$FIX108_SHA_EXPECT")
L "fixture MATCH $FIX108 sha256=$FIXSHA"

if [ "$CENSUS" = 1 ]; then
  CTSV=$CEDIR/$RUN.tsv
  [ -e "$CTSV" ] && bad "census TSV pre-exists (would mix rows): $CTSV"
else
  CTSV=-
fi
MARK=$OD/.censusdir-marker
touch "$MARK"
conditions "$RUN" "$FIX108 sha256=$FIXSHA" "$OD"

# ---- pre-run evidence: JIT cache snapshot + page cache state (S7-03 108k procedure) ----
neo_snap > "$OD/jit_before.txt"; L "jit before: $(cat "$OD/jit_before.txt")"
PC_B=$(pcache_kb); L "page cache before load: buff/cache=${PC_B} kB"
echo "$(date -u +%FT%T.%3NZ) $RUN jit_pre $(cat "$OD/jit_before.txt") pagecache_kb=$PC_B" >> "$TL"

if [ "$CENSUS" = 1 ]; then export GGML_SYCL_GRAPH_CENSUS=$CTSV; else unset GGML_SYCL_GRAPH_CENSUS 2>/dev/null || true; fi
if [ -n "$TOK" ]; then export P007_ABLATE=$TOK; else unset P007_ABLATE 2>/dev/null || true; fi
L "==== $RUN START ablate=${TOK:-NONE} census=$CENSUS npred=$NPRED (P007_ABLATE=${TOK:-unset})"
tl "$RUN start ablate=${TOK:-base} census=$CENSUS npred=$NPRED mask=$MASK fixture_sha=${FIXSHA:0:16}"

R3=""
vram_poll_start "$OD/vram_poll.tsv"
if ! start_server "$OD/server.log"; then
  if [ -n "$TOK" ]; then
    R3="server exited/stalled during load (ablation arm; load cap 24 min incl. monitor caps)"
    stop_server; vram_poll_stop
    rc=41
  else
    tail -30 "$OD/server.log"
    vram_poll_stop
    bad "$RUN: $([ "$RUN" = k108_warm ] && echo WARM || echo BASE) arm server failed to load at 108k - window halt"
  fi
else
  monitor "$RUN" "$CENSUS" "$CTSV" "$OD/server.log"
  # post-load (pre-request) VRAM (108k load-path evidence; S7-03 peak 35.2/40 GB)
  vram > "$OD/vram_postload.txt"; L "vram post-load: $(cat "$OD/vram_postload.txt")"
  python3 "$L0TOOL" 2>/dev/null | grep '^MOD' | sed "s/^/$(date -u +%FT%T.%3NZ) /" >> "$OD/vram_poll.tsv"
  REC=$OD/requests.jsonl
  t0=$SECONDS
  tl "$RUN request_send npred=$NPRED"
  PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$ASK" "$RUN" comp "$FIX108" "$NPRED" false 1234 0
  rc=$?
  tl "$RUN request_done rc=$rc wall_total_s=$((SECONDS - t0))"
  L "request rc=$rc wall_total_s=$((SECONDS - t0))"
  if [ "$rc" != 0 ]; then
    if ! kill -0 "$SRV_PID" 2>/dev/null && [ -n "$TOK" ]; then
      R3="server died during request (rc=$rc; a prior S707-ABORT line in timeline.txt marks a declared harness-cap kill)"
    elif [ -z "$TOK" ]; then
      stop_server; vram_poll_stop; bad "$RUN: $([ "$RUN" = k108_warm ] && echo WARM || echo BASE) arm request failed rc=$rc - window halt"
    else
      stop_server; vram_poll_stop; bad "$RUN: request failed rc=$rc but server alive (not a crash signature) - window halt"
    fi
  fi
  stop_server
  vram_poll_stop
fi
neo_snap > "$OD/jit_after.txt"; L "jit after: $(cat "$OD/jit_after.txt")"
PC_A=$(pcache_kb); echo "$(date -u +%FT%T.%3NZ) $RUN jit_post $(cat "$OD/jit_after.txt") pagecache_kb=$PC_A" >> "$TL"
log=$OD/server.log

# ---- ablation banner (3-point check part 1: banner text vs run table token) ----
abline=$(grep -m1 '\[P007_ABLATE\]' "$log" 2>/dev/null || true)
if [ -n "$TOK" ]; then
  echo "p007_ablate_banner=${abline:-MISSING}" > "$OD/ablate_banner.txt"
  { [ -n "$abline" ] && echo "$abline" | grep -q "ablation ON mask=$TOK"; } \
    || { [ -n "$R3" ] || { tail -20 "$log"; bad "$RUN: ablation banner missing/wrong although arm=$TOK"; }; }
else
  [ -z "$abline" ] || { tail -20 "$log"; bad "$RUN: non-ablation arm shows an ablation banner: $abline"; }
  echo "p007_ablate_banner=(none, correct for $RUN)" > "$OD/ablate_banner.txt"
fi

# ---- census ON/OFF evidence ----
banner=$(grep -m1 '\[P006_CENSUS\]' "$log" 2>/dev/null || true)
if [ "$CENSUS" = 1 ]; then
  if [ -f "$CTSV" ]; then
    rows=$(( $(wc -l < "$CTSV") - 1 ))
    cols=$(head -1 "$CTSV" | awk -F'\t' '{print NF}')
    L "census ON evidence: banner='${banner:-MISSING}' rows=$rows cols=$cols"
    { echo "banner=${banner:-MISSING}"; echo "tsv=$CTSV"; echo "rows=$rows"; echo "cols=$cols";
      echo "rows_including_header=$(wc -l < "$CTSV")"; sha256sum "$CTSV" | sed 's/^/sha256:/'; } > "$OD/census_on_evidence.txt"
  else
    rows=0
    { echo "banner=${banner:-MISSING}"; echo "tsv=MISSING rc=$rc (partial run - see monitor.txt)"; } > "$OD/census_on_evidence.txt"
  fi
else
  newfiles=$(find "$CEDIR" -newer "$MARK" -type f)
  bannerc=$(grep -c 'P006_CENSUS' "$log" 2>/dev/null || true)
  predn=$(python3 -c "import json,sys; recs=[json.loads(l) for l in open('$REC')]; print(recs[-1].get('completion_tokens'))" 2>/dev/null || echo ERR)
  {
    echo "probe: census OFF + P007_ABLATE unset (warm arm = zero-output probe, C-4 form)"
    echo "census_dir=$CEDIR"
    echo "census_dir_new_files=[$newfiles]"
    echo "server_log_p006_census_lines=$bannerc"
    echo "server_log_p007_ablate_lines=$(grep -c 'P007_ABLATE' "$log" 2>/dev/null || true)"
    echo "workload_executed_completion_tokens=$predn"
  } > "$OD/census_off_probe.txt"
  L "census OFF probe: new_files=[$newfiles] banner_lines=$bannerc completion_tokens=$predn"
  { [ -z "$newfiles" ] && [ "$bannerc" = 0 ] && [ "$predn" != ERR ] && [ "$predn" != None ]; } \
    || bad "$RUN: OFF probe unexpected (see $OD/census_off_probe.txt)"
  rows=0
fi

# ---- acceptance / assert scan (lesson S7-06: include abort patterns) ----
grep -E 'draft acceptance' "$log" 2>/dev/null > "$OD/acceptance_lines.txt" || true
L "acceptance lines: $(wc -l < "$OD/acceptance_lines.txt") (last: $(tail -1 "$OD/acceptance_lines.txt" | cut -c1-120))"
grep -c -E 'GGML_ASSERT|UR_RESULT_ERROR|ggml_abort|aborted' "$log" 2>/dev/null | sed 's/^/assert_or_UR=/' | tee "$OD/assert_scan.txt"
gzip -kf "$log"

# ---- C1 firing signature (3-point check parts 2+3: abl_mask column vs run table) ----
if [ "$rows" -gt 0 ]; then
  python3 - "$CTSV" "$MASK" "${TOK:-}" "$OD/firing_signature.txt" "$RUN" <<'PYEOF' >/dev/null 2>&1
import csv, sys
tsv, mask_s, tok, out, run = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
mask = int(mask_s)
CLS = ["fa","idx_topk","gdn_conv","copy","small"]
rows = list(csv.DictReader(open(tsv), delimiter="\t"))
ncol = {len(r) for r in rows}
bad_mask = sum(1 for r in rows if int(r["abl_mask"]) != mask)
skipsum = {c: sum(int(r["abl_skip_" + c]) for r in rows) for c in CLS}
covgap = sum(1 for r in rows if int(r["cov_gap"]) != 0)
cov_ok = all(sum(int(r["n_"+c]) for c in ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]) == int(r["n_computed"]) for r in rows)
probs = []
if ncol != {59}: probs.append(f"col count set {ncol} != {{59}}")
if bad_mask: probs.append(f"rows with abl_mask != {mask}: {bad_mask}")
if covgap: probs.append(f"cov_gap nonzero rows: {covgap}")
if not cov_ok: probs.append("sum(n_class) != n_computed on some row")
if tok == "":
    if any(skipsum.values()): probs.append(f"BASE arm nonzero abl_skip sums: {skipsum}")
    verdict = "PASS-BASE"
else:
    if skipsum[tok] <= 0: probs.append(f"NON-FIRING: abl_skip_{tok} sum == 0 on arm {tok}")
    for c in CLS:
        if c != tok and skipsum[c] != 0: probs.append(f"unexpected abl_skip_{c}={skipsum[c]} on single-class arm {tok}")
    verdict = "PASS-FIRING"
with open(out, "w") as f:
    f.write(f"== C1 firing signature (arm={run}; expected abl_mask={mask}; class={tok or 'NONE (base)'}) ==\n")
    f.write(f"rows={len(rows)} col_count_set={sorted(ncol)} all_abl_mask_as_expected={'yes' if not bad_mask else 'NO ('+str(bad_mask)+')'}\n")
    f.write("abl_skip_sums: " + " ".join(f"{c}={skipsum[c]}" for c in CLS) + "\n")
    f.write(f"cov_gap_nonzero_rows={covgap} sum_class_eq_n_computed_all_rows={cov_ok}\n")
    for p in probs: f.write("PROBLEM: " + p + "\n")
    f.write(f"VERDICT: {verdict if not probs else 'FAIL'}\n")
sys.exit(0 if not probs else 1)
PYEOF
  c1rc=$?
  echo "three_point_check: banner='${abline:-n/a(base)}' | abl_mask_column==${MASK} | run_table_token='${TOK:-base}'" >> "$OD/firing_signature.txt"
  L "C1 check rc=$c1rc -> $(grep -E '^VERDICT' "$OD/firing_signature.txt" | tail -1)"
  if [ "$c1rc" != 0 ]; then
    if [ -z "$R3" ]; then
      guards
      L "$RUN: C1 FIRING-SIGNATURE FAIL -> STOP (do not continue the window; report owner via Row)"
      exit 3
    else
      echo "NOTE: C1 problems recorded on a crashed arm (R3 classification dominates)" >> "$OD/firing_signature.txt"
    fi
  fi
else
  if [ "$CENSUS" = 1 ]; then
    echo "== C1 firing signature ==" > "$OD/firing_signature.txt"
    echo "census TSV missing/empty (rows=0)" >> "$OD/firing_signature.txt"
    [ -z "$R3" ] && { bad "$RUN: census TSV missing on a completed run - window halt"; }
  fi
fi

# ---- R3 retreat bookkeeping ----
if [ -n "$R3" ]; then
  { echo "== R3 retreat: ablation not possible for this arm (plan 10_plan.md v1 R3; never hack through) =="
    echo "class=${TOK} reason: $R3"
    echo "assert_scan=$(cat "$OD/assert_scan.txt")"
    echo "server_log_tail50:"; zcat "$log.gz" | tail -50
  } > "$OD/ablation_not_possible.txt"
  L "$RUN: R3 retreat declared ($R3) -> rc=4, window may continue"
  guards
  tl "$RUN end rc=4 r3=1"
  exit 4
fi

guards
tl "$RUN end rc=$rc"
L "==== $RUN END rc=$rc"
exit $rc
