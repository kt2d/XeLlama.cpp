#!/bin/bash
# W1–W3 — H1 decode-window (D2 harness tg@131K, -ts 7/3, sampler ON face)
# args: <W-id 1|2|3> [<cap-s>] ; W1 additionally runs the §5-3 sampler A/B pair.
N=$1; CAP=${2:-4500}
source /tmp/opencode/task-b005/src/common.sh
env_setup
W="w${N}-h1-131k-20261212"
EXTRA=""
[ "$N" = "1" ] && EXTRA=" + sampler A/B pair (§5-3)"
window_init "$W" "$CAP" "H1 window $N/3: D2 harness decode tg@131K -ts 7/3 (warmup 16 + 300 measured, seed 42, n_threads=6 face) + in-window determinism leg (4096/64/seed20261212) + head/tail same-window anchors pp131+tg131 r2$EXTRA. Mode: S3=$S3MODE fallback face (§5-1: max REJECTED-partial/UNRESOLVED)."
attest pre || { window_close 0 attest-pre; echo H1_ABORT_ATTEST_PRE; exit 3; }
idle_baseline_ok || { echo "WINDOW_ABORT idle-baseline" >> "$LOG"; echo H1_ABORT_BASELINE; exit 3; }
identity_block || { echo "WINDOW_ABORT identity-face" >> "$LOG"; echo H1_ABORT_IDENTITY; exit 3; }
journal_start
sampler_start

# ---- head anchors (§8.3: pp131 then tg131, r2)
phase_check head-anchors 1900
d1cell anchor_head_pp131 7/3 131072 0 0 2
d1cell anchor_head_tg131 7/3 0 128 131072 2

# ---- (W1 only) sampler A/B pair: identical short decode segments ON/OFF (§5-3)
if [ "$N" = "1" ]; then
  phase_check ab-pair 400
  ab_leg() { # <tag> <with_sampler 0|1> <interval-ms>
    local tag=$1 ws=$2 int=$3
    local pid=""
    if [ "$ws" = "1" ] && [ "$S3MODE" != "GRANTED" ]; then
      # leg sampler matches declared window face at that rate (M rows @100 ms)
      local me=$(( 100 / int )); [ "$me" -lt 1 ] && me=1
      $R/bin/sysman_sampler --interval-ms "$int" --mem-every "$me" > "$R/ab_sampler_$tag.csv" 2>&1 & pid=$!
    fi
    LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 400 $R/bin/b005_decode --model $MODEL --ts 7/3 \
      --depth 4096 --warmup 16 --measure 300 --seed 42 > "$R/ab_$tag.timeline" 2> "$R/ab_$tag.log"
    local rc=$?
    [ -n "$pid" ] && { kill $pid 2>/dev/null; wait $pid 2>/dev/null; }
    local wm; wm=$(grep -oE "walls_med_ms=[0-9.]+" "$R/ab_$tag.timeline" | cut -d= -f2)
    echo "AB_LEG $tag ws=$ws int=${int}ms rc=$rc walls_med_ms=$wm $(date -u +%FT%TZ)" >> "$LOG"
    echo "$wm" > "$R/ab_$tag.rate"
  }
  # park declared window sampler so the OFF leg is truly sampler-off
  sampler_stop
  if [ "$S3MODE" = "GRANTED" ]; then echo OFF > $R/s3_state; fi
  ab_leg off 0 10
  if [ "$S3MODE" = "GRANTED" ]; then echo ON > $R/s3_state; fi
  ab_leg on10 1 10
  D=$(awk -v a="$(cat $R/ab_off.rate)" -v b="$(cat $R/ab_on10.rate)" 'BEGIN{printf "%.4f",(b-a)/a*100}')
  echo "AB_RESULT delta_pct=$D floor=0.17 $(date -u +%FT%TZ)" >> "$LOG"
  if awk -v d="$D" 'BEGIN{exit !(d>0.17 || d< -0.17)}'; then
    if [ "$S3MODE" = "GRANTED" ]; then
      echo "AB: >floor at fixed 10ms root sampler; poll-rate ladder not available without new privilege act -> §5-3 sampler face invalid" >> "$LOG"
      journal_stop; window_close 0 sampler-overhead; echo H1_INVALID_AB; exit 5
    fi
    echo "AB: >floor — retry at 50 ms per §5-3 ladder" >> "$LOG"
    ab_leg on50 1 50
    D2=$(awk -v a="$(cat $R/ab_off.rate)" -v b="$(cat $R/ab_on50.rate)" 'BEGIN{printf "%.4f",(b-a)/a*100}')
    echo "AB_RESULT50 delta_pct=$D2 floor=0.17 $(date -u +%FT%TZ)" >> "$LOG"
    if awk -v d="$D2" 'BEGIN{exit !(d>0.17 || d< -0.17)}'; then
      echo "WINDOW_INVALID sampler-overhead (§5-3 hard) $(date -u +%FT%TZ)" >> "$LOG"
      journal_stop
      window_close 0 sampler-overhead; echo H1_INVALID_AB; exit 5
    fi
  fi
  # restore declared sampler for the remainder of the window
  sampler_start
fi

# ---- determinism leg (§10)
phase_check det-leg 300
LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 400 $R/bin/b005_decode --model $MODEL --ts 7/3 \
  --depth 4096 --warmup 0 --measure 64 --seed 20261212 --tokens-out "$E/${W}_det_tokens.txt" \
  > "$E/${W}_det.timeline" 2> "$E/${W}_det.log"
DRC=$?
REF=$(cat "$E/w0b_ref.sha" 2>/dev/null)
GOT=$(sha256sum "$E/${W}_det_tokens.txt" 2>/dev/null | awk '{print $1}')
echo "DET rc=$DRC ref=$REF got=$GOT $([ "$REF" = "$GOT" ] && echo TOKEN_MATCH || echo TOKEN_MISMATCH) $(date -u +%FT%TZ)" >> "$LOG"
if [ $DRC -ne 0 ] || [ "$REF" != "$GOT" ]; then
  echo "WINDOW_ABORT determinism-mismatch (engine-state suspicion, §10; not retried)" >> "$LOG"
  sampler_stop; journal_stop
  window_close 0 determinism-mismatch; echo H1_ABORT_DET; exit 6
fi

# ---- H1 measured run (§6.4: 300 measured + 16 warmup)
phase_check h1-run 1300
LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 1500 $R/bin/b005_decode --model $MODEL --ts 7/3 \
  --depth 131072 --warmup 16 --measure 300 --seed 42 --tokens-out "$E/${W}_tokens.txt" \
  > "$E/${W}_harness.timeline" 2> "$E/${W}_harness.log"
HRC=$?
grep -E "^(RUN|CTX|LOAD_MS|FILL_MS)" "$E/${W}_harness.timeline" "$E/${W}_harness.log" 2>/dev/null | tail -6 >> "$LOG"
echo "H1_RUN rc=$HRC $(date -u +%FT%TZ)" >> "$LOG"
grep -qE "CTX .*n_threads=6 n_threads_batch=6" "$E/${W}_harness.log" || echo "WARNING face-check: n_threads line not found" >> "$LOG"
if [ $HRC -ne 0 ]; then
  if grep -aiqE "device lost|UR-20|DEVICE_LOST" "$E/${W}_harness.log"; then
    echo "WINDOW_ABORT device-lost (§10-5)" >> "$LOG"
    sampler_stop; journal_stop; window_close 0 device-lost; echo H1_ABORT_DEVLOST; exit 7
  fi
  echo "WINDOW_INVALID harness-run rc=$HRC" >> "$LOG"
  sampler_stop; journal_stop; window_close 0 harness-rc; echo H1_INVALID_RUN; exit 7
fi

# ---- tail anchors
phase_check tail-anchors 1900
d1cell anchor_tail_pp131 7/3 131072 0 0 2
d1cell anchor_tail_tg131 7/3 0 128 131072 2

sampler_stop
journal_stop
attest post || { window_close 0 attest-post; echo H1_INVALID_ATTEST_POST; exit 4; }
# anchor drift guard (§8.3)
python3 $R/src/drift.py "$E/${W}_anchor_head_pp131.json" "$E/${W}_anchor_tail_pp131.json" \
  "$E/${W}_anchor_head_tg131.json" "$E/${W}_anchor_tail_tg131.json" >> "$LOG" 2>&1 \
  || { echo "WINDOW_INVALID anchor-drift (§8.3)" >> "$LOG"; window_close 0 anchor-drift; echo H1_INVALID_DRIFT; exit 8; }
window_close 1 ok
echo H1_DONE
tail -5 "$LOG"
