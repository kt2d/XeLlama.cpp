#!/bin/bash
# S-09 control run: baseline binary x2 on the S-05 session fixtures
# (settles S-07 F-01: arm divergence at >=62k vs pre-existing run-to-run
# non-determinism). Session phase only, via canonical harness v3.1 whose
# phase_session is byte-identical to the pinned v3 used by S-05.
set -u
W2=/mnt/nvme/XeLlama.cpp/.packet002/s09-control
H=$W2/run-topk-mask-v3.sh

echo "[S09] orchestrator start (UTC) $(date -u +%FT%TZ) host=$(hostname)"
set +u
source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "[S09] setvars FAILED"; exit 1; }
set -u
echo "[S09] GGML_SYCL_DEVICE_ARCH before unset = [${GGML_SYCL_DEVICE_ARCH:-UNSET}]"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true

export MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
export DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
export BIN=/mnt/nvme/XeLlama.cpp/.packet002/repo/bbase/bin/llama-server
export PORT=18099
export OUT=$W2/run
export CTX=262144
export SESSION_APPENDS=3
export BUILD_MODE='JIT (GGML_SYCL_DEVICE_ARCH unset; S-01 blocked -> JIT default per 10_plan.md D3/R3; production AOT/JIT UNCONFIRMED - assumption)'

# Guards: production llama-server must be stopped and stay stopped; no
# foreign llama-server may exist (harness repeats this guard internally).
if pgrep -x llama-server >/dev/null 2>&1; then
    echo "[S09] ABORT: a llama-server is already running"; exit 2
fi
SVC=$(systemctl is-active llama-server.service 2>/dev/null || true)
echo "[S09] llama-server.service = $SVC (must be inactive; not touched by this run)"
[ "$SVC" = active ] && { echo "[S09] ABORT: production service active"; exit 2; }

# GPU idle check before each run (built-in Level Zero sampler, via harness tools)
l0_check() {
    python3 "$OUT/tools/l0_vram.py" 2>/dev/null | tail -1
}

for RUN in ctrl1 ctrl2; do
    echo "[S09] ==== $RUN session phase START (UTC) $(date -u +%FT%TZ) ===="
    echo "[S09] pre-$RUN GPU sampler: $(l0_check)"
    ARM=$RUN ARM_NOTES="bin=bbase@714a139ec (baseline arm; S-09 run-to-run control per S-07 F-01; session fixtures = S-05 bundle bytes)" \
        sh "$H" session
    rc=$?
    echo "[S09] ==== $RUN session phase END rc=$rc (UTC) $(date -u +%FT%TZ) ===="
    if [ $rc -ne 0 ]; then echo "[S09] ABORT after $RUN rc=$rc"; exit $rc; fi
    sleep 20
done
echo "[S09] post-loop GPU sampler: $(l0_check)"
echo "[S09] all done (UTC) $(date -u +%FT%TZ)"
