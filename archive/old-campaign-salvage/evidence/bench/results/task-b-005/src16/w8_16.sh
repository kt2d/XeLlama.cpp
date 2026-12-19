#!/bin/bash
# W8r — pp-ancillary supporting observation, RECORD #16 under C-R3: D1 pp131
# @ -ts 7/3 -r 2 (corroboration only, never a primary claim, §6.4) + sampler
# duty/memory trace; head/tail anchors. Warmup face: arm = same pp131 face
# already exercised by the head anchor pass (recorded cap-discipline note,
# unchanged from draft). Per-leg C-R3 treatment.
# args: [<cap-s>=4800]
CAP=${1:-4800}
source /tmp/opencode/task-b005/src16/common16.sh
env_setup
W="w8-pp-ancillary-r16-20261212"
window_init "$W" "$CAP" "W8 pp-ancillary (RE-ISSUE #16, C-R3 face 100/5, B=0.17%): pp131 -ts 7/3 -r 2 supporting arm (corroboration only, §6.4) + sampler duty/memory trace; head/tail anchors pp131+tg131 r2; arm warmup = head-anchor pp pass (cap-discipline note carried)."
attest pre || window_abort_invalid attest-pre
idle_baseline_ok || window_abort_invalid idle-baseline
identity_block || window_abort_invalid identity-face
journal_start

cell anchor_head_pp131 1150 -- d1cell anchor_head_pp131 7/3 131072 0 0 2 \
  || { rc=$?; window_abort_invalid cell-head-pp131-rc$rc; }
cell anchor_head_tg131 680 -- d1cell anchor_head_tg131 7/3 0 128 131072 2 \
  || { rc=$?; window_abort_invalid cell-head-tg131-rc$rc; }

cell arm_pp131 1150 -- d1cell arm_pp131 7/3 131072 0 0 2 \
  || { rc=$?; window_abort_invalid cell-arm-pp131-rc$rc; }

cell anchor_tail_pp131 1150 -- d1cell anchor_tail_pp131 7/3 131072 0 0 2 \
  || { rc=$?; window_abort_invalid cell-tail-pp131-rc$rc; }
cell anchor_tail_tg131 680 -- d1cell anchor_tail_tg131 7/3 0 128 131072 2 \
  || { rc=$?; window_abort_invalid cell-tail-tg131-rc$rc; }

journal_stop
python3 $R/src16/crl3_verify.py "$E" "$W" >> "$LOG" 2>&1; VRC=$?
echo "CRL3_VERIFY rc=$VRC $(ts)" >> "$LOG"
attest post || window_abort_invalid attest-post
python3 $R/src/drift.py "$E/${W}_anchor_head_pp131.json" "$E/${W}_anchor_tail_pp131.json" \
  "$E/${W}_anchor_head_tg131.json" "$E/${W}_anchor_tail_tg131.json" >> "$LOG" 2>&1 \
  || { echo "anchor-drift fired (§8.3)" >> "$LOG"; window_abort_invalid anchor-drift; }
[ $VRC -eq 0 ] || window_abort_invalid crl3-verify
window_close 1 ok
echo W8R_DONE
tail -8 "$LOG"
