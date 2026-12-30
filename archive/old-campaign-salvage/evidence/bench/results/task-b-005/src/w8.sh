#!/bin/bash
# W8 — pp-ancillary supporting observation: D1 pp131 @ -ts 7/3 -r 2 (+ sampler
# duty memory trace) — decode-cause corroboration only (never a primary claim,
# §6.4 / act face). Head/tail anchors. Cap tight per §9.17 (76 min min-fit).
# args: [<cap-s>]
CAP=${1:-4800}
source /tmp/opencode/task-b005/src/common.sh
env_setup
W="w8-pp-ancillary-20261212"
window_init "$W" "$CAP" "W8 pp-ancillary: pp131 -ts 7/3 -r 2 supporting arm (corroboration only, §6.4) + sampler duty/memory trace (S3=$S3MODE); head/tail anchors pp131+tg131 r2."
attest pre || { window_close 0 attest-pre; echo W8_ABORT_ATTEST_PRE; exit 3; }
idle_baseline_ok || { echo "WINDOW_ABORT idle-baseline" >> "$LOG"; echo W8_ABORT_BASELINE; exit 3; }
identity_block || { echo "WINDOW_ABORT identity-face" >> "$LOG"; echo W8_ABORT_IDENTITY; exit 3; }
journal_start
sampler_start

phase_check head-anchors 1800
d1cell anchor_head_pp131 7/3 131072 0 0 2
d1cell anchor_head_tg131 7/3 0 128 131072 2

# warmup for the arm face = head-anchor pp pass (already executed above;
# cap discipline §10-7: separate warmup pass not cap-feasible in W8; recorded)
phase_check arm 1200
d1cell arm_pp131 7/3 131072 0 0 2

phase_check tail-anchors 1800
d1cell anchor_tail_pp131 7/3 131072 0 0 2
d1cell anchor_tail_tg131 7/3 0 128 131072 2

sampler_stop
journal_stop
attest post || { window_close 0 attest-post; echo W8_INVALID_ATTEST_POST; exit 4; }
python3 $R/src/drift.py "$E/${W}_anchor_head_pp131.json" "$E/${W}_anchor_tail_pp131.json" \
  "$E/${W}_anchor_head_tg131.json" "$E/${W}_anchor_tail_tg131.json" >> "$LOG" 2>&1 \
  || { echo "WINDOW_INVALID anchor-drift (§8.3)" >> "$LOG"; window_close 0 anchor-drift; echo W8_INVALID_DRIFT; exit 8; }
window_close 1 ok
echo W8_DONE
tail -5 "$LOG"
