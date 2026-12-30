#!/bin/bash
# S6-04 phase0: inventory + guards + module audit (read-only; no GPU compute started).
# Run as: bash s604_phase0.sh   (Arc; login shell dash, hence this file is scp'ed and run with bash)
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; rc=$?; set -u
[ $rc -eq 0 ] || { echo "FATAL setvars"; exit 1; }
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true

P002=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P002/repo
echo "== phase0 $(date -u +%FT%TZ) host=$(hostname) runner=$0 =="

echo "-- guards (production protection; read-only) --"
svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
echo "svc_is_active=$svc"
pcount=$(pgrep -xc llama-server 2>/dev/null || true); echo "pgrep_llama_server=${pcount:-0}"
fus=$(fuser /dev/dri/* 2>/dev/null || true); echo "fuser_devdri=[$fus]"
L0=$P002/p004-run/run/tools/l0_vram.py
[ -f "$L0" ] && echo "l0_tool=present" || echo "l0_tool=MISSING"
l0=$(python3 "$L0" 2>/dev/null | tail -1); echo "L0=$l0"

echo "-- module audit (level_zero :gpu count + lspci BDF) --"
sycl-ls 2>/dev/null | grep -i level_zero | grep -i ':gpu'
echo "lz_gpu_count=$(sycl-ls 2>/dev/null | grep -i level_zero | grep -ci ':gpu' || true)"
lspci -nn 2>/dev/null | grep -iE 'vga|display'

echo "-- bin identity (p006census) --"
"$REPO/p006census/bin/llama-server" --version 2>/dev/null | head -2
sha256sum "$REPO/p006census/bin/libllama.so" "$REPO/p006census/bin/llama-server" 2>/dev/null
echo "-- microbench binary --"
ls -la "$REPO/p006_census/microbench_sycl" 2>/dev/null
sha256sum "$REPO/p006_census/microbench_sycl" 2>/dev/null

echo "-- nest clone / shared tree --"
git -C "$REPO" rev-parse --abbrev-ref HEAD; git -C "$REPO" rev-parse HEAD
echo "tracked_dirty_lines=$(git -C "$REPO" status --porcelain | grep -vc '^??' || true)"
git -C /mnt/nvme/XeLlama.cpp rev-parse HEAD

echo "-- build log (C-5 target) --"
ls -la "$REPO/p006census-build.log" 2>/dev/null; sha256sum "$REPO/p006census-build.log" 2>/dev/null

echo "-- models / fixtures / tools --"
ls -la /mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf /mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf 2>/dev/null
ls "$P002/p005-run/s510/fixtures/" 2>/dev/null
sha256sum "$P002/p005-run/s510/fixtures/greedy-a.txt" 2>/dev/null
ls "$P002/p004-run/run/tools/" 2>/dev/null

echo "-- canonical harness (ask.py donor) --"
CANON=$(ls "$P002/s09-control/run-topk-mask-v3.sh" "$P002/p004-run/run/run-topk-mask-v3.sh" 2>/dev/null | head -1)
echo "canon=$CANON"; sha256sum "$CANON" 2>/dev/null

echo "-- env probes --"
echo "GGML_SYCL_ENABLE_GRAPH=[${GGML_SYCL_ENABLE_GRAPH:-unset}] GGML_SYCL_GRAPH_CENSUS=[${GGML_SYCL_GRAPH_CENSUS:-unset}]"
grep -n "g_ggml_sycl_enable_graph" "$REPO/ggml/src/ggml-sycl/ggml-sycl.cpp" | head -4

echo "-- ports / disk --"
ss -ltn 2>/dev/null | grep -E ':18099|:18088' || echo "ports 18099/18088 free"
df -h /mnt/nvme | tail -1
echo "PHASE0_DONE"
