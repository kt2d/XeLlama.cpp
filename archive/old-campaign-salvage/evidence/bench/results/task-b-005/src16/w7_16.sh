#!/bin/bash
# W7r — 262K confirmation, RECORD #16 under C-R3: D1 tg@262144, 3 predeclared
# faces alternating, -r 1 (RECORDED DEVIATION §6.3/§8.1 — unchanged); anchors
# = 131K pair (environment-identity anchors; ctx-tier deviation recorded
# §11); REFUSE = recorded outcome (§2.2c/§7-3), never a failure. Design §11 W7
# row has NO warmup passes (draft's warmup passes reverted to design face);
# per-leg C-R3 treatment as usual.
# args: [<cap-s>=7800]
CAP=${1:-7800}
source /tmp/opencode/task-b005/src16/common16.sh
env_setup
W="w7-262k-confirm-r16-20261212"
ORDER="7/3 6/4 5/5"
window_init "$W" "$CAP" "W7 262K confirmation (RE-ISSUE #16, C-R3 face 100/5, B=0.17%): tg@262144 faces [$ORDER] alternating, -r 1 (recorded deviation §6.3/§8.1); anchors 131K pp+tg r2 head/tail (tier-deviation recorded); REFUSE=outcome(c). Design §11 W7 content exactly (no warmup passes)."
attest pre || window_abort_invalid attest-pre
idle_baseline_ok || window_abort_invalid idle-baseline
identity_block || window_abort_invalid identity-face
journal_start

cell anchor_head_pp131 1150 -- d1cell anchor_head_pp131 7/3 131072 0 0 2 \
  || { rc=$?; window_abort_invalid cell-head-pp131-rc$rc; }
cell anchor_head_tg131 680 -- d1cell anchor_head_tg131 7/3 0 128 131072 2 \
  || { rc=$?; window_abort_invalid cell-head-tg131-rc$rc; }

for ts_ in $ORDER; do
  tag=$(echo "$ts_" | tr -d /)
  cell arm_ts${tag} 1380 -- d1cell arm_ts${tag} $ts_ 0 128 262144 1 1 \
    || { rc=$?; window_abort_invalid cell-arm${tag}-rc$rc; }
done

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
echo W7R_DONE
tail -8 "$LOG"
