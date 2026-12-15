#!/bin/bash
# TASK-B-GDN-1 — W-1 MEASUREMENT WINDOW (Pass 1).
# Run face: sg render -c "bash /mnt/nvme/.task003/gdn1/scripts/w1_main.sh"
#
# Declared BEFORE start (NOTE-3 precedent):
#   cap = 3600 s (60 min; hard; early close on §8 entry / REFUSE)
#   content per device (instruments first, then all GDN cells):
#     bw_copy sweep ladder F in {4e6 8e6 1.6e7 3.2e7 6.4e7 1.28e8 2.56e8}
#       x mix 0.40 x reps 5   (frozen gdn1-shapes-v1 §bw_copy; helper bw_sweep.sh)
#     flops_ref N=1024 x reps 5
#     GDN cells warmup 5 + 25 timed; shape order RANDOMIZED by the PRE-DECLARED
#       permutation: T = (512, 1, 2048, 128, 32) — fixed by this declaration,
#       never re-rolled
#   legs (order): d0-bw d0-fl d0-gdn-512 d0-gdn-1 d0-gdn-2048 d0-gdn-128
#                 d0-gdn-32 d1-bw d1-fl d1-gdn-512 d1-gdn-1 d1-gdn-2048
#                 d1-gdn-128 d1-gdn-32
#   need-sum: bw 180 + fl 90 + 5x120 (gdn) = 870 per device; 2 devices = 1740;
#     + 14 legs x 20 lifecycle slack = 280; + attest/identity/verdict/close 200
#     = 2220 s <= 3600 (margin 1380 s = 38 %; per-leg need_guard enforces)
#   optional n_seqs=4 faces: NOT scheduled (time-permit rule would need a fresh
#     pre-declaration + remaining > 480 s; default OFF; never gated anyway).
source /mnt/nvme/.task003/gdn1/scripts/commonG.sh
env_setup
W=w1-gdn1
window_init "$W" 3600 "GDN-1 Pass 1: per-device bw sweep + flops_ref + all GDN cells (pre-declared randomized order)"
identity_block || { echo "IDENTITY_FAIL $(ts)" >> "$LOG"; window_abort_invalid identity; }
idle_baseline_ok || { echo "IDLE_FAIL $(ts)" >> "$LOG"; window_abort_invalid idle-baseline; }
journal_start
rc_all=0
for d in B60 A770; do
  p=d0; [ "$d" = A770 ] && p=d1
  attest "$p-legs pre" || { echo "CELL_ABORT attest-pre $p $(ts)" >> "$LOG"; rc_all=3; break; }
  cell "$p-bw" 180 -- "$G/scripts/bw_sweep.sh" "$d" "$W" "$p-bw" || { rc_all=$?; break; }
  gcell "$p-fl" 90 --mode flops --device "$d" --nflops 1024 --reps 5 || { rc_all=$?; break; }
  for T in 512 1 2048 128 32; do
    gcell "$p-gdn-$T" 120 --mode gdn --device "$d" --T "$T" --S 1 --warmup 5 --reps 25 || { rc_all=$?; break; }
  done
  [ $rc_all -ne 0 ] && break
done
CRL3V=$(python3 "$G/scripts/crl3_verify.py" "$E" "$W" --budget "$BUDGET" 2>&1); echo "$CRL3V" >> "$LOG"
python3 "$G/scripts/verdict_faces.py" "$E" "$W" >> "$LOG" 2>&1 || true
idle_baseline_ok
journal_stop
[ $rc_all -eq 0 ] && window_close 1 "all cells complete" || window_close 0 "leg failure rc=$rc_all (§8 entries apply; NO replacement windows)"
echo "$CRL3V"
tail -3 "$LOG"
