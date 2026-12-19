#!/bin/bash
# s305_dfoff_r3.sh - S3-05 optional 3rd rep for the dfoff arm (10_plan.md D4
# discretion: STABLE arm 3rd run ~8min). Replays EXACTLY the orch_p003.sh
# run_step0_pair env for dfoff (ctx 262144, DRAFT_ON=0, PROD_SPLIT,
# SPARSE_FA=1, bbase bin, cwd=$HOME, same exports as orch top).
set -u
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "[R3] setvars FAILED"; exit 1; }; set -u
echo "[R3] GGML_SYCL_DEVICE_ARCH before unset = [${GGML_SYCL_DEVICE_ARCH:-UNSET}]"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
cd "$HOME" || exit 1
W2=/mnt/nvme/XeLlama.cpp/.packet002/p003-run
H=$W2/run-p003-arms.sh
REPO=/mnt/nvme/XeLlama.cpp/.packet002/repo
export MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
export DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
export PORT=18099
export OUT=$W2/run
export CTX=262144
export SESSION_APPENDS=3
export BUILD_MODE='JIT (owner-confirmed 2026-12-16)'
NOTES="SINGLE DEVIATION from production shape: DFlash off (no drafter, no spec decoding; acceptance/mean len undefined for this arm, R5). bin=bbase@714a139ec (sha 3047c467..) = same binary as the >=62k reference samples. All other knobs = production (S-09 conditions) (rep r3, ctx 262144) PROD-DIFF(info): prod has ZES_ENABLE_SYSMAN=1 (free-mem query only, docs/backend/SYCL.md:841); runs keep v3.1/S-05/S-09 baseline shape by design (S3-03 F-02) [S3-05 optional 3rd rep under D4 discretion]"
echo "[R3] dfoff_r3 session0 START ctx=262144 draft_on=0 split=[-sm tensor -ts 6,4] sparse_fa=1 | UTC $(date -u +%FT%TZ)"
ARM=dfoff_r3 BIN=$REPO/bbase/bin/llama-server ARM_NOTES="$NOTES" DRAFT_ON=0 SPLIT_ARGS="-sm tensor -ts 6,4" GGML_SYCL_SPARSE_FA=1 CTX=262144 sh "$H" session0
rc=$?
echo "[R3] dfoff_r3 session0 END rc=$rc | UTC $(date -u +%FT%TZ)"
exit $rc
