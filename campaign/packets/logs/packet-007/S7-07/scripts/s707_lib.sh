#!/bin/bash
# S7-07 common library (packet-007 GPU window W4: 108k ablation ceilings, 1 warm + 2 runs).
# Arc host, bash-only (lesson: Arc login shell is dash -> scp tar + bash script.sh).
# Derived from S7-06 s706_lib.sh (ablation harness: C1 firing gate / rc contract / C5 env records)
# merged with S7-03 s703_lib.sh 108k machinery (fixture s701-108k.txt sha a2324a90..ebcd02,
# 720x2s load-wait cap, silence monitor with declared kill caps, VRAM poller, JIT snapshots).
# Window (owner ruling 2026-12-18 firing + Row dispatch): k108_warm (census OFF, NON-measurement)
#   -> k108_base (census ON, P007_ABLATE unset) -> k108_K2_fa (census ON, P007_ABLATE=fa).
# K3 idx_topk is NOT run here: R3 retreat confirmed in S7-06 (died during LOAD 2/2; load happens
# before context scaling -> retrying at 108k is re-hashing plan R3, forbidden absent owner order).
# Production protection: guards() is read-only; never starts/stops llama-server.service.
# Exit-code contract (batch relies on it): 0 ok | 2 BAD window-halt | 3 C1 NON-FIRING window-HALT |
# 4 R3 retreat (this arm cannot be ablated; window may continue).

P002=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P002/repo
S707=$P002/p007-run/s707
BIN=$REPO/p007ablate/bin/llama-server
LIBLLAMA_SHA_EXPECT=922346dfea550a4d20eea6ed733331a377fa1fe68f8712da52f4ad35ab615731
VERSION_EXPECT='build 12989, commit 7eca679bb'
L0TOOL=$P002/p004-run/run/tools/l0_vram.py
ASK=$S707/tools/ask.py
ASK_SHA_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
FIX108=$P002/p007-run/fixtures/s701-108k.txt
FIX108_SHA_EXPECT=a2324a90c3bbe5f2d11284405e222fe6fe2f386d3ca71216bc94c3ae72ebcd02
CEDIR=$S707/census
TL=$S707/timeline.txt
MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
PORT=18099
CTX=262144
UB=2048
BUILD_MODE='JIT (owner-confirmed 2026-12-16; GGML_SYCL_DEVICE_ARCH unset)'
# silence/abort thresholds (declared BEFORE the window; S7-03 W2 measured 108k census-ON request
# wall 1012 s with census rows alive (max epoch gap 2.53 s); harness caps per S7-06 lesson 5 --
# never wait infinitely on a hung ablation arm):
STALL_KILL_ON=600     # census-ON run: census TSV rows frozen this long -> kill (S7-03 max gap 2.53 s)
SILENCE_ALERT=1800    # request beyond this -> dump diagnostics to monitor log (continue)
HARD_KILL=2700        # request wall beyond this -> kill server (45 min; S7-03 worst wall was 1012 s)
NEOCACHE=$HOME/.cache/neo_compiler_cache

s707_setvars(){ set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true; }

# production env 8 vars (premise-sheet v1 正本) -- identical to S7-02/S7-03/S7-06 (matched series).
s707_env8(){
  export GGML_SYCL_SPARSE_FA=1
  export GGML_SYCL_FA_DPAS_SG8=1
  export GGML_SYCL_SPARSE_FA_PREFILL=32
  export GGML_SYCL_FA_ONEDNN=0
  export GGML_SYCL_DPAS_GEMM=0
  export LLAMA_SERVER_SLOTS_DEBUG=1
  export LLAMA_DFLASH_DEV=0
  export ZES_ENABLE_SYSMAN=1
}

# run table (Row-dispatch W4 run table = plan S7-07 table mechanically reduced: K3 excluded per R3).
# sets globals: TOK (P007_ABLATE token, empty for base/warm), MASK (expected abl_mask), NPRED,
#               CENSUS (1|0), PURPOSE
s707_runspec(){
  TOK=; MASK=0; NPRED=32
  case "$1" in
    k108_warm)   CENSUS=0; PURPOSE="warmup for the NEW p007ablate bin at 108k (JIT/load evidence; EXCLUDED from measurement); doubles as OFF probe (census unset + P007_ABLATE unset -> zero census files, zero banners)" ;;
    k108_base)   CENSUS=1; PURPOSE="measurement base arm (census ON, ablation OFF) -- same-window matched baseline; reproduction vs S7-03 k108_verify_on disclosed in analysis" ;;
    k108_K2_fa)  TOK=fa; MASK=32; CENSUS=1; PURPOSE="measurement K2 fa ablation arm (optimistic ceiling of FA class at 108k; output INVALID BY DESIGN)" ;;
    *) bad "unknown run '$1' (not in W4 run table)" ;;
  esac
}

bad(){ echo "[S707][BAD] $*" >&2; exit 2; }
L(){ echo "[$(date -u +%FT%TZ)] [S707] $*"; }
tl(){ # timeline event (millisecond UTC): operator-visible silence is computed from this stream
  echo "$(date -u +%FT%T.%3NZ) $*" >> "$TL"; echo "[$(date -u +%FT%T.%3NZ)] TL $*";
}

guards(){ # read-only production protection (same procedure as S7-02/S7-03/S7-06)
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

bin_check(){ # standing practice: identity = --version (libllama-common) + libllama.so sha
  local gotll gotver
  gotll=$(sha256sum "$REPO/p007ablate/bin/libllama.so" | cut -d' ' -f1)
  [ "$gotll" = "$LIBLLAMA_SHA_EXPECT" ] || bad "bin drift libllama.so: $gotll"
  gotver=$("$BIN" --version 2>&1 | head -1)
  case "$gotver" in *"$VERSION_EXPECT"*) ;; *) bad "bin drift --version: '$gotver' != '$VERSION_EXPECT'" ;; esac
  L "bin re-check MATCH: p007ablate libllama=$gotll | $gotver"
}

fixture_check(){ # fixture_check <path> <expected sha>
  local got
  [ -f "$1" ] || bad "fixture missing: $1"
  got=$(sha256sum "$1" | cut -d' ' -f1)
  [ "$got" = "$2" ] || bad "fixture drift $1: $got != $2"
  echo "$got"
}

vram(){ python3 "$L0TOOL" 2>&1 | tail -1; }            # aggregate line
pcache_kb(){ free -k | awk 'NR==2{print $6}'; }        # buff/cache kB (S7-03 lesson: free -k, not /proc/meminfo 'Mem:')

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

# start_server <SRV_LOG> ; census + P007_ABLATE env already exported by caller.
# returns 1 on load failure (caller classifies warm/base=BAD-halt vs fa-arm=R3 retreat),
# never exits itself. 720x2 s = 24 min load cap (S7-03 108k allowance).
start_server(){
  local log=$1
  SRV_PID=""
  mkdir -p "$(dirname "$log")"
  "$BIN" -m "$MODEL" -md "$DRAFTER" \
    --spec-type draft-dflash --spec-draft-n-max 3 \
    --spec-draft-n-ubatch 256 -devd SYCL0 -ngld 99 \
    -ngl 99 -sm tensor -ts 6,4 \
    -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 \
    -b 4096 -ub "$UB" -c "$CTX" \
    --ctx-checkpoints 4 --checkpoint-min-step 8192 \
    --jinja --host 127.0.0.1 --port "$PORT" -lv 4 \
    > "$log" 2>&1 &
  SRV_PID=$!
  local i=0 t_load=$SECONDS
  while [ "$i" -lt 720 ]; do
    if curl -s "http://127.0.0.1:$PORT/health" 2>/dev/null | grep -q '"status":"ok"'; then
      LOAD_S=$((SECONDS - t_load))
      L "server healthy load_s=$LOAD_S pid=$SRV_PID"
      tl "$CURRENT_RUN server_healthy load_s=$LOAD_S pid=$SRV_PID"
      return 0
    fi
    kill -0 "$SRV_PID" 2>/dev/null || { LOAD_S=$((SECONDS - t_load)); return 1; }
    sleep 2
    i=$((i + 1))
  done
  kill "$SRV_PID" 2>/dev/null
  LOAD_S=$((SECONDS - t_load))
  return 1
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

monitor(){ # monitor <run> <census 0|1> <census_tsv_or_-> <srv_log> ; backgrounded, self-exits when server dies
  local run=$1 census=$2 ctsv=$3 log=$4
  ( local t0=$SECONDS last_rows=-1 last_moved=$SECONDS alerted=0
    while kill -0 "$SRV_PID" 2>/dev/null; do
      local el rows l
      el=$((SECONDS - t0))
      if [ "$census" = 1 ]; then
        rows=$(wc -l < "$ctsv" 2>/dev/null || echo 0)
        [ "$rows" != "$last_rows" ] && last_moved=$SECONDS
        mb=rows=$rows
      else
        mb=logkb=$(( $(wc -c < "$log" 2>/dev/null || echo 0) / 1024 ))
      fi
      l=$(python3 "$L0TOOL" 2>/dev/null | tail -1)
      echo "$(date -u +%FT%T.%3NZ) MON $run el=${el}s $mb $l" >> "$S707/runs/$run/monitor.txt"
      # declared abort rules (see header): census-ON stall kill / silence alert / hard kill
      if [ "$census" = 1 ] && [ $((SECONDS - last_moved)) -gt "$STALL_KILL_ON" ]; then
        echo "$(date -u +%FT%T.%3NZ) S707-ABORT $run census-stall ${STALL_KILL_ON}s (rows=$rows)" >> "$TL"
        kill "$SRV_PID" 2>/dev/null
      fi
      if [ "$el" -gt "$SILENCE_ALERT" ] && [ "$alerted" = 0 ]; then
        alerted=1
        echo "$(date -u +%FT%T.%3NZ) S707-ALERT $run request-el=${el}s > alert=${SILENCE_ALERT}s (still running)" >> "$TL"
        tail -3 "$log" | sed "s/^/$(date -u +%FT%T.%3NZ) ALERTTAIL /" >> "$S707/runs/$run/monitor.txt"
      fi
      if [ "$el" -gt "$HARD_KILL" ]; then
        echo "$(date -u +%FT%T.%3NZ) S707-ABORT $run hard-kill el=${el}s>${HARD_KILL}s" >> "$TL"
        kill "$SRV_PID" 2>/dev/null
      fi
      sleep 30
    done ) &
  MON_PID=$!
}

conditions(){ # conditions <runname> <fixture_desc> <outdir> ; uses TOK/MASK/CENSUS/PURPOSE globals (C5)
  local run=$1 fixd=$2 od=$3
  mkdir -p "$od"
  {
    echo "== measurement conditions (premise-sheet v1 hard gate 3 + S7-03 108k procedure + CodeReview carry C5) =="
    echo "run=$run date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "run_purpose=$PURPOSE"
    echo "model=$MODEL"
    echo "drafter=$DRAFTER (variant=dflash, verify arm for every W4 run)"
    echo "bin=$BIN"
    echo "bin_identity=$("$BIN" --version 2>&1 | head -1) libllama.so=sha256:$LIBLLAMA_SHA_EXPECT"
    echo "build_mode=$BUILD_MODE"
    echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $UB -c $CTX"
    echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192 (-mg 0 omitted = default 0, same interpretation as packet-004 ARM_NOTES)"
    echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99)"
    echo "env=GGML_SYCL_SPARSE_FA=$GGML_SYCL_SPARSE_FA GGML_SYCL_FA_DPAS_SG8=$GGML_SYCL_FA_DPAS_SG8 GGML_SYCL_SPARSE_FA_PREFILL=$GGML_SYCL_SPARSE_FA_PREFILL GGML_SYCL_FA_ONEDNN=$GGML_SYCL_FA_ONEDNN GGML_SYCL_DPAS_GEMM=$GGML_SYCL_DPAS_GEMM LLAMA_SERVER_SLOTS_DEBUG=$LLAMA_SERVER_SLOTS_DEBUG LLAMA_DFLASH_DEV=$LLAMA_DFLASH_DEV ZES_ENABLE_SYSMAN=$ZES_ENABLE_SYSMAN"
    echo "P007_ABLATE=${TOK:-(unset)}  # C5 real value as exported to the server process (base/warm arm: never set)"
    echo "expected_abl_mask=$MASK expected_abl_skip_class=${TOK:-none} # C1 arm identity"
    if [ "$CENSUS" = 1 ]; then
      echo "census=ON: GGML_SYCL_GRAPH_CENSUS=$CTSV (non-empty value; wall=entry+wait per banner; 59-col TSV with abl_* tail)"
    else
      echo "census=OFF probe: GGML_SYCL_GRAPH_CENSUS unset in server env (zero-output probe C-4 form)"
    fi
    echo "GGML_SYCL_ENABLE_GRAPH=${GGML_SYCL_ENABLE_GRAPH:-unset->default0 (source ggml-sycl.cpp int g_ggml_sycl_enable_graph = 0; env read)}"
    echo "verbosity=-lv 4 (same as S7-02/S7-03 declared deviation: per-token timing visibility)"
    echo "output_validity=$([ -z "$TOK" ] && echo 'normal (ablation OFF on this arm)' || echo 'INVALID BY DESIGN (ablation ON; MEASUREMENT ONLY - NEVER MERGE)')"
    echo "fixture=$fixd"
    echo "dev_phys_map_note=TSV dev_phys rows are authoritative; sycl-ls level_zero:0=B60/level_zero:1=A770 and lspci 10:00.0 B60 / 06:00.0 A770 measured in phase0"
    echo "abort_rules=census-ON stall ${STALL_KILL_ON}s kill / silence alert ${SILENCE_ALERT}s / hard kill ${HARD_KILL}s (S7-03 W2 measured 108k census-ON walls: verify 1012 s / decode 980 s; prefill-dominated)"
  } > "$od/conditions.txt"
  L "conditions -> $od/conditions.txt"
}

# C1 firing-signature check is inlined in s707_run.sh (single place, writes
# $OD/firing_signature.txt and maps problems to exit codes: 3 = NON-FIRING halt).
