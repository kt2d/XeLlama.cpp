#!/bin/bash
# s403_breakdown.sh — S4-03 supplementary breakdown arms C/D (load-only, p004log, -lv 4)
# WHY: llama-server installs common_log_default_callback (common/common.cpp:415): llama-lib
#   GGML_LOG_LEVEL_INFO maps to LOG_LEVEL_TRACE(4) and is dropped at the default threshold
#   (verbosity=3, proven in S-05 logs: bbase shows NO sched_reserve INFO either). The reserve
#   breakdown (LLAMA_LOG_INFO in the p004-capacity patch) is only visible at -lv 4.
#   -lv 4 is a LOG-THRESHOLD-ONLY deviation: allocation zero-diff (code path = output filter).
#   It is the single named deviation from the production launch line for arms C/D.
# Arms A/B (probe/slope, canonical argv, in window.out) are unaffected and already recorded.
# argv below is byte-copied from run-p004-replay.sh start_server; the only addition is -lv 4
# (argv.txt recorded per arm as evidence).
set -u
W=${W:-/mnt/nvme/XeLlama.cpp/.packet002/s403}
REPO=/mnt/nvme/XeLlama.cpp/.packet002/repo
BIN=$REPO/p004log/bin/llama-server
BIN_SHA=47e6b477117d02f193eb173937ae66b8adb5874c2b049c8df40f4d8739b8c554
L0=$W/run/tools/l0_vram.py
L0_IDLE_MAX=1073741824
ts(){ echo "[BRK $(date -u +%FT%TZ)] $*"; }
die(){ ts "ABORT: $*"; exit "${2:-1}"; }

[ -f "$L0" ] || die "L0 sampler tool missing (selftest not run?)" 1
got=$(sha256sum "$BIN" | cut -d' ' -f1)
[ "$got" = "$BIN_SHA" ] || die "p004log bin sha drift: $got" 4

export MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
export DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
export ZES_ENABLE_SYSMAN=1
export GGML_SYCL_SPARSE_FA=1 GGML_SYCL_FA_DPAS_SG8=1 GGML_SYCL_SPARSE_FA_PREFILL=32
export GGML_SYCL_FA_ONEDNN=0 GGML_SYCL_DPAS_GEMM=0 LLAMA_SERVER_SLOTS_DEBUG=1 LLAMA_DFLASH_DEV=0
export LLAMA_RESERVE_TENSOR_LOG=1
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || die "setvars failed" 1; set -u
[ -z "${GGML_SYCL_DEVICE_ARCH:-}" ] || die "GGML_SYCL_DEVICE_ARCH set - JIT broken" 1

guards(){
    _tag=$1
    svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
    [ "$svc" = active ] && die "STOP-REPORT R1: service ACTIVE in guards[$_tag]" 2
    pgrep -x llama-server >/dev/null 2>&1 && die "STOP-REPORT R1: llama-server process in guards[$_tag]" 2
    fus=$(fuser /dev/dri/* 2>/dev/null || true)
    [ -n "$fus" ] && die "STOP-REPORT R1: dri consumer $fus in guards[$_tag]" 2
    l0=$(python3 "$L0" 2>/dev/null | tail -1)
    case "$l0" in OK\ used=*) : ;; *) die "guards[$_tag]: L0 sampler failed: $l0" 2 ;; esac
    used=${l0#*used=}; used=${used%% *}
    [ "$used" -le "$L0_IDLE_MAX" ] || die "STOP-REPORT R1: GPU not idle ($l0) in guards[$_tag]" 2
    ts "guards[$_tag] OK: service=$svc pgrep=none fuser=empty L0_used=$used"
}

for UB in 2048 512; do
    D=$W/breakdown/ub$UB
    mkdir -p "$D"
    guards "breakdown-ub$UB"
    {
        echo "== measurement conditions (premise-sheet v1 hard gate 3) =="
        echo "arm=p004log-breakdown phase=vram/breakdown-ub$UB ub=$UB"
        echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "model=$MODEL"
        echo "drafter=$DRAFTER"
        echo "bin=$BIN bin_sha=$BIN_SHA"
        echo "build_mode=JIT (owner-confirmed 2026-12-16) notes=load-only run for reserve breakdown (no probes; sched_reserve happens at context-creation/load). Purpose: LLAMA_RESERVE_TENSOR_LOG breakdown lines"
        echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $UB -c 262144"
        echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192"
        echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99)"
        echo "env=GGML_SYCL_SPARSE_FA=$GGML_SYCL_SPARSE_FA GGML_SYCL_FA_DPAS_SG8=$GGML_SYCL_FA_DPAS_SG8 GGML_SYCL_SPARSE_FA_PREFILL=$GGML_SYCL_SPARSE_FA_PREFILL GGML_SYCL_FA_ONEDNN=$GGML_SYCL_FA_ONEDNN GGML_SYCL_DPAS_GEMM=$GGML_SYCL_DPAS_GEMM LLAMA_SERVER_SLOTS_DEBUG=$LLAMA_SERVER_SLOTS_DEBUG LLAMA_DFLASH_DEV=$LLAMA_DFLASH_DEV ZES_ENABLE_SYSMAN=$ZES_ENABLE_SYSMAN"
        echo "env_observability=LLAMA_RESERVE_TENSOR_LOG=1 (non-empty, F-01)"
        echo "deviation=SINGLE named deviation vs production argv: -lv 4 (log-threshold-only; llama-lib INFO->TRACE(4) mapping in common_log_default_callback requires thold>=4; allocation zero-diff). Everything else byte-copied from run-p004-replay.sh start_server."
    } > "$D/conditions.txt"
    ts "=== BREAKDOWN arm ub$UB START (-lv 4, load-only) ==="
    printf '%s\n' "$BIN" -m "$MODEL" -md "$DRAFTER" --spec-type draft-dflash \
      --spec-draft-n-max 3 --spec-draft-n-ubatch 256 -devd SYCL0 -ngld 99 -ngl 99 \
      -sm tensor -ts 6,4 -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 -b 4096 -ub "$UB" \
      -c 262144 --ctx-checkpoints 4 --checkpoint-min-step 8192 --jinja \
      --host 127.0.0.1 --port 18099 -lv 4 > "$D/argv.txt"
    ( nohup "$BIN" -m "$MODEL" -md "$DRAFTER" \
        --spec-type draft-dflash --spec-draft-n-max 3 \
        --spec-draft-n-ubatch 256 -devd SYCL0 -ngld 99 \
        -ngl 99 -sm tensor -ts 6,4 \
        -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 \
        -b 4096 -ub "$UB" -c 262144 \
        --ctx-checkpoints 4 --checkpoint-min-step 8192 \
        --jinja --host 127.0.0.1 --port 18099 -lv 4 \
        > "$D/server.log" 2>&1 & echo $! > "$D/srv.pid" )
    SRV_PID=$(cat "$D/srv.pid")
    i=0; healthy=0
    while [ "$i" -lt 360 ]; do
        if curl -s "http://127.0.0.1:18099/health" 2>/dev/null | grep -q '"status":"ok"'; then healthy=1; break; fi
        kill -0 "$SRV_PID" 2>/dev/null || { tail -5 "$D/server.log"; die "server exited during load (ub$UB) - see server.log tail above" 5; }
        sleep 2; i=$((i + 1))
    done
    [ "$healthy" = 1 ] || { kill "$SRV_PID" 2>/dev/null; die "not healthy in ~12 min (ub$UB)" 5; }
    sleep 5
    python3 "$L0" > "$D/vram_l0_audit.txt" 2>&1
    ts "ub$UB loaded: $(tail -1 "$D/vram_l0_audit.txt")"
    nb=$(grep -c "kind=node " "$D/server.log" 2>/dev/null || true)
    bg=$(grep -c "BEGIN graph nodes" "$D/server.log" 2>/dev/null || true)
    en=$(grep -c "END nodes_total" "$D/server.log" 2>/dev/null || true)
    ts "ub$UB breakdown presence: BEGIN=$bg kind=node=$nb END=$en"
    if [ "$bg" -lt 1 ] || [ "$en" -lt 1 ]; then
        kill "$SRV_PID" 2>/dev/null; sleep 5
        die "BREAKDOWN lines absent at -lv 4 (ub$UB) - STOP-REPORT; logger assumption wrong" 6
    fi
    kill "$SRV_PID" 2>/dev/null
    wait "$SRV_PID" 2>/dev/null
    sleep 5
    ts "ub$UB server stopped; log=$(grep -c '' "$D/server.log") lines"
    if [ "$UB" = 2048 ]; then guards between-breakdown-arms
    else
        ps=$(systemctl is-active llama-server.service 2>/dev/null || true)
        ts "post-breakdown: service=$ps pgrep=$(pgrep -x llama-server | wc -l) L0=[$(python3 "$L0" 2>/dev/null | tail -1)]"
    fi
done
ts "=== BREAKDOWN arms DONE ==="
