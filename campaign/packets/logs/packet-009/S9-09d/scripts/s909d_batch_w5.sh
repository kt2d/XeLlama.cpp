#!/bin/bash
# [TAG_P009] S9-09d W5 batch (2 arms per PRE_DECLARATION; ablation fa@108k GATE + base arm re-proves
# D2 canon 108k; OFF arm NOT run - inertness closed in W4 on the SAME bin, w5_decision §4.2). Run as:
#   nohup bash s909d_batch_w5.sh > $S909DIR/w5_master.log 2>&1 &   (bash on Arc; NEVER source in dash)
# Order: base first (D2 canon signal + matched-base leg), ablate adjacent (matched ceiling legs within
# the window). Both arms ~17.2 min wall (W3 W3_d_k108 measured ask 1006.9 s / arm 1030 s).
# rc contract: 2/3 -> BATCH STOP (retain artifacts, no retry); 4 -> R3 retreat recorded, continue.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
echo "[batch] W5 start utc=$(date -u +%FT%TZ)"
R3_RETREATS=""
arm(){ local n=$1; shift; echo; echo "@@@@@@ ARM BEGIN $n $* @@@@@@"; bash "$SELF_DIR/$n" "$@"; local rc=$?; echo "@@@@@@ ARM END $n $* rc=$rc utc=$(date -u +%FT%TZ) @@@@@@"; return $rc; }

arm s909d_run.sh W5_b_k108   base dflash canon      || { rc=$?; [ $rc = 4 ] || { echo "BATCH STOP after W5_b_k108 rc=$rc"; exit $rc; }; R3_RETREATS="$R3_RETREATS W5_b_k108"; }
arm s909d_run.sh W5_fa_k108  abl  dflash recorded   || { rc=$?; [ $rc = 4 ] || { echo "BATCH STOP after W5_fa_k108 rc=$rc"; exit $rc; }; R3_RETREATS="$R3_RETREATS W5_fa_k108"; }
echo "[batch] W5 all 2 arms dispatched utc=$(date -u +%FT%TZ) r3_retreats=[${R3_RETREATS# }]"
echo "BATCH_DONE all-ok-or-retreat r3_retreats=[${R3_RETREATS# }]"
