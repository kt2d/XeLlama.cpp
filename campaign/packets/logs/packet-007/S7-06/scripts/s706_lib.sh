#!/bin/bash
# S7-06 common library (packet-007 GPU window W3: ablation ceilings, 9 runs). Arc host, bash-only.
# Derived from S7-02 s702_lib.sh (campaign/packets/logs/packet-007/S7-02/scripts/) with:
#   - BIN -> p007ablate (NEVER MERGE instrument build 12989 @ 7eca679bb, libllama 922346dfea..5731)
#   - all arms census ON + variant dflash (verify); P007_ABLATE=<token> per owner run table
#   - CodeReview carries C1 (firing-signature hard gate; non-firing arm = STOP), C5 (env real values
#     recorded per run incl. P007_ABLATE / (unset)); R3 crash -> declared retreat (rc=4), not a hack.
# Production protection: guards() is read-only; never starts/stops llama-server.service.
# Exit-code contract (batch relies on it): 0 ok | 2 BAD window-halt | 3 C1 NON-FIRING window-HALT |
# 4 R3 retreat (this arm cannot be ablated; window may continue).

P002=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P002/repo
S706=$P002/p007-run/s706
BIN=$REPO/p007ablate/bin/llama-server
LIBLLAMA_SHA_EXPECT=922346dfea550a4d20eea6ed733331a377fa1fe68f8712da52f4ad35ab615731
VERSION_EXPECT='build 12989, commit 7eca679bb'
L0TOOL=$P002/p004-run/run/tools/l0_vram.py
ASK=$S706/tools/ask.py
ASK_SHA_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
FIX40=$P002/p006-run/s604/fixtures/s604-40k.txt
FIX40_SHA_EXPECT=136579bd7f13aca84fe12cd85677574a1f513f3d86c8365ec0519cb6f3e038fd
FIXSHORT=$P002/p005-run/s510/fixtures/greedy-a.txt
FIXSHORT_SHA_EXPECT=57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626
CEDIR=$S706/census
TL=$S706/timeline.txt
MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
PORT=18099
CTX=262144
UB=2048
BUILD_MODE='JIT (owner-confirmed 2026-12-16; GGML_SYCL_DEVICE_ARCH unset)'

s706_setvars(){ set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true; }

# production env 8 vars (premise-sheet v1 正本) -- identical to S7-02 W1 (matched baseline).
s706_env8(){
  export GGML_SYCL_SPARSE_FA=1
  export GGML_SYCL_FA_DPAS_SG8=1
  export GGML_SYCL_SPARSE_FA_PREFILL=32
  export GGML_SYCL_FA_ONEDNN=0
  export GGML_SYCL_DPAS_GEMM=0
  export LLAMA_SERVER_SLOTS_DEBUG=1
  export LLAMA_DFLASH_DEV=0
  export ZES_ENABLE_SYSMAN=1
}

# run table (owner ruling 2026-12-18: W3 = short {base,K2..K6} + 40k {base,K2,K3}; K1 excluded).
# sets globals: TOK (P007_ABLATE token, empty for base), MASK (expected abl_mask), FIXTURE, NPRED
s706_runspec(){
  TOK=; MASK=0
  case "$1" in
    short_base)         FIXTURE=$FIXSHORT; NPRED=64 ;;
    short_K2_fa)        TOK=fa;        MASK=32  FIXTURE=$FIXSHORT; NPRED=64 ;;
    short_K3_idx_topk)  TOK=idx_topk;  MASK=64  FIXTURE=$FIXSHORT; NPRED=64 ;;
    short_K4_gdn_conv)  TOK=gdn_conv;  MASK=128 FIXTURE=$FIXSHORT; NPRED=64 ;;
    short_K5_copy)      TOK=copy;      MASK=256 FIXTURE=$FIXSHORT; NPRED=64 ;;
    short_K6_small)     TOK=small;     MASK=512 FIXTURE=$FIXSHORT; NPRED=64 ;;
    k40_base)           FIXTURE=$FIX40; NPRED=32 ;;
    k40_K2_fa)          TOK=fa;       MASK=32 FIXTURE=$FIX40; NPRED=32 ;;
    k40_K3_idx_topk)    TOK=idx_topk; MASK=64 FIXTURE=$FIX40; NPRED=32 ;;
    *) bad "unknown run '$1' (not in owner W3 run table)" ;;
  esac
}

bad(){ echo "[S706][BAD] $*" >&2; exit 2; }
L(){ echo "[$(date -u +%FT%TZ)] [S706] $*"; }
tl(){ # timeline event (millisecond UTC): operator-visible silence is computed from this stream
  echo "$(date -u +%FT%T.%3NZ) $*" >> "$TL"; echo "[$(date -u +%FT%T.%3NZ)] TL $*";
}

guards(){ # read-only production protection (same procedure as S7-02/S6-04/S5-10/S4-05)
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

# start_server <SRV_LOG> ; census + P007_ABLATE env already exported by caller.
# returns 1 on load failure (caller classifies base=BAD vs ablation-arm=R3), never exits itself.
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
  while [ "$i" -lt 360 ]; do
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

conditions(){ # conditions <runname> <fixture_desc> <outdir> ; uses TOK/MASK globals (C5)
  local run=$1 fixd=$2 od=$3
  mkdir -p "$od"
  {
    echo "== measurement conditions (premise-sheet v1 hard gate 3 + S7-02 reuse + CodeReview carry C5) =="
    echo "run=$run date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "model=$MODEL"
    echo "drafter=$DRAFTER (variant=dflash, verify arm for every W3 run)"
    echo "bin=$BIN"
    echo "bin_identity=$("$BIN" --version 2>&1 | head -1) libllama.so=sha256:$LIBLLAMA_SHA_EXPECT"
    echo "build_mode=$BUILD_MODE"
    echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $UB -c $CTX"
    echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192 (-mg 0 omitted = default 0, same interpretation as packet-004 ARM_NOTES)"
    echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99)"
    echo "env=GGML_SYCL_SPARSE_FA=$GGML_SYCL_SPARSE_FA GGML_SYCL_FA_DPAS_SG8=$GGML_SYCL_FA_DPAS_SG8 GGML_SYCL_SPARSE_FA_PREFILL=$GGML_SYCL_SPARSE_FA_PREFILL GGML_SYCL_FA_ONEDNN=$GGML_SYCL_FA_ONEDNN GGML_SYCL_DPAS_GEMM=$GGML_SYCL_DPAS_GEMM LLAMA_SERVER_SLOTS_DEBUG=$LLAMA_SERVER_SLOTS_DEBUG LLAMA_DFLASH_DEV=$LLAMA_DFLASH_DEV ZES_ENABLE_SYSMAN=$ZES_ENABLE_SYSMAN"
    echo "P007_ABLATE=${TOK:-(unset)}  # C5 real value as exported to the server process (base arm: never set)"
    echo "expected_abl_mask=$MASK expected_abl_skip_class=${TOK:-none} # C1 arm identity"
    echo "census=ON: GGML_SYCL_GRAPH_CENSUS=$CTSV (non-empty value; wall=entry+wait per banner; 59-col TSV with abl_* tail)"
    echo "GGML_SYCL_ENABLE_GRAPH=${GGML_SYCL_ENABLE_GRAPH:-unset->default0 (source ggml-sycl.cpp int g_ggml_sycl_enable_graph = 0; env read)}"
    echo "verbosity=-lv 4 (same as S7-02 W1 declared deviation: per-token timing visibility)"
    echo "output_validity=$([ -z "$TOK" ] && echo 'normal (ablation OFF on this arm)' || echo 'INVALID BY DESIGN (ablation ON; MEASUREMENT ONLY - NEVER MERGE)')"
    echo "fixture=$fixd"
    echo "dev_phys_map_note=TSV dev_phys rows are authoritative; sycl-ls level_zero:0=B60/level_zero:1=A770 and lspci 10:00.0 B60 / 06:00.0 A770 measured in phase0"
  } > "$od/conditions.txt"
  L "conditions -> $od/conditions.txt"
}

# C1 firing-signature check itself is inlined in s706_run.sh (single place, writes
# $OD/firing_signature.txt and maps problems to exit codes: 3 = NON-FIRING halt).
