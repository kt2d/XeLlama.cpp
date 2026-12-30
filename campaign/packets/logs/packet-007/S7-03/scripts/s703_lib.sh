#!/bin/bash
# S7-03 common library (packet-007 GPU window W2: 108k warmup + 2 census-v2 measurement arms).
# Arc host, bash-only (lesson: Arc login shell is dash -> scp + bash script.sh).
# Derived from S7-02 s702_lib.sh (campaign/packets/logs/packet-007/S7-02/scripts/) with:
#   - fixture 108k (s701-108k.txt sha a2324a90..ebcd02, 109,158 tok)
#   - warmup run support (census OFF, declared non-measurement; JIT/load evidence)
#   - per-run VRAM poller (l0_vram.py MOD lines per device), JIT-cache snapshots, page cache state
#   - silence monitor with declared abort thresholds
# Production protection: guards() is read-only; never starts/stops llama-server.service.

P002=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P002/repo
S703=$P002/p007-run/s703
BIN=$REPO/p007census2/bin/llama-server
LIBLLAMA_SHA_EXPECT=cecd3ee728f849fde3fc20bfb375f4c608cff6256dd9a3afcf18bf1457ed57ef
L0TOOL=$P002/p004-run/run/tools/l0_vram.py
ASK=$S703/tools/ask.py
ASK_SHA_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
FIX108=$P002/p007-run/fixtures/s701-108k.txt
FIX108_SHA_EXPECT=a2324a90c3bbe5f2d11284405e222fe6fe2f386d3ca71216bc94c3ae72ebcd02
CEDIR=$S703/census
TL=$S703/timeline.txt
MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
PORT=18099
CTX=262144
UB=2048
BUILD_MODE='JIT (owner-confirmed 2026-12-16; GGML_SYCL_DEVICE_ARCH unset)'
# silence/abort thresholds (declared BEFORE the window; plan est. prefill ~800 s census-ON):
STALL_KILL_ON=600     # census-ON run: census TSV mtime frozen this long -> kill (S7-02 max ON gap was 2.3 s)
SILENCE_ALERT=1800    # no request completion this long -> dump diagnostics to monitor log (continue)
HARD_KILL=2700        # request wall beyond this -> kill server (45 min; est. upper bound 75 min window)
NEOCACHE=$HOME/.cache/neo_compiler_cache

s703_setvars(){ set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true; }

# production env 8 vars (premise-sheet v1 正本):
s703_env8(){
  export GGML_SYCL_SPARSE_FA=1
  export GGML_SYCL_FA_DPAS_SG8=1
  export GGML_SYCL_SPARSE_FA_PREFILL=32
  export GGML_SYCL_FA_ONEDNN=0
  export GGML_SYCL_DPAS_GEMM=0
  export LLAMA_SERVER_SLOTS_DEBUG=1
  export LLAMA_DFLASH_DEV=0
  export ZES_ENABLE_SYSMAN=1
}

bad(){ echo "[S703][BAD] $*" >&2; exit 2; }
L(){ echo "[$(date -u +%FT%TZ)] [S703] $*"; }
tl(){ echo "$(date -u +%FT%T.%3NZ) $*" >> "$TL"; echo "[$(date -u +%FT%T.%3NZ)] TL $*"; }

guards(){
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

modules(){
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

vram(){ python3 "$L0TOOL" 2>&1 | tail -1; }            # aggregate line
pcache_kb(){ free -k | awk 'NR==2{print $6}'; }  # buff/cache kB; the 'Mem:' line is free output, NOT in /proc/meminfo (fixed during W2)

neo_snap(){ # JIT cache footprint snapshot (single line)
  local n d
  n=$(find "$NEOCACHE" -type f 2>/dev/null | wc -l)
  d=$(du -sk "$NEOCACHE" 2>/dev/null | cut -f1)
  echo "neo_cache_files=$n neo_cache_kb=$d at=$(date -u +%FT%TZ)"
}

vram_poll_start(){ # vram_poll_start <outfile> ; samples every 5 s incl. per-device MOD lines
  ( while :; do
      python3 "$L0TOOL" 2>/dev/null | sed "s/^/$(date -u +%FT%T.%3NZ) /" >> "$1"
      sleep 5
    done ) &
  VRAM_POLL_PID=$!
  L "vram poller started pid=$VRAM_POLL_PID -> $1"
}
vram_poll_stop(){
  if [ -n "${VRAM_POLL_PID:-}" ]; then
    kill "$VRAM_POLL_PID" 2>/dev/null; wait "$VRAM_POLL_PID" 2>/dev/null
    VRAM_POLL_PID=""
    L "vram poller stopped"
  fi
}

# start_server <variant: dflash|nospec> <SRV_LOG> ; census env already exported by caller
start_server(){
  local variant=$1 log=$2
  SRV_PID=""
  mkdir -p "$(dirname "$log")"
  if [ "$variant" = dflash ]; then
    # production shape (DFlash ON): S6-04/S7-02 byte-copy argv + '-lv 4' (declared deviation)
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
  while [ "$i" -lt 720 ]; do   # 108k allowance: up to ~24 min for load (S7-02 used 360=12 min)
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
  bad "server not healthy after ~24 min"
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

monitor(){ # monitor <run> <census 0|1> <census_tsv_or_-> <srv_log> ; runs backgrounded, self-exits when server dies
  local run=$1 census=$2 ctsv=$3 log=$4
  ( local t0=$SECONDS last_rows=-1 last_moved=$SECONDS alerted=0
    while kill -0 "$SRV_PID" 2>/dev/null; do
      local el rows mb l
      el=$((SECONDS - t0))
      if [ "$census" = 1 ]; then
        rows=$(wc -l < "$ctsv" 2>/dev/null || echo 0)
        [ "$rows" != "$last_rows" ] && last_moved=$SECONDS
        mb=rows=$rows
      else
        mb=logkb=$(( $(wc -c < "$log" 2>/dev/null || echo 0) / 1024 ))
      fi
      l=$(python3 "$L0TOOL" 2>/dev/null | tail -1)
      echo "$(date -u +%FT%T.%3NZ) MON $run el=${el}s $mb $l" >> "$S703/runs/$run/monitor.txt"
      # declared abort rules (see header): census-ON stall kill
      if [ "$census" = 1 ] && [ $((SECONDS - last_moved)) -gt "$STALL_KILL_ON" ]; then
        echo "$(date -u +%FT%T.%3NZ) S703-ABORT $run census-stall ${STALL_KILL_ON}s (rows=$rows)" >> "$TL"
        kill "$SRV_PID" 2>/dev/null
      fi
      if [ "$el" -gt "$SILENCE_ALERT" ] && [ "$alerted" = 0 ]; then
        alerted=1
        echo "$(date -u +%FT%T.%3NZ) S703-ALERT $run request-el=${el}s > alert=${SILENCE_ALERT}s (still running)" >> "$TL"
        tail -3 "$log" | sed "s/^/$(date -u +%FT%T.%3NZ) ALERTTAIL /" >> "$S703/runs/$run/monitor.txt"
      fi
      if [ "$el" -gt "$HARD_KILL" ]; then
        echo "$(date -u +%FT%T.%3NZ) S703-ABORT $run hard-kill el=${el}s>${HARD_KILL}s" >> "$TL"
        kill "$SRV_PID" 2>/dev/null
      fi
      sleep 30
    done ) &
  MON_PID=$!
}

conditions(){ # conditions <runname> <purpose> <variant> <census_desc> <fixture_desc> <outdir>
  local run=$1 purpose=$2 variant=$3 cens=$4 fixd=$5 od=$6
  mkdir -p "$od"
  {
    echo "== measurement conditions (premise-sheet v1 hard gate 3 + S6-04 C-2, S7-02 procedure reuse) =="
    echo "run=$run date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "run_purpose=$purpose"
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
    echo "verbosity=-lv 4 (same declared deviation as S7-02: per-token timing visibility)"
    echo "fixture=$fixd"
    echo "dev_phys_map_note=TSV dev_phys rows are authoritative; sycl-ls level_zero:0=B60/level_zero:1=A770 and lspci 10:00.0 B60 / 06:00.0 A770 measured in phase0 log"
    echo "abort_rules=census-ON stall ${STALL_KILL_ON}s kill / silence alert ${SILENCE_ALERT}s / hard kill ${HARD_KILL}s (plan est. 108k census-ON prefill ~800 s)"
  } > "$od/conditions.txt"
  L "conditions -> $od/conditions.txt"
}
