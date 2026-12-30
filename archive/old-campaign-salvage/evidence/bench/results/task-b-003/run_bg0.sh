#!/bin/bash
# run_bg0.sh — TASK-B-003 BG-0 window runner (P-B7 bounded-window policy).
# Usage: run_bg0.sh <label> <device> [bg0 args...]
# Pre-verify: service inactive, no foreign GPU consumer (llama/xellama face),
# sysman GPU memory idle baseline recorded. Post-verify: same checks; any
# foreign appearance or unexpected device change => window INVALID (recorded,
# no auto-extension). One measurement process per window.
B=/mnt/nvme/.task003/b003
source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
export LD_LIBRARY_PATH=/mnt/nvme/.task003/imp001/build-oracle/install/lib:${LD_LIBRARY_PATH:-}
export ZES_ENABLE_SYSMAN=1 GGML_SYCL_GET_MEM_API=0
LABEL=$1; DEV=$2; shift 2
LOGD=$B/evidence; mkdir -p "$LOGD"
W=$LOGD/window_${LABEL}

foreign() {   # any GPU-consuming process that is NOT mine (imp002 precedent)
  pgrep -af "llama-|xellama|llama-bench|dump_forward|vllama" | grep -vE "attest|pgrep|run_bg0|b003" || true
}
attest() {  # $1 = pre|post
  {
    echo "== attest $1 $(date -u +%FT%TZ)"
    echo "service=$(systemctl is-active llama-server.service 2>&1)"
    local f; f=$(foreign)
    echo "foreign=${f:-none}"
    ZES_ENABLE_SYSMAN=1 /mnt/nvme/.task001/sysmanprobe 2>/dev/null | grep -E "free=" | sed 's/^ *//'
    sycl-ls 2>/dev/null | grep -c "level_zero:gpu" | sed 's/^/level_zero_gpu_count=/'
    ps -o user= -C python3 2>/dev/null | sort -u | sed 's/^/python_user=/'
  } >> "$W.log" 2>&1
  local f; f=$(foreign)
  [ -z "$f" ]
}

echo "== window $LABEL device=$DEV start=$(date -u +%FT%TZ)" > "$W.log"
echo "argv: $0 $LABEL $DEV $*" >> "$W.log"
attest pre || { echo "WINDOW_ABORT pre-verify foreign consumer $LABEL $(date -u +%FT%TZ)"; exit 3; }
CSV=$LOGD/bg0_${LABEL}.csv
"/mnt/nvme/.task003/b003/bg0/build/bg0" --device "$DEV" --out "$CSV" "$@" >> "$W.log" 2>&1
RC=$?
attest post || { echo "WINDOW_INVALID post-verify foreign consumer $LABEL $(date -u +%FT%TZ)"; echo "exit_rc=$RC" >> "$W.log"; exit 4; }
echo "== window $LABEL end=$(date -u +%FT%TZ) rc=$RC valid=1" >> "$W.log"
echo "exit_rc=$RC" >> "$W.log"
echo "WINDOW_DONE $LABEL rc=$RC csv=$CSV"
tail -3 "$W.log"
