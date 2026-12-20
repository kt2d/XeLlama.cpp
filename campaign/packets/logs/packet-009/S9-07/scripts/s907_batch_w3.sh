#!/bin/bash
# [TAG_P009] S9-07 W3 batch (4 arms per PRE_DECLARATION; S7-03 arm-set re-run at 108k, QMAX=4).
# Run as: nohup bash s907_batch_w3.sh > $S907DIR/w3_master.log 2>&1 &   (bash on Arc; NEVER source in dash)
# Order = S7-03 verbatim: warm (non-measurement, also OFF-load-path probe) -> verify ON -> decode ON
# -> verify OFF (perturbation-ratio OFF leg). D2 canon arms are #2/#3: a mismatch stops the batch
# before the OFF arm consumes ~11 min of window.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S907=/mnt/nvme/XeLlama.cpp/.packet002/p009-run/s907
echo "[batch] W3 start utc=$(date -u +%FT%TZ)"
arm(){ local n=$1; shift; echo; echo "@@@@@@ ARM BEGIN $n $* @@@@@@"; bash "$SELF_DIR/$n" "$@"; local rc=$?; echo "@@@@@@ ARM END $n $* rc=$rc utc=$(date -u +%FT%TZ) @@@@@@"; return $rc; }

arm s907_run.sh W3_warm     warm   dflash recorded || { echo "BATCH STOP after W3_warm"; exit 1; }
arm s907_run.sh W3_d_k108   base   dflash canon    || { echo "BATCH STOP after W3_d_k108"; exit 1; }
arm s907_run.sh W3_n_k108   base   nospec canon    || { echo "BATCH STOP after W3_n_k108"; exit 1; }
arm s907_run.sh OFF_d_k108  off    dflash recorded || { echo "BATCH STOP after OFF_d_k108"; exit 1; }
echo "[batch] W3 arms 1-4 complete utc=$(date -u +%FT%TZ)"
