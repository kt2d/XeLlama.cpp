#!/bin/bash
# TASK-B-GDN-1 — S-1 SMOKE WINDOW (separate smoke form, this packet's default).
# Run face: sg render -c "bash /mnt/nvme/.task003/gdn1/scripts/s1_smoke.sh"
# (render group needed for level-zero; env exports inside this file only — PAM).
#
# Declared BEFORE start (NOTE-3 precedent):
#   cap = 1800 s (30 min; hard; early close on any §8 entry)
#   content: 1-launch-per-device smallest shape; allocation + VRAM faces;
#     sampler lifecycle drill; determinism-of-face check (repeat leg within noise)
#   legs (order fixed): d0-self d0-c1a d0-c1b d0-bw d0-fl d1-self d1-c1a d1-c1b d1-bw d1-fl
#   need-sum: 10 legs x 90 s = 900 s + attest/identity/close ~120 s = 1020 s <= 1800
#     (margin 780 s = 43 %; every leg individually guarded by need_guard)
#   determinism face (pre-declared): |med(d0-c1a) - med(d0-c1b)| / med <= 0.05
#   instrument smoke faces: bwcopy F=128000000 mix=0.40 reps=2; flops N=1024 reps=1
# Shapes frozen in gdn1-shapes-v1.md (sha re-checked in identity_block).
source /mnt/nvme/.task003/gdn1/scripts/commonG.sh
env_setup
W=s1-smoke-gdn1
window_init "$W" 1800 "GDN-1 smoke: 1-launch faces, alloc/VRAM, sampler drill, determinism"
identity_block || { echo "IDENTITY_FAIL $(ts)" >> "$LOG"; window_abort_invalid identity; }
idle_baseline_ok || { echo "IDLE_FAIL $(ts)" >> "$LOG"; window_abort_invalid idle-baseline; }
journal_start
rc_all=0
for d in B60 A770; do
  p=d0; [ "$d" = A770 ] && p=d1
  gcell "$p-self" 90 --mode selfcheck --device "$d" || rc_all=$?
  [ $rc_all -ne 0 ] && break
  gcell "$p-c1a" 90 --mode gdn --device "$d" --T 1 --S 1 --warmup 3 --reps 9 || rc_all=$?
  [ $rc_all -ne 0 ] && break
  gcell "$p-c1b" 90 --mode gdn --device "$d" --T 1 --S 1 --warmup 3 --reps 9 || rc_all=$?
  [ $rc_all -ne 0 ] && break
  gcell "$p-bw" 90 --mode bwcopy --device "$d" --footprint 128000000 --mix 0.40 --reps 2 || rc_all=$?
  [ $rc_all -ne 0 ] && break
  gcell "$p-fl" 90 --mode flops --device "$d" --nflops 1024 --reps 1 || rc_all=$?
  [ $rc_all -ne 0 ] && break
done
# determinism-of-face check (pre-declared rule above)
for p in d0 d1; do
  python3 - "$E" "$W" "$p" <<'PY' >> "$LOG" 2>&1
import sys, statistics
E, W, p = sys.argv[1], sys.argv[2], sys.argv[3]
def med(tag):
    v = [float(l.split(",")[2]) for f in (f"{E}/{W}_{tag}_micro.csv",) for l in open(f) if l.startswith("R,")]
    return statistics.median(v)
a, b = med(f"{p}-c1a"), med(f"{p}-c1b")
d = abs(a - b) / a
print(f"DETERMINISM {p} med_a={a:.1f} med_b={b:.1f} dev={d:.4f} PASS={d<=0.05}")
PY
done
CRL3V=$(python3 "$G/scripts/crl3_verify.py" "$E" "$W" --budget "$BUDGET" 2>&1); echo "$CRL3V" >> "$LOG"
idle_baseline_ok
journal_stop
[ $rc_all -eq 0 ] && window_close 1 "smoke complete" || window_close 0 "leg failure rc=$rc_all (see CELL_* lines; §8-3 STOP if device-related)"
echo "$CRL3V"
tail -3 "$LOG"
