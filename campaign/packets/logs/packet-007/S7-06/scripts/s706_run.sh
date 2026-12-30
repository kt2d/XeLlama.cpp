#!/bin/bash
# S7-06 per-run ablation driver. usage: bash s706_run.sh <runname>
# runnames (owner W3 run table, all census-ON verify arms):
#   short_base short_K2_fa short_K3_idx_topk short_K4_gdn_conv short_K5_copy short_K6_small
#   k40_base   k40_K2_fa   k40_K3_idx_topk
# One llama-server process per run, one census TSV per run (serial; no shared TSV).
# rc: 0 ok | 2 window-halt BAD | 3 C1 non-firing window-HALT | 4 R3 retreat (arm not ablatable)
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s706_lib.sh"
RUN=${1:?usage: s706_run.sh RUNNAME}
CURRENT_RUN=$RUN
s706_setvars; s706_env8
s706_runspec "$RUN"

OD=$S706/runs/$RUN
if [ -e "$OD" ]; then
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  mv "$OD" "$OD.superseded-$TS" && L "superseded existing $OD -> $OD.superseded-$TS"
fi
mkdir -p "$OD"

guards; bin_check
FIXSHA=$(fixture_check "$FIXTURE" "$([ "$FIXTURE" = "$FIX40" ] && echo "$FIX40_SHA_EXPECT" || echo "$FIXSHORT_SHA_EXPECT")")
L "fixture MATCH $FIXTURE sha256=$FIXSHA"

CTSV=$CEDIR/$RUN.tsv
[ -e "$CTSV" ] && bad "census TSV pre-exists (would mix rows): $CTSV"
conditions "$RUN" "$FIXTURE sha256=$FIXSHA" "$OD"
tl "$RUN start ablate=${TOK:-base} npred=$NPRED mask=$MASK fixture_sha=${FIXSHA:0:16}"

export GGML_SYCL_GRAPH_CENSUS=$CTSV
if [ -n "$TOK" ]; then export P007_ABLATE=$TOK; else unset P007_ABLATE 2>/dev/null || true; fi
L "==== $RUN START ablate=${TOK:-NONE(base)} census=ON npred=$NPRED (P007_ABLATE=${TOK:-unset})"

R3=""
if ! start_server "$OD/server.log"; then
  if [ -z "$TOK" ]; then tail -30 "$OD/server.log"; bad "$RUN: BASE arm server failed to load - window halt"; fi
  R3="server exited during load (ablation arm)"
  stop_server
  rc=41
else
  REC=$OD/requests.jsonl
  t0=$SECONDS
  tl "$RUN request_send npred=$NPRED"
  PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$ASK" "$RUN" comp "$FIXTURE" "$NPRED" false 1234 0
  rc=$?
  tl "$RUN request_done rc=$rc wall_total_s=$((SECONDS - t0))"
  L "request rc=$rc wall_total_s=$((SECONDS - t0))"
  if [ "$rc" != 0 ]; then
    if ! kill -0 "$SRV_PID" 2>/dev/null && [ -n "$TOK" ]; then
      R3="server died during request (rc=$rc)"
    elif [ -z "$TOK" ]; then
      stop_server; bad "$RUN: BASE arm request failed rc=$rc - window halt"
    else
      stop_server; bad "$RUN: request failed rc=$rc but server alive (not a crash signature) - window halt"
    fi
  fi
  stop_server
fi
log=$OD/server.log

# ---- ablation banner (3-point check part 1: banner text vs run table token) ----
abline=$(grep -m1 '\[P007_ABLATE\]' "$log" || true)
if [ -n "$TOK" ]; then
  echo "p007_ablate_banner=${abline:-MISSING}" > "$OD/ablate_banner.txt"
  { [ -n "$abline" ] && echo "$abline" | grep -q "ablation ON mask=$TOK"; } \
    || { [ -n "$R3" ] || { tail -20 "$log"; bad "$RUN: ablation banner missing/wrong although arm=$TOK"; }; }
else
  [ -z "$abline" ] || { tail -20 "$log"; bad "$RUN: BASE arm shows an ablation banner: $abline"; }
  echo "p007_ablate_banner=(none, correct for base arm)" > "$OD/ablate_banner.txt"
fi

# ---- census ON evidence ----
banner=$(grep -m1 '\[P006_CENSUS\]' "$log" || true)
if [ -f "$CTSV" ]; then
  rows=$(( $(wc -l < "$CTSV") - 1 ))
  cols=$(head -1 "$CTSV" | awk -F'\t' '{print NF}')
  L "census ON evidence: banner='${banner:-MISSING}' rows=$rows cols=$cols"
  { echo "banner=${banner:-MISSING}"; echo "tsv=$CTSV"; echo "rows=$rows"; echo "cols=$cols";
    echo "rows_including_header=$(wc -l < "$CTSV")"; sha256sum "$CTSV" | sed 's/^/sha256:/'; } > "$OD/census_on_evidence.txt"
else
  rows=0
fi

# ---- acceptance / assert scan ----
grep -E 'draft acceptance' "$log" > "$OD/acceptance_lines.txt" || true
L "acceptance lines: $(wc -l < "$OD/acceptance_lines.txt") (last: $(tail -1 "$OD/acceptance_lines.txt" | cut -c1-120))"
grep -c -E 'GGML_ASSERT|UR_RESULT_ERROR' "$log" 2>/dev/null | sed 's/^/assert_or_UR=/' | tee "$OD/assert_scan.txt"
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
  echo "== C1 firing signature ==" > "$OD/firing_signature.txt"
  echo "census TSV missing/empty (rows=0)" >> "$OD/firing_signature.txt"
  [ -z "$R3" ] && { bad "$RUN: census TSV missing on a completed run - window halt"; }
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
