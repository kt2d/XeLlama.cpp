#!/bin/bash
# W7 — 262K confirmation: D1 tg@262144, 3 faces alternating, -r 1 (RECORDED
# DEVIATION §6.3); anchors = 131K pair (environment-identity anchors; tier
# deviation recorded). REFUSE = recorded outcome (§2.2c/§7-3), never a failure.
# args: [<cap-s>]
CAP=${1:-7800}
source /tmp/opencode/task-b005/src/common.sh
env_setup
W="w7-262k-confirm-20261212"
ORDER="7/3 6/4 5/5"
window_init "$W" "$CAP" "W7 262K confirmation: tg@262144 faces [$ORDER] alternating, -r 1 (recorded deviation, §6.3/§8.1); anchors 131K pp+tg r2 head/tail (tier-deviation recorded); REFUSE=outcome(c). Sampler ON (S3=$S3MODE)."
attest pre || { window_close 0 attest-pre; echo W7_ABORT_ATTEST_PRE; exit 3; }
idle_baseline_ok || { echo "WINDOW_ABORT idle-baseline" >> "$LOG"; echo W7_ABORT_BASELINE; exit 3; }
identity_block || { echo "WINDOW_ABORT identity-face" >> "$LOG"; echo W7_ABORT_IDENTITY; exit 3; }
journal_start
sampler_start

phase_check head-anchors 1900
d1cell anchor_head_pp131 7/3 131072 0 0 2
d1cell anchor_head_tg131 7/3 0 128 131072 2

phase_check arms 4400
for ts in $ORDER; do
  tag=$(echo "$ts" | tr -d /)
  echo "WARMUP ts=$ts 262K-window (discarded; load + pp1024 + 8 tok; full-262K warmup not cap-feasible §10-7) $(date -u +%FT%TZ)" >> "$LOG"
  LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 300 $F1BIN -m "$MODEL" $PIN -ts $ts -p 1024 -n 8 -r 1 -o json > "$R/warm262_$tag.json" 2>> "$LOG"
  echo "WARMUP ts=$ts rc=$? $(date -u +%FT%TZ)" >> "$LOG"
  phase_check arm-$tag 1600
  d1cell arm_ts${tag} $ts 0 128 262144 1 1
done

phase_check tail-anchors 1900
d1cell anchor_tail_pp131 7/3 131072 0 0 2
d1cell anchor_tail_tg131 7/3 0 128 131072 2

sampler_stop
journal_stop
attest post || { window_close 0 attest-post; echo W7_INVALID_ATTEST_POST; exit 4; }
python3 $R/src/drift.py "$E/${W}_anchor_head_pp131.json" "$E/${W}_anchor_tail_pp131.json" \
  "$E/${W}_anchor_head_tg131.json" "$E/${W}_anchor_tail_tg131.json" >> "$LOG" 2>&1 \
  || { echo "WINDOW_INVALID anchor-drift (§8.3)" >> "$LOG"; window_close 0 anchor-drift; echo W7_INVALID_DRIFT; exit 8; }
window_close 1 ok
echo W7_DONE
tail -6 "$LOG"
