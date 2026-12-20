#!/bin/bash
# [TAG_P009] S9-09b W4 batch (5 arms per PRE_DECLARATION; ablation fa@40k primary + fa@short reference
# + base arms D2 canon + OFF inertness). Run as:
#   nohup bash s909b_batch_w4.sh > $S909DIR/w4_master.log 2>&1 &   (bash on Arc; NEVER source in dash)
# Order: base<->ablate pairs ADJACENT (matched ceiling legs within the window), short block first
# (D2 chain signal + firing signal in the first minutes), 40k arms last (longest walls).
# rc contract: 2/3 -> BATCH STOP (retain artifacts, no retry); 4 -> R3 retreat recorded, continue.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
echo "[batch] W4 start utc=$(date -u +%FT%TZ)"
R3_RETREATS=""
arm(){ local n=$1; shift; echo; echo "@@@@@@ ARM BEGIN $n $* @@@@@@"; bash "$SELF_DIR/$n" "$@"; local rc=$?; echo "@@@@@@ ARM END $n $* rc=$rc utc=$(date -u +%FT%TZ) @@@@@@"; return $rc; }

arm s909b_run.sh W4_b_short   base dflash short canon      || { rc=$?; [ $rc = 4 ] || { echo "BATCH STOP after W4_b_short rc=$rc"; exit $rc; }; R3_RETREATS="$R3_RETREATS W4_b_short"; }
arm s909b_run.sh W4_fa_short  abl  dflash short recorded   || { rc=$?; [ $rc = 4 ] || { echo "BATCH STOP after W4_fa_short rc=$rc"; exit $rc; }; R3_RETREATS="$R3_RETREATS W4_fa_short"; }
arm s909b_run.sh W4_off_short off  dflash short recorded   || { rc=$?; [ $rc = 4 ] || { echo "BATCH STOP after W4_off_short rc=$rc"; exit $rc; }; R3_RETREATS="$R3_RETREATS W4_off_short"; }
arm s909b_run.sh W4_b_k40     base dflash k40 canon        || { rc=$?; [ $rc = 4 ] || { echo "BATCH STOP after W4_b_k40 rc=$rc"; exit $rc; }; R3_RETREATS="$R3_RETREATS W4_b_k40"; }
arm s909b_run.sh W4_fa_k40    abl  dflash k40 recorded     || { rc=$?; [ $rc = 4 ] || { echo "BATCH STOP after W4_fa_k40 rc=$rc"; exit $rc; }; R3_RETREATS="$R3_RETREATS W4_fa_k40"; }
echo "[batch] W4 all 5 arms dispatched utc=$(date -u +%FT%TZ) r3_retreats=[${R3_RETREATS# }]"
echo "BATCH_DONE all-ok-or-retreat r3_retreats=[${R3_RETREATS# }]"
