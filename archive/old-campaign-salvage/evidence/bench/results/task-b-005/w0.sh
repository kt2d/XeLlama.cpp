#!/bin/bash
# ============================================================================
# TASK-B-005 / GATE B — W0 window: pre-flight probe + baseline capture
# Window id: w0-preflight-20261212  |  cap: 45 min (hard timeout 2700 s)
# Content (DESIGN r1 §11): S3 sysman-engine availability+resolution probe;
# sampler CPU-cost spot check; D2 harness smoke (depth 4096, n_gen 32, no
# claims); determinism reference capture (depth 4096, n_gen 64, seed-fixed);
# build/series-home presence check; identity capture.
# P-B7: declared bounded window; one measurement owner/process (sequential;
# sampler is the declared instrument co-process); attest pre/post; no
# extension. No GPU work outside this script while window is open.
# ============================================================================
W=w0-preflight-20261212
R=/tmp/opencode/task-b005
E=$R/evidence
B=/mnt/nvme/.task003/b003
MODEL=/mnt/nvme/llama.cpp/models/MTP/Qwen3.8-27B-UD-Q4_K_XL.gguf
F1BIN=$B/build-f1/bin/llama-bench
F1LIB=$B/build-f1/install/lib
PINSET="-ngl 99 -sm tensor -ts 7/3 -dev SYCL0/SYCL1 -fa on -ctk q8_0 -ctv q5_1 -b 4096 -ub 2048"
mkdir -p $E
LOG=$E/window_$W.log

foreign() {
  pgrep -af "llama-|xellama|dump_forward|vllama" | grep -vE "attest|pgrep|task-b005|b005_decode|sysman_sampler|grep" || true
}
attest() {
  {
    echo "== attest $1 $(date -u +%FT%TZ)"
    echo "service=$(systemctl is-active llama-server.service 2>&1)"
    local f; f=$(foreign)
    echo "foreign=${f:-none}"
    ZES_ENABLE_SYSMAN=1 /mnt/nvme/.task001/sysmanprobe 2>/dev/null | grep -E "free=" | sed 's/^ *//'
    sycl-ls 2>/dev/null | grep -c "level_zero:gpu" | sed 's/^/level_zero_gpu_count=/'
  } >> "$LOG" 2>&1
  local f; f=$(foreign)
  [ -z "$f" ]
}

echo "== window $W start=$(date -u +%FT%TZ) cap=2700s (W0 preflight: probe+smoke+determinism+identity)" > "$LOG"

{   # ---- identity capture (pre-attestation per §6.1/§10)
    echo "== identity block"
    echo "host=$(hostname) kernel=$(uname -r) date=$(date -u +%FT%TZ)"
    dpkg -l 2>/dev/null | grep -iE "intel-opencl-icd |intel-level-zero|intel-compute|level-zero" | awk '{print "pkg:", $2, $3}'
    source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
    echo "icpx=$(icpx --version 2>/dev/null | head -1)"
    echo "model: $MODEL"
    sha256sum "$MODEL" | sed 's/^/model_sha256=/'
    echo "llama-bench: $F1BIN"
    sha256sum $F1BIN $F1LIB/libggml.so.1.0.0 $F1LIB/libggml-sycl.so.1.0.0 $R/bin/b005_decode $R/bin/sysman_sampler 2>&1 | sed 's/^/sha256=/'
    lspci -nn 2>/dev/null | grep -iE "8086:e211|8086:56a0" | sed 's/^/pci=/'
    sycl-ls 2>/dev/null | sed 's/^/syclls=/'
    echo "env: ZES_ENABLE_SYSMAN=1 GGML_SYCL_GET_MEM_API=0 knobs-unset XELLAMA_KVW_Q8_0 XELLAMA_PATCH_LOG"
    echo "pinset: $PINSET"
    echo "series-home: $B/xellama-patch"; ls $B/xellama-patch 2>&1 | sed 's/^/  /'
} >> "$LOG" 2>&1

attest pre || { echo "WINDOW_ABORT attest-pre $(date -u +%FT%TZ)" >> "$LOG"; exit 3; }

export ZES_ENABLE_SYSMAN=1 GGML_SYCL_GET_MEM_API=0
unset XELLAMA_KVW_Q8_0 XELLAMA_PATCH_LOG
source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1

# ---- (1) S3 probe A: engine counters at idle, 20 s @10 ms
echo "== S3 probe A (idle 20s @10ms) $(date -u +%FT%TZ)" >> "$LOG"
$R/bin/sysman_sampler --interval-ms 10 --seconds 20 > $E/w0_sampler_probeA.csv 2>&1
echo "probeA_rc=$? $(date -u +%FT%TZ)" >> "$LOG"

# ---- (2) S3 probe B + harness smoke (depth 4096, 16 warmup + 32 measured)
echo "== S3 probe B + smoke start $(date -u +%FT%TZ)" >> "$LOG"
$R/bin/sysman_sampler --interval-ms 10 --seconds 420 > $E/w0_sampler_probeB.csv 2>&1 &
SPID=$!
LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH \
  timeout 360 $R/bin/b005_decode --model $MODEL --ts 7/3 --depth 4096 --warmup 16 --measure 32 --seed 42 \
  > $E/w0_harness_smoke.timeline 2> $E/w0_harness_smoke.log
SMRC=$?
echo "smoke_rc=$SMRC $(date -u +%FT%TZ)" >> "$LOG"
kill $SPID 2>/dev/null; wait $SPID 2>/dev/null
echo "== probe B done $(date -u +%FT%TZ)" >> "$LOG"

# ---- (3) determinism reference (depth 4096, n_gen 64, seed 20261212)
DRC=-1
if [ $SMRC -eq 0 ]; then
  echo "== determinism reference capture $(date -u +%FT%TZ)" >> "$LOG"
  LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH \
    timeout 360 $R/bin/b005_decode --model $MODEL --ts 7/3 --depth 4096 --warmup 0 --measure 64 --seed 20261212 \
      --tokens-out $E/w0_tokens_ref_4096_64_seed20261212.txt \
    > $E/w0_harness_determinism.timeline 2> $E/w0_harness_determinism.log
  DRC=$?
  echo "determinism_rc=$DRC $(date -u +%FT%TZ)" >> "$LOG"
  sha256sum $E/w0_tokens_ref_4096_64_seed20261212.txt >> "$LOG" 2>&1
fi

attest post || { echo "WINDOW_INVALID attest-post $(date -u +%FT%TZ)" >> "$LOG"; exit 4; }

if [ $SMRC -eq 0 ] && [ $DRC -eq 0 ]; then
  echo "== window $W end=$(date -u +%FT%TZ) valid=1" >> "$LOG"
  echo W0_DONE
else
  echo "== window $W end=$(date -u +%FT%TZ) valid=0 (rc smoke=$SMRC det=$DRC)" >> "$LOG"
  echo W0_FAILED
fi
