#!/bin/bash
# TASK-B-005 / Gate B RESUMED — common window library (DESIGN r1 §8.4 P-B7 faces).
# Sourced by every window script. GPU work only under sg render + setvars inside
# script files (C-02 scratch; production tree never touched; service never signaled).
R=/tmp/opencode/task-b005
E=/mnt/nvme/llama.cpp/xellama/bench/results/task-b-005
B=/mnt/nvme/.task003/b003
MODEL=/mnt/nvme/llama.cpp/models/MTP/Qwen3.8-27B-UD-Q4_K_XL.gguf
F1BIN=$B/build-f1/bin/llama-bench
F1LIB=$B/build-f1/install/lib
PIN="-ngl 99 -sm tensor -dev SYCL0/SYCL1 -fa on -ctk q8_0 -ctv q5_1 -b 4096 -ub 2048"
MODEL_SHA=3f227079003add2511437e5b1e94812e363385225bf6a9b47b0054a72bc8b01e
S3MODE=$(cat $R/s3_mode 2>/dev/null || echo B)
# NOTE: W/CAP/START/CAP_END/LOG/JF/SP/JP are set by window_init/window scripts.
# (BUGFIX 2026-12-12: an earlier revision reset CAP=0 at source-time and caused
#  the w1 misdeclared closure; sourcing must never clobber window variables.)

env_setup() {
  source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
  export ZES_ENABLE_SYSMAN=1 GGML_SYCL_GET_MEM_API=0
  unset XELLAMA_KVW_Q8_0 XELLAMA_PATCH_LOG
}
foreign() {
  pgrep -af "llama-|xellama|dump_forward|vllama" | grep -vE "attest|pgrep|task-b005|b005_decode|sysman_sampler|b003|grep" || true
}
# attest <tag>: P-B7 attestation block -> window log; rc=1 on foreign presence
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
# idle_baseline_ok: sysman free close to recorded idle face (B60 23.8634 / A770 15.8913 GiB, class tolerance 0.02)
idle_baseline_ok() {
  local line vals b60 a770
  vals=$(ZES_ENABLE_SYSMAN=1 /mnt/nvme/.task001/sysmanprobe 2>/dev/null | grep -oE "\([0-9.]+ GiB free" | grep -oE "[0-9.]+" | sort -u)
  b60=$(echo "$vals" | tail -1); a770=$(echo "$vals" | head -1)
  echo "IDLE_BASELINE b60=${b60:-NA} a770=${a770:-NA} (expect ~23.8634 / ~15.8913)" >> "$LOG"
  awk -v a="$b60" -v b="$a770" 'BEGIN{ exit !(a>23.84 && a<23.89 && b>15.87 && b<15.92) }'
}
# d1cell <tag> <ts> <p> <n> <d> <r> [allow_refuse] — D1 anchor/arm cell + cfg identity check
d1cell() {
  local tag=$1 ts=$2 p=$3 n=$4 d=$5 r=$6 refuse=${7:-0}
  local jf=$E/${W}_${tag}.json
  local args="$PIN -ts $ts -p $p -n $n"
  [ "$d" != "0" ] && args="$args -d $d"
  attest "$tag pre" || { echo "WINDOW_ABORT attest-pre $tag $(date -u +%FT%TZ)" >> "$LOG"; echo "ABORT attest $tag"; exit 3; }
  echo "CELL $tag $(date -u +%FT%TZ) LD=$F1LIB args: -m \$MODEL $args -r $r -o json" >> "$LOG"
  local t0=$(date +%s)
  LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH /usr/bin/time -v $F1BIN -m "$MODEL" $args -r $r -o json > "$jf" 2>> "$LOG"
  local rc=$?
  echo "CELL $tag rc=$rc wall=$(( $(date +%s) - t0 ))s $(date -u +%FT%TZ)" >> "$LOG"
  if [ $rc -ne 0 ]; then
    if grep -aiE "device lost|DEVICE_LOST|ZE_RESULT_ERROR_DEVICE_LOST" "$LOG" | tail -5 | grep -q .; then
      echo "WINDOW_ABORT device-lost at $tag $(date -u +%FT%TZ)" >> "$LOG"; echo "ABORT device-lost $tag"; exit 6
    fi
    if [ "$refuse" = "1" ]; then
      echo "FACE_REFUSE $tag ts=$ts rc=$rc (recorded outcome c, §2.2/§7-3) $(date -u +%FT%TZ)" >> "$LOG"
      return 0
    fi
    echo "WINDOW_INVALID cell $tag rc=$rc $(date -u +%FT%TZ)" >> "$LOG"; echo "INVALID cell $tag"; exit 7
  fi
  python3 $R/src/cfgcheck.py "$jf" "$ts" "$p" "$n" "$d" "$r" >> "$LOG" 2>&1 \
    || { echo "WINDOW_INVALID config-identity $tag $(date -u +%FT%TZ)" >> "$LOG"; echo "INVALID config $tag"; exit 8; }
  attest "$tag post" || { echo "WINDOW_INVALID attest-post $tag $(date -u +%FT%TZ)" >> "$LOG"; echo "INVALID attest-post $tag"; exit 4; }
}
# phase_check <name> <needed_seconds>: cap discipline (§10-7); exceed/close/flag
phase_check() {
  local rem=$(( CAP_END - $(date +%s) ))
  echo "PHASE $1 remaining=${rem}s needed=${2}s $(date -u +%FT%TZ)" >> "$LOG"
  if [ "$rem" -lt "$2" ]; then
    echo "CAP_BUDGET_STOP $1 remaining=$rem needed=$2 — window closes, partial data flagged (§10-7)" >> "$LOG"
    echo "== window $W end=$(date -u +%FT%TZ) valid=0 reason=cap-budget-$1 elapsed=$(( $(date +%s) - START ))s" >> "$LOG"
    echo "BUDGET_STOP $1"; exit 9
  fi
}
# sampler_start/stop: mode B = user sampler (M rows @100 ms, engine enum attempted once);
# mode A = toggle state file of the granted root sampler.
sampler_start() {
  if [ "$S3MODE" = "GRANTED" ]; then
    echo ON > $R/s3_state; echo "SAMPLER root state=ON $(date -u +%FT%TZ)" >> "$LOG"
  else
    $R/bin/sysman_sampler --interval-ms 10 --mem-every 10 > "$E/${W}_sampler.csv" 2>&1 &
    SP=$!; echo "SAMPLER user pid=$SP 10ms-poll/100ms-M $(date -u +%FT%TZ)" >> "$LOG"
  fi
}
sampler_stop() {
  if [ "$S3MODE" = "GRANTED" ]; then
    echo OFF > $R/s3_state; echo "SAMPLER root state=OFF $(date -u +%FT%TZ)" >> "$LOG"
  elif [ -n "$SP" ]; then
    kill $SP 2>/dev/null; wait $SP 2>/dev/null
    echo "SAMPLER user stopped $(date -u +%FT%TZ)" >> "$LOG"
  fi
}
# journal_start/stop: continuous co-run journal (S6; process-level basis)
journal_start() {
  JF=$E/journal_$W.log
  ( while :; do
      f=$(foreign)
      echo "$(date -u +%FT%TZ) journal foreign=${f:-none}" >> "$JF"
      sleep 30
    done ) &
  JP=$!
  echo "JOURNAL pid=$JP 30s-cadence $(date -u +%FT%TZ)" >> "$LOG"
}
journal_stop() {
  [ -n "$JP" ] && kill $JP 2>/dev/null
  echo "JOURNAL_STOP $(date -u +%FT%TZ)" >> "$LOG"
}
# window_init <W> <cap> <content>: declaration block (§8.4)
window_init() {
  W=$1; CAP=$2; local content=$3
  START=$(date +%s); CAP_END=$(( START + CAP ))
  LOG=$E/window_$W.log
  # group leader for clean cap-kill: TERM -> kill whole process group
  trap 'echo "== CAP_EXCEEDED $(date -u +%FT%TZ)" >> "$LOG"; trap "" TERM; kill -TERM 0 2>/dev/null; sleep 2; kill -KILL 0 2>/dev/null; exit 9' TERM
  echo "== window $W start=$(date -u +%FT%TZ) cap=${CAP}s content: $content" > "$LOG"
  echo "pinset: $PIN" >> "$LOG"
  echo "env: ZES_ENABLE_SYSMAN=1 GGML_SYCL_GET_MEM_API=0 knobs-unset(XELLAMA_KVW_Q8_0,XELLAMA_PATCH_LOG); S3MODE=$S3MODE" >> "$LOG"
  echo "single-process rule: one measurement process at a time; sampler = declared instrument co-process" >> "$LOG"
}
window_close() {  # <valid 0/1> <reason>
  echo "elapsed=$(( $(date +%s) - START ))s cap=${CAP}s $(date -u +%FT%TZ)" >> "$LOG"
  echo "== window $W end=$(date -u +%FT%TZ) valid=$1 reason=$2" >> "$LOG"
}
identity_block() {
  {
    echo "== identity block $(date -u +%FT%TZ)"
    echo "host=$(hostname) kernel=$(uname -r)"
    dpkg -l 2>/dev/null | grep -iE "intel-opencl-icd |intel-level-zero|intel-compute|level-zero" | awk '{print "pkg:", $2, $3}'
    echo "icpx=$(icpx --version 2>/dev/null | head -1)"
    sha256sum "$MODEL" | sed 's/^/model_sha256=/'
    sha256sum $F1BIN $F1LIB/libggml.so.1.0.0 $F1LIB/libggml-sycl.so.1.0.0 $R/bin/b005_decode $R/bin/sysman_sampler 2>&1 | sed 's/^/sha256=/'
    lspci -nn 2>/dev/null | grep -iE "8086:e211|8086:56a0" | sed 's/^/pci=/'
    sycl-ls 2>/dev/null | sed 's/^/syclls=/'
  } >> "$LOG" 2>&1
  local ms; ms=$(sha256sum "$MODEL" | awk '{print $1}')
  [ "$ms" = "$MODEL_SHA" ]
}
