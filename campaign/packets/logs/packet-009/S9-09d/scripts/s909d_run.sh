#!/bin/bash
# [TAG_P009] S9-09d single W5 run (Arc; ablation window fa@108k, instrument p009-ablate@98dc8b9ae -
# bin identical to W4, ZERO code change). Usage: bash s909d_run.sh <run-name> <mode> <variant> <greedy-expect>
#   mode    = base | abl  (OFF arm NOT run: inertness closed in W4 on the SAME bin, transfer valid)
#             base = env9 + census ON, P009_ABLATE unset (D2 canon 108k HARD + matched-base for ceiling)
#             abl  = env9 + census ON + P009_ABLATE=fa (ablation arm; output INVALID by design)
#   variant = dflash (W5 arm set is verify-shape only)
#   greedy-expect = canon | recorded   (canon = HARD match vs a2433232.. 108k genealogy sha; base only)
# Fixture is s701-108k.txt for every arm; npred=32 (S7-03/S9-07 verbatim). ASK_CAP_K108=1200.
# Sequence = s909b_run.sh (W4 proven) + S9-07 108k extras (vram poller, monitor, page cache).
# rc contract (S7-06 lineage): 0=ok  2=BAD window STOP (infra/D2/LOAD death/struct violation)
#                              3=C1 NO-FIRING window STOP  4=R3 retreat (ablate cap-kill) window CONTINUES
# Firing audit (CR-S9-09C advisory C1 AND-formula, computed IN-RUN from raw census + rc + file,
# banner NOT sufficient alone; recomputed INDEPENDENTLY post-window by s909d_ceiling.py):
#   rc=0 AND census-exists AND >=1 row (abl_mask=32 AND abl_skip_fa>0)
#   arming audit: every census row BEFORE the first n_idx_topk>0 row (flush order) has abl_skip_fa=0;
#                 first idx row must be row_kind=target and seq>=12 (W2/W3 genealogy; load rows carry no idx);
#   cov_gap=0 on every row; foreign skip classes all zero; armed banner exactly once (corroboration).
# Base arm extra: census 53-col header == W2 canon BYTES (cmp) + zero ablate banner.
# All env assignments PER-COMMAND (C7); census paths NEW per run; ask stdout captured to file
# (W1 lesson) with real exit rc via timeout (no pipe-swallowed rc).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s909d_lib.sh"
[ $# -eq 4 ] || bad "usage: s909d_run.sh <run> <base|abl> <dflash> <canon|recorded>"
CURRENT_RUN=$1; MODE=$2; VARIANT=$3; GREEDY_MODE=$4
[[ "$MODE" =~ ^(base|abl)$ ]] || bad "bad mode $MODE"
[ "$VARIANT" = dflash ] || bad "W5 arm set is dflash-only (variant=$VARIANT)"
NPRED=32
FIXTURE=$FIX108; FIXSHA=$FIX108_SHA_EXPECT
ASK_CAP=$ASK_CAP_K108
if [ "$GREEDY_MODE" = canon ]; then
  [ "$MODE" = base ] || bad "canon greedy only for base arms"
  GREEDY_EXPECT=$SHA_BASE_K108; GREEDY_SRC="S7-03/S9-07 108k lineage (lineage_canon S9-02 S2; chain closed in W3)"
else GREEDY_EXPECT=NONE; GREEDY_SRC="no canon for this arm class (sha recorded only; abl output invalid by design)"; fi

s909d_setvars
mkdir -p "$S909DIR/runs" "$S909DIR/census"
OD=$S909DIR/runs/$CURRENT_RUN
[ -e "$OD" ] && { TS=$(date -u +%Y%m%dT%H%M%SZ); mv "$OD" "$OD.superseded-$TS"; L "superseded $OD -> $OD.superseded-$TS"; }
mkdir -p "$OD"
TS=$(date -u +%Y%m%dT%H%M%SZ)
CENS=$CEDIR/$CURRENT_RUN-$TS.tsv
MARK=$OD/.censusdir-marker
touch "$MARK"
SERVER_LOG=$OD/server.log
REC=$OD/requests.jsonl

say_all(){ guards; modules; bin_check; ask_check; fixture_check "$FIXTURE" "$FIXSHA" >/dev/null && L "fixture sha OK (k108)"; }

# --- env fragment per mode (per-command only) ---
EXTRA=()
CENS_DESC="OFF"
ABL_DESC="unset (instrument inert)"
P009_DESC="ENVU tripwire unsets (P009_CPY_SPLIT/P009_SKIP/P007_ABLATE/P007_MEAS_MODE/P009_ABLATE)"
ROLE=""
CENS_FLAG=0
case "$MODE" in
  base)  EXTRA=(GGML_SYCL_GRAPH_CENSUS="$CENS"); CENS_DESC="ACTUAL GGML_SYCL_GRAPH_CENSUS=$CENS (53-col OFF-schema)"; ROLE="D2 canon 108k (a2433232.. HARD) + matched-base for ceiling"; CENS_FLAG=1;;
  abl)   EXTRA=(GGML_SYCL_GRAPH_CENSUS="$CENS" P009_ABLATE=fa); CENS_DESC="ACTUAL GGML_SYCL_GRAPH_CENSUS=$CENS (59-col armed schema)"; ABL_DESC="fa (armed; census-ON required by interlock)"; P009_DESC="P009_ABLATE=fa only; P009_SKIP removed BY NAME (advisory C2)"; ROLE="PRIMARY GATE arm (fa@108k ceiling; S9-09c FIRE decision w5_decision.md)"; CENS_FLAG=1;;
esac

say "run $CURRENT_RUN mode=$MODE variant=$VARIANT fixture=k108 npred=$NPRED role=$ROLE"
tl "$CURRENT_RUN begin mode=$MODE variant=$VARIANT fixture=k108 role=$ROLE"
say_all
jit_check "$OD" before
PC_B=$(pcache_kb); L "page cache before load: buff/cache=${PC_B} kB"
tl "$CURRENT_RUN pagecache_before_kb=$PC_B"

conditions "$CURRENT_RUN" "$VARIANT" "$CENS_DESC" "$ABL_DESC" "$P009_DESC" "k108($FIXSHA)" "$ROLE" "$OD"

t0=$SECONDS
vram_poll_start "$OD/vram_poll.tsv"
start_server "$VARIANT" "$SERVER_LOG" "${EXTRA[@]}"
qmax_dump_evidence "$OD"
vram > "$OD/vram_postload.txt"; L "vram post-load: $(cat "$OD/vram_postload.txt")"
python3 "$L0TOOL" 2>/dev/null | grep '^MOD' | sed "s/^/$(date -u +%FT%T.%3NZ) /" >> "$OD/vram_poll.tsv"
PC_M=$(pcache_kb); tl "$CURRENT_RUN vram_postload $(cat "$OD/vram_postload.txt") pagecache_kb=$PC_M"
monitor "$CURRENT_RUN" "$CENS_FLAG" "${CENS}" "$SERVER_LOG"

say "ask (fixture=k108 npred=$NPRED cap=${ASK_CAP}s)"
tl "$CURRENT_RUN ask_begin cap=$ASK_CAP"
AT0=$SECONDS
timeout "$ASK_CAP" env PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$ASK" "$CURRENT_RUN" comp "$FIXTURE" "$NPRED" false 1234 0 > "$OD/ask_out.txt" 2>&1
ASK_RC=$?
tl "$CURRENT_RUN ask_end rc=$ASK_RC wall_s=$((SECONDS - AT0))"
sed 's/^/[ask] /' "$OD/ask_out.txt"
stop_server
vram_poll_stop
PC_A=$(pcache_kb); tl "$CURRENT_RUN pagecache_after_kb=$PC_A"

if [ "$ASK_RC" = 124 ]; then
  # request-phase cap hit (R3 retreat protocol):
  { echo "R3 retreat: ask hit per-arm cap ${ASK_CAP}s at $(date -u +%FT%TZ)"
    echo "mode=$MODE fixture=k108 ask_wall_s=$((SECONDS - AT0))"
    tail -20 "$OD/monitor.txt" 2>/dev/null
    echo "-- census rows so far --"; wc -l "$CENS" 2>/dev/null
    echo "-- server log tail --"; tail -30 "$SERVER_LOG"
  } > "$OD/ablation_not_possible.txt"
  if [ "$MODE" = abl ]; then
    tl "$CURRENT_RUN R3_RETREAT cap=$ASK_CAP"
    retreat "$CURRENT_RUN: mid-request cap hit (ablate arm) -> retreat, window continues"
  else
    tl "$CURRENT_RUN CAP_STOP_nonablative rc=2"
    bad "$CURRENT_RUN: cap hit on $MODE arm (unexpected; window STOP)"
  fi
fi

# --- post evidence ---
sha256sum "$SERVER_LOG" | cut -d' ' -f1 > "$OD/server_log_sha.txt"
grep -iE "indexer|index_|kpool" "$SERVER_LOG" | sort -u > "$OD/hparams_indexer.txt" || true
grep -cE "GGML_ASSERT|CHECK failed|signal=ABRT|terminate called|ggml_abort" "$SERVER_LOG" > "$OD/assert_scan.txt" || echo 0 > "$OD/assert_scan.txt"
BANNER=$(grep -ci "P009" "$SERVER_LOG" || true); echo "p009_banner_lines=$BANNER (note: census banner echoes census path containing p009-run -> informational only)" > "$OD/banner_scan.txt"
ARMED=$(grep -c "armed: mask=fa" "$SERVER_LOG" || true); echo "ablate_armed_banner_lines=$ARMED (expect 1 iff mode=abl; 0 otherwise)" > "$OD/armed_banner_scan.txt"
grep "draft acceptance" "$SERVER_LOG" > "$OD/acceptance_lines.txt" || true

if [ "$MODE" = base ]; then
  { echo "census_rows=$(wc -l < "$CENS" 2>/dev/null || echo MISSING)"; } > "$OD/stream_stats.txt"
  [ -s "$CENS" ] || { tl "$CURRENT_RUN STREAM_MISSING"; bad "base: census missing/empty"; }
  head -1 "$CENS" > "$OD/census_header.txt"
  if cmp -s "$OD/census_header.txt" "$CANON53"; then HDR=BYTE-MATCH; else HDR=BYTE-MISMATCH; fi
  { echo "census_53col_header_vs_W2_canon: $HDR (canon: $CANON53 == S9-09a bundle canon53-header.txt)"
    echo "ablate_armed_banner_lines=$ARMED (expect 0)"
    echo "HEADER_VERDICT: $([ "$HDR" = BYTE-MATCH ] && [ "$ARMED" = 0 ] && echo PASS || echo FAIL)"
  } > "$OD/header_inertness.txt"
  grep -q "HEADER_VERDICT: PASS" "$OD/header_inertness.txt" || { tl "$CURRENT_RUN HEADER_INERT_FAIL"; cat "$OD/header_inertness.txt"; bad "base-arm census header/banner inertness FAILED (instrument OFF must be byte-identical)"; }
  L "base census header BYTE-MATCH vs W2 canon + zero armed banner (instrument OFF inert)"
fi

if [ "$MODE" = abl ]; then
  # in-run C1 firing audit (CR-S9-09C C1 AND-formula) recomputed here from the RAW census file:
  python3 - "$CENS" "$OD" "$ASK_RC" <<'PYEOF' > "$OD/firing_signature.txt" 2>&1
import csv, sys
cens, od, ask_rc = sys.argv[1], sys.argv[2], int(sys.argv[3])
rows = list(csv.DictReader(open(cens), delimiter="\t"))
cols = {len(r) for r in rows}
mask32 = sum(1 for r in rows if int(r["abl_mask"]) == 32)
fire_rows = [k for k, r in enumerate(rows) if int(r["abl_mask"]) == 32 and int(r["abl_skip_fa"]) > 0]
skip_fa_total = sum(int(r["abl_skip_fa"]) for r in rows)
foreign = {c: sum(int(r["abl_skip_" + c]) for r in rows)
           for c in ("idx_topk", "gdn_conv", "copy", "small")}
foreign_nonzero = {k: v for k, v in foreign.items() if v != 0}
covgap = sum(abs(int(r["cov_gap"])) for r in rows)
# arming audit (file/flush order): rows strictly before the first n_idx_topk>0 row must have abl_skip_fa==0
first_idx = next((k for k, r in enumerate(rows) if int(r["n_idx_topk"]) > 0), None)
pre_skips = sum(int(rows[k]["abl_skip_fa"]) for k in range(first_idx)) if first_idx else 0
idx_kind = rows[first_idx]["row_kind"] if first_idx is not None else "NO-IDX-ROW"
idx_seq = int(rows[first_idx]["seq"]) if first_idx is not None else -1
ok_rc = ask_rc == 0
ok_cols = cols == {59}
ok_mask = mask32 == len(rows) and len(rows) > 0
ok_fire = len(fire_rows) >= 1
ok_arm = first_idx is not None and pre_skips == 0
ok_idx = first_idx is not None and idx_kind == "target" and idx_seq >= 12
ok_cov = covgap == 0 and not foreign_nonzero
verdict = "PASS-FIRING" if (ok_rc and ok_cols and ok_mask and ok_fire and ok_arm and ok_idx and ok_cov) else "NO-FIRING/FAIL"
print(f"census_rows={len(rows)} cols={sorted(cols)} mask32_rows={mask32}")
print(f"abl_skip_fa_total={skip_fa_total} fire_rows(abl_mask=32 AND abl_skip_fa>0)={len(fire_rows)} first={fire_rows[0] if fire_rows else None}")
print(f"first_idx_row: index={first_idx} seq={idx_seq} row_kind={idx_kind}")
print(f"pre-B1 abl_skip_fa sum (rows strictly before first idx row)={pre_skips}")
print(f"cov_gap_sum={covgap} foreign_skips={foreign_nonzero or '{}'} full_skip_table={foreign}")
print(f"checks: rc0={ok_rc} cols59={ok_cols} mask_all_32={ok_mask} fired={ok_fire} arming={ok_arm} idx_genealogy={ok_idx} coverage={ok_cov}")
print(f"VERDICT: {verdict}")
sys.exit(0 if verdict == "PASS-FIRING" else 1)
PYEOF
  FIRING_RC=$?
  cat "$OD/firing_signature.txt" | sed 's/^/[S909D] firing| /'
  tl "$CURRENT_RUN FIRING rc=$FIRING_RC verdict=$(grep -o 'VERDICT: .*' "$OD/firing_signature.txt" | tail -1)"
  [ "$ARMED" = 1 ] || nofire "$CURRENT_RUN: armed banner count=$ARMED != 1 (corroboration; AND-formula rc below is authoritative)"
  [ "$FIRING_RC" = 0 ] || nofire "$CURRENT_RUN: C1 AND-formula FAILED (see firing_signature.txt) -> window STOP"
  L "abl firing audit PASS-FIRING (rc0 AND census AND abl_mask=32 AND abl_skip_fa>0 AND arming AND cov_gap=0)"
fi

# greedy content sha (HARD for base canon arm; recorded otherwise)
{
  predsha=$(python3 -c "import json; print(json.loads(open('$REC').read().splitlines()[-1])['content_sha256'])" 2>/dev/null || echo ERR)
  echo "content_sha256=$predsha"
  echo "expect=$GREEDY_EXPECT ($GREEDY_SRC)"
  if [ "$GREEDY_EXPECT" = NONE ]; then echo "GREEDY_VERDICT: RECORDED";
  elif [ "$predsha" = "$GREEDY_EXPECT" ]; then echo "GREEDY_VERDICT: MATCH"; else echo "GREEDY_VERDICT: MISMATCH"; fi
} > "$OD/greedy_sha_evidence.txt"
cat "$OD/greedy_sha_evidence.txt" | sed 's/^/[S909D] greedy| /'
grep -q "GREEDY_VERDICT: MISMATCH" "$OD/greedy_sha_evidence.txt" && { tl "$CURRENT_RUN GREEDY_MISMATCH"; bad "$CURRENT_RUN greedy MISMATCH (D2 chain broken at 108k)"; }

jit_check "$OD" after
[ "$(cat "$OD/assert_scan.txt")" = 0 ] || { tl "$CURRENT_RUN ASSERT_SCAN_HIT"; bad "assert/abort lines in server log"; }

guards
L "run $CURRENT_RUN END wall_s=$((SECONDS - t0))"
tl "$CURRENT_RUN end wall_s=$((SECONDS - t0))"
[ "$ASK_RC" = 0 ] || bad "ask rc=$ASK_RC (non-timeout failure)"
exit 0
