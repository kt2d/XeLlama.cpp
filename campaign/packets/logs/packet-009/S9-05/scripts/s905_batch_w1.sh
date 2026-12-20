#!/bin/bash
# [TAG_P009] S9-05 W1 batch (arms 1-8 per PRE_DECLARATION.txt; arm 9 is manual-gated by the operator).
# Run as: nohup bash s905_batch_w1.sh > $S905DIR/w1_master.log 2>&1 &   (bash on Arc; NEVER source in dash)
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S905=/mnt/nvme/XeLlama.cpp/.packet002/p009-run/s905
echo "[batch] W1 start utc=$(date -u +%FT%TZ)"
arm(){ local n=$1; shift; echo; echo "@@@@@@ ARM BEGIN $n $* @@@@@@"; bash "$SELF_DIR/$n" "$@"; local rc=$?; echo "@@@@@@ ARM END $n $* rc=$rc utc=$(date -u +%FT%TZ) @@@@@@"; return $rc; }

arm s905_run.sh A0_short  base   dflash short canon || { echo "BATCH STOP after A0_short"; exit 1; }
arm s905_run.sh A0_k40    base   dflash k40   canon || { echo "BATCH STOP after A0_k40"; exit 1; }
arm s905_micro_k3a.sh 128 4 2048 4 "v6400:49:1600,v5120:49:1280,d6400:1:1600,d40k:1:10240,v40k:49:10240,chunk40k:256:10240" || { echo "BATCH STOP after K3A_micro"; exit 1; }
arm s905_run.sh OFF_d_short off  dflash short recorded || { echo "BATCH STOP after OFF_d_short"; exit 1; }
arm s905_run.sh OFF_n_short off  nospec   short recorded || { echo "BATCH STOP after OFF_n_short"; exit 1; }
arm s905_run.sh K5A_sv_short  k5a dflash short canon     || { echo "BATCH STOP after K5A_sv_short"; exit 1; }
arm s905_run.sh K5A_nov_short k5a nospec   short recorded || { echo "BATCH STOP after K5A_nov_short"; exit 1; }
arm s905_run.sh K5A_sv_40k    k5a dflash k40   canon     || { echo "BATCH STOP after K5A_sv_40k"; exit 1; }
echo "[batch] W1 arms 1-8 complete utc=$(date -u +%FT%TZ)  (arm 9 K5A_nov_40k = manual gate per PRE_DECLARATION)"
