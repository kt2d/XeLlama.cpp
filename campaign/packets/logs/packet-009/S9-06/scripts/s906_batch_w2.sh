#!/bin/bash
# [TAG_P009] S9-06 W2 batch (7 arms per PRE_DECLARATION; decomposition re-run of S7-02 arm set, QMAX=4).
# Run as: nohup bash s906_batch_w2.sh > $S906DIR/w2_master.log 2>&1 &   (bash on Arc; NEVER source in dash)
# Order: ON/OFF pairs adjacent (matched perturbation-ratio legs within the window), short first
# (D2 chain signal in the first minute), 40k arms last (longest walls).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S906=/mnt/nvme/XeLlama.cpp/.packet002/p009-run/s906
echo "[batch] W2 start utc=$(date -u +%FT%TZ)"
arm(){ local n=$1; shift; echo; echo "@@@@@@ ARM BEGIN $n $* @@@@@@"; bash "$SELF_DIR/$n" "$@"; local rc=$?; echo "@@@@@@ ARM END $n $* rc=$rc utc=$(date -u +%FT%TZ) @@@@@@"; return $rc; }

arm s906_run.sh W2_d_short  base dflash short canon    || { echo "BATCH STOP after W2_d_short"; exit 1; }
arm s906_run.sh OFF_d_short off  dflash short recorded || { echo "BATCH STOP after OFF_d_short"; exit 1; }
arm s906_run.sh W2_n_short  base nospec  short canon   || { echo "BATCH STOP after W2_n_short"; exit 1; }
arm s906_run.sh OFF_n_short off  nospec  short recorded || { echo "BATCH STOP after OFF_n_short"; exit 1; }
arm s906_run.sh W2_d_k40    base dflash k40 canon      || { echo "BATCH STOP after W2_d_k40"; exit 1; }
arm s906_run.sh OFF_d_k40   off  dflash k40 recorded   || { echo "BATCH STOP after OFF_d_k40"; exit 1; }
arm s906_run.sh W2_n_k40    base nospec  k40 canon     || { echo "BATCH STOP after W2_n_k40"; exit 1; }
echo "[batch] W2 arms 1-7 complete utc=$(date -u +%FT%TZ)"
