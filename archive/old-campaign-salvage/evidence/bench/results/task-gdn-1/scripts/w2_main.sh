#!/bin/bash
# TASK-B-GDN-1 — W-2 MEASUREMENT WINDOW (Pass 2: median stability + order-artifact
# control). Identical leg set to W-1 with CELL ORDER REVERSED per the frozen
# pre-declaration (reverse of W-1's permutation). Run face:
#   sg render -c "bash /mnt/nvme/.task003/gdn1/scripts/w2_main.sh"
# Skipped (never "repaired") if a stop fired in W-1; two consecutive invalidated
# windows on this family ⇒ STOP (§7).
#
# Declared BEFORE start (NOTE-3 precedent):
#   cap = 3600 s (hard)
#   legs (order): d0-bw d0-fl d0-gdn-32 d0-gdn-128 d0-gdn-2048 d0-gdn-1
#                 d0-gdn-512 d1-bw d1-fl d1-gdn-32 d1-gdn-128 d1-gdn-2048
#                 d1-gdn-1 d1-gdn-512
#   need-sum: identical to W-1 (2220 s <= 3600; margin 38 %).
source /mnt/nvme/.task003/gdn1/scripts/commonG.sh
env_setup
W=w2-gdn1
window_init "$W" 3600 "GDN-1 Pass 2: same cells, cell order reversed (stability/order control)"
identity_block || { echo "IDENTITY_FAIL $(ts)" >> "$LOG"; window_abort_invalid identity; }
idle_baseline_ok || { echo "IDLE_FAIL $(ts)" >> "$LOG"; window_abort_invalid idle-baseline; }
journal_start
rc_all=0
for d in B60 A770; do
  p=d0; [ "$d" = A770 ] && p=d1
  attest "$p-legs pre" || { echo "CELL_ABORT attest-pre $p $(ts)" >> "$LOG"; rc_all=3; break; }
  cell "$p-bw" 180 -- "$G/scripts/bw_sweep.sh" "$d" "$W" "$p-bw" || { rc_all=$?; break; }
  gcell "$p-fl" 90 --mode flops --device "$d" --nflops 1024 --reps 5 || { rc_all=$?; break; }
  for T in 32 128 2048 1 512; do
    gcell "$p-gdn-$T" 120 --mode gdn --device "$d" --T "$T" --S 1 --warmup 5 --reps 25 || { rc_all=$?; break; }
  done
  [ $rc_all -ne 0 ] && break
done
CRL3V=$(python3 "$G/scripts/crl3_verify.py" "$E" "$W" --budget "$BUDGET" 2>&1); echo "$CRL3V" >> "$LOG"
python3 "$G/scripts/verdict_faces.py" "$E" --pair w1-gdn1 "$W" >> "$LOG" 2>&1 || true
idle_baseline_ok
journal_stop
[ $rc_all -eq 0 ] && window_close 1 "all cells complete" || window_close 0 "leg failure rc=$rc_all (§8 entries apply; NO replacement windows)"
echo "$CRL3V"
tail -3 "$LOG"
