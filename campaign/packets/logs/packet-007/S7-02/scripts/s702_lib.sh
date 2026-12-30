#!/bin/bash
# S7-02 common library (packet-007 GPU window W1: census v2 4 arms + OFF probes). Arc host, bash-only.
# Derived from S6-04 s604_lib.sh (campaign/packets/logs/packet-006/S6-04/scripts/) with:
#   - BIN -> p007census2 (census v2, build 12988 @ 54dfcb425, libllama cecd3ee7..ed57ef)
#   - server argv adds -lv 4 (per-token timing visibility; deviation from S6-04 byte-copy declared)
#   - timeline events for longest-silence measurement
# Production protection: guards() is read-only; never starts/stops llama-server.service.

P002=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P002/repo
S702=$P002/p007-run/s702
BIN=$REPO/p007census2/bin/llama-server
LIBLLAMA_SHA_EXPECT=cecd3ee728f849fde3fc20bfb375f4c608cff6256dd9a3afcf18bf1457ed57ef
L0TOOL=$P002/p004-run/run/tools/l0_vram.py
ASK=$S702/tools/ask.py
ASK_SHA_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
FIX40=$P002/p006-run/s604/fixtures/s604-40k.txt
FIX40_SHA_EXPECT=136579bd7f13aca84fe12cd85677574a1f513f3d86c8365ec0519cb6f3e038fd
FIXSHORT=$P002/p005-run/s510/fixtures/greedy-a.txt
FIXSHORT_SHA_EXPECT=57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626
CEDIR=$S702/census
TL=$S702/timeline.txt
MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
PORT=18099
CTX=262144
UB=2048
BUILD_MODE='JIT (owner-confirmed 2026-12-16; GGML_SYCL_DEVICE_ARCH unset)'

s702_setvars(){ set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true; }

# production env 8 vars (premise-sheet v1 正本):
s702_env8(){
  export GGML_SYCL_SPARSE_FA=1
  export GGML_SYCL_FA_DPAS_SG8=1
  export GGML_SYCL_SPARSE_FA_PREFILL=32
  export GGML_SYCL_FA_ONEDNN=0
  export GGML_SYCL_DPAS_GEMM=0
  export LLAMA_SERVER_SLOTS_DEBUG=1
  export LLAMA_DFLASH_DEV=0
  export ZES_ENABLE_SYSMAN=1
}

bad(){ echo "[S702][BAD] $*" >&2; exit 2; }
L(){ echo "[$(date -u +%FT%TZ)] [S702] $*"; }
tl(){ # timeline event (millisecond UTC): operator-visible silence is computed from this stream
  echo "$(date -u +%FT%T.%3NZ) $*" >> "$TL"; echo "[$(date -u +%FT%T.%3NZ)] TL $*"; }

guards(){ # read-only production protection (same procedure as S6-04/S5-10/S4-05)
  local svc pcount fus l0 used
  svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
  [ "$svc" = active ] && bad "guards: llama-server.service ACTIVE (do not start anything; report owner)"
  pcount=$(pgrep -xc llama-server 2>/dev/null || true); pcount=${pcount:-0}
  [ "$pcount" != 0 ] && bad "guards: llama-server process exists ($pcount)"
  fus=$(fuser /dev/dri/* 2>/dev/null || true)
  [ -n "$fus" ] && bad "guards: /dev/dri consumer: $fus"
  l0=$(python3 "$L0TOOL" 2>/dev/null | tail -1)
  case "$l0" in OK\ used=*)
    used=${l0#*used=}; used=${used%% *}
    [ "$used" -le 1073741824 ] || bad "guards: GPU not idle used=$used > 1 GiB"
    ;; *) bad "guards: L0 sampler failed: $l0" ;;
  esac
  L "guards OK: svc=$svc pgrep=0 fuser=empty L0_used=$used"
}

modules(){ # level_zero :gpu count + lspci BDF (never sycl-ls line count alone)
  local n
  n=$(sycl-ls 2>/dev/null | grep -i level_zero | grep -ci ':gpu' || true)
  [ "$n" = 2 ] || bad "modules: level_zero :gpu count=$n != 2"
  sycl-ls 2>/dev/null | grep -i level_zero | grep -i ':gpu' | sed 's/^/    /'
  lspci -nn 2>/dev/null | grep -iE 'vga|display' | sed 's/^/    /'
  L "modules OK: level_zero :gpu count=2 (B60 + A770 above)"
}

bin_check(){
  local gotll
  gotll=$(sha256sum "$REPO/p007census2/bin/libllama.so" | cut -d' ' -f1)
  [ "$gotll" = "$LIBLLAMA_SHA_EXPECT" ] || bad "bin drift libllama.so: $gotll"
  L "bin re-check MATCH: p007census2 libllama=$gotll"
  "$BIN" --version 2>&1 | head -1 | sed 's/^/    /'
}

fixture_check(){ # fixture_check <path> <expected sha>
  local got
  [ -f "$1" ] || bad "fixture missing: $1"
  got=$(sha256sum "$1" | cut -d' ' -f1)
  [ "$got" = "$2" ] || bad "fixture drift $1: $got != $2"
  echo "$got"
}

# start_server <variant: dflash|nospec> <SRV_LOG> ; census env already exported by caller
start_server(){
  local variant=$1 log=$2
  SRV_PID=""
  mkdir -p "$(dirname "$log")"
  if [ "$variant" = dflash ]; then
    # production shape (DFlash ON): S6-04 byte-copy argv + '-lv 4' (declared deviation)
    "$BIN" -m "$MODEL" -md "$DRAFTER" \
      --spec-type draft-dflash --spec-draft-n-max 3 \
      --spec-draft-n-ubatch 256 -devd SYCL0 -ngld 99 \
      -ngl 99 -sm tensor -ts 6,4 \
      -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 \
      -b 4096 -ub "$UB" -c "$CTX" \
      --ctx-checkpoints 4 --checkpoint-min-step 8192 \
      --jinja --host 127.0.0.1 --port "$PORT" -lv 4 \
      > "$log" 2>&1 &
  else
    # normal decode (no speculation): same production shape without drafter/spec flags
    "$BIN" -m "$MODEL" \
      -ngl 99 -sm tensor -ts 6,4 \
      -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 \
      -b 4096 -ub "$UB" -c "$CTX" \
      --ctx-checkpoints 4 --checkpoint-min-step 8192 \
      --jinja --host 127.0.0.1 --port "$PORT" -lv 4 \
      > "$log" 2>&1 &
  fi
  SRV_PID=$!
  local i=0 t_load=$SECONDS
  while [ "$i" -lt 360 ]; do
    if curl -s "http://127.0.0.1:$PORT/health" 2>/dev/null | grep -q '"status":"ok"'; then
      L "server healthy (variant=$variant) load_s=$((SECONDS - t_load)) pid=$SRV_PID"
      LOAD_S=$((SECONDS - t_load))
      tl "$CURRENT_RUN server_healthy variant=$variant load_s=$LOAD_S pid=$SRV_PID"
      return 0
    fi
    kill -0 "$SRV_PID" 2>/dev/null || { tail -30 "$log"; bad "server exited during load (see $log)"; }
    sleep 2
    i=$((i + 1))
  done
  tail -30 "$log"
  bad "server not healthy after ~12 min"
}

stop_server(){
  if [ -n "${SRV_PID:-}" ]; then
    kill "$SRV_PID" 2>/dev/null
    wait "$SRV_PID" 2>/dev/null
    SRV_PID=""
    L "server stopped; draining 5 s"
    sleep 5
  fi
}

conditions(){ # conditions <runname> <variant> <census_desc> <fixture_desc> <outdir>
  local run=$1 variant=$2 cens=$3 fixd=$4 od=$5
  mkdir -p "$od"
  {
    echo "== measurement conditions (premise-sheet v1 hard gate 3 + S6-04 C-2, S7-02 reuse) =="
    echo "run=$run date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "model=$MODEL"
    echo "drafter=$DRAFTER (variant=$variant)"
    echo "bin=$BIN"
    echo "bin_identity=$("$BIN" --version 2>&1 | head -1) libllama.so=sha256:$LIBLLAMA_SHA_EXPECT"
    echo "build_mode=$BUILD_MODE"
    echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $UB -c $CTX"
    echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192 (-mg 0 omitted = default 0, same interpretation as packet-004 ARM_NOTES)"
    if [ "$variant" = dflash ]; then
      echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99)"
    else
      echo "dflash=NONE (normal decode arm)"
    fi
    echo "env=GGML_SYCL_SPARSE_FA=$GGML_SYCL_SPARSE_FA GGML_SYCL_FA_DPAS_SG8=$GGML_SYCL_FA_DPAS_SG8 GGML_SYCL_SPARSE_FA_PREFILL=$GGML_SYCL_SPARSE_FA_PREFILL GGML_SYCL_FA_ONEDNN=$GGML_SYCL_FA_ONEDNN GGML_SYCL_DPAS_GEMM=$GGML_SYCL_DPAS_GEMM LLAMA_SERVER_SLOTS_DEBUG=$LLAMA_SERVER_SLOTS_DEBUG LLAMA_DFLASH_DEV=$LLAMA_DFLASH_DEV ZES_ENABLE_SYSMAN=$ZES_ENABLE_SYSMAN"
    echo "census=$cens"
    echo "GGML_SYCL_ENABLE_GRAPH=${GGML_SYCL_ENABLE_GRAPH:-unset->default0 (source ggml-sycl.cpp:102 int g_ggml_sycl_enable_graph = 0; :460 env read)}"
    echo "verbosity=-lv 4 (S7-02 addition vs S6-04 byte-copy argv: per-token timing visibility; declared deviation)"
    echo "fixture=$fixd"
    echo "dev_phys_map_note=TSV dev_phys rows are authoritative; sycl-ls level_zero:0=B60/level_zero:1=A770 and lspci 10:00.0 B60 / 06:00.0 A770 measured in phase0 log"
  } > "$od/conditions.txt"
  L "conditions -> $od/conditions.txt"
}
