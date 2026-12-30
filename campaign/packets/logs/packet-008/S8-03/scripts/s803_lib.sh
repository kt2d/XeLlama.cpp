#!/bin/bash
# S8-03 common library (packet-008 GPU window W1: p008-probe firing + read-width measurement).
# Arc host, bash-only (login shell is dash -> ALWAYS `bash script.sh`).
# Derived from S7-02 s702_lib.sh (proven: ab407e285) with:
#   - BIN -> p008-probe build (wt-p008probe/p008probe/bin, build 12989 @ 9d4a7a986,
#     libllama f92408ee..c8910ff1, libggml-sycl b3661657..6174d6cb, llama-server 6880b78f..e402260)
#   - per-arm probe env (GGML_SYCL_FA_PROBE): 1=measured arms, 2=verification short run, unset=OFF
#   - CR carry C5: conditions.txt records ACTUAL value/unset of GGML_SYCL_FA_PROBE,
#     GGML_SYCL_GRAPH_CENSUS, GGML_SYCL_MKL_FA_DEBUG (plus env8 with source-default note)
#   - CR carry C1/C4: in-run gate helper s803_c1_gate.sh stops the batch on anomaly signatures
# Production protection: guards() is read-only; never starts/stops llama-server.service.

P002=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P002/repo
BINDIR=$P002/wt-p008probe/p008probe/bin
BIN=$BINDIR/llama-server
SERVER_SHA_EXPECT=6880b78fe8a72c70a77ee961623562b2f96832001b73e5886fa133e38e402260
LIBLLAMA_SHA_EXPECT=f92408eef76f9441b2c1f35439b77856471bd6a69d54bd223193c28ec8910ff1
LIBSYCL_SHA_EXPECT=b36616573959790b3b333c9c4e3a77bab1c091bfe98af2ba33798c2b6174d6cb
VERSION_EXPECT_BUILD=12989
VERSION_EXPECT_COMMIT=9d4a7a986
P008_PROBE_REF=9d4a7a986a5dcfbc334a77ac1388774228f931f0
CENSUS2_REF=54dfcb425089ee7ff5104aa758c6c2d5db0596d3
L0TOOL=$P002/p004-run/run/tools/l0_vram.py
ASK=$S803DIR/tools/ask.py
ASK_SHA_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
FIX40=$P002/p006-run/s604/fixtures/s604-40k.txt
FIX40_SHA_EXPECT=136579bd7f13aca84fe12cd85677574a1f513f3d86c8365ec0519cb6f3e038fd
FIXSHORT=$P002/p005-run/s510/fixtures/greedy-a.txt
FIXSHORT_SHA_EXPECT=57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626
CEDIR=$S803DIR/census
TL=$S803DIR/timeline.txt
MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
PORT=18099
CTX=262144
UB=2048
BUILD_MODE='JIT (owner-confirmed 2026-12-16; GGML_SYCL_DEVICE_ARCH unset)'
# S7 genealogy base greedy content sha (packet-007 S7-02 requests.jsonl, seed 1234, same fixtures/npred):
SHA_BASE_SHORT=ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630
SHA_BASE_K40=d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8

bad(){ echo "[S803][BAD] $*" >&2; exit 2; }
L(){ echo "[$(date -u +%FT%TZ)] [S803] $*"; }
tl(){ # timeline event (millisecond UTC): operator-visible silence is computed from this stream
  echo "$(date -u +%FT%T.%3NZ) $*" >> "$TL"; echo "[$(date -u +%FT%T.%3NZ)] TL $*";
}

s803_setvars(){ set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true; export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$BINDIR"; }

# production env 8 vars (premise-sheet v1 正本; S8-01 fa_dispatch §1.0 correction: source DEFAULT of
# GGML_SYCL_SPARSE_FA is 0 -- firing depends on this explicit =1. CR carry C5 hazard.)
s803_env8(){
  export GGML_SYCL_SPARSE_FA=1
  export GGML_SYCL_FA_DPAS_SG8=1
  export GGML_SYCL_SPARSE_FA_PREFILL=32
  export GGML_SYCL_FA_ONEDNN=0
  export GGML_SYCL_DPAS_GEMM=0
  export LLAMA_SERVER_SLOTS_DEBUG=1
  export LLAMA_DFLASH_DEV=0
  export ZES_ENABLE_SYSMAN=1
}

guards(){ # read-only production protection (same procedure as S6-04/S7-02/S7-03)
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

bin_check(){ # bin identity: --version (build+commit strings) + sha256 of 3 artifacts (standing practice)
  local gotll gotsv getsy ver
  gotll=$(sha256sum "$BINDIR/libllama.so.1.1.0" | cut -d' ' -f1)
  [ "$gotll" = "$LIBLLAMA_SHA_EXPECT" ] || bad "bin drift libllama.so: $gotll"
  gotsv=$(sha256sum "$BIN" | cut -d' ' -f1)
  [ "$gotsv" = "$SERVER_SHA_EXPECT" ] || bad "bin drift llama-server: $gotsv"
  getsy=$(sha256sum "$BINDIR/libggml-sycl.so.1.1.1" | cut -d' ' -f1)
  [ "$getsy" = "$LIBSYCL_SHA_EXPECT" ] || bad "bin drift libggml-sycl: $getsy"
  ver=$( (cd /home/opencode && "$BIN" --version 2>&1) | tr '\n' '|' | cut -c1-200 )
  case "$ver" in
    *"build $VERSION_EXPECT_BUILD"*) : ;;
    *) bad "bin drift: --version lacks build $VERSION_EXPECT_BUILD: $ver" ;;
  esac
  case "$ver" in
    *"$VERSION_EXPECT_COMMIT"*) : ;;
    *) bad "bin drift: --version lacks commit $VERSION_EXPECT_COMMIT: $ver" ;;
  esac
  L "bin re-check MATCH: p008-probe libllama=$gotll server=$gotsv sycl=$getsy | $ver"
}

fixture_check(){ # fixture_check <path> <expected sha>
  local got
  [ -f "$1" ] || bad "fixture missing: $1"
  got=$(sha256sum "$1" | cut -d' ' -f1)
  [ "$got" = "$2" ] || bad "fixture drift $1: $got != $2"
  echo "$got"
}

# start_server <variant: dflash|nospec> <SRV_LOG> ; instrument env already exported by caller.
# argv byte-copy of S7-02 (production shape + '-lv 4' declared deviation); cwd=/home/opencode.
start_server(){
  local variant=$1 log=$2
  SRV_PID=""
  mkdir -p "$(dirname "$log")"
  if [ "$variant" = dflash ]; then
    # S7-02 byte-copy launch form (NO subshell: SRV_PID must BE the server process)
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

conditions(){ # conditions <runname> <variant> <probe_desc> <census_desc> <fixture_desc> <outdir>
  local run=$1 variant=$2 pdesc=$3 cens=$4 fixd=$5 od=$6
  mkdir -p "$od"
  {
    echo "== measurement conditions (premise-sheet v1 + S8-01 fa_dispatch + S7-02 reuse) =="
    echo "run=$run date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "model=$MODEL"
    echo "drafter=$DRAFTER (variant=$variant)"
    echo "bin=$BIN"
    echo "bin_identity=$( (cd /home/opencode && "$BIN" --version 2>&1) | tr '\n' '|') libllama.so=sha256:$LIBLLAMA_SHA_EXPECT libggml-sycl.so=sha256:$LIBSYCL_SHA_EXPECT llama-server=sha256:$SERVER_SHA_EXPECT"
    echo "build_mode=$BUILD_MODE"
    echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $UB -c $CTX"
    echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192 (-mg 0 omitted = default 0, same interpretation as packet-004 ARM_NOTES)"
    if [ "$variant" = dflash ]; then
      echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99)"
    else
      echo "dflash=NONE (normal decode arm)"
    fi
    echo "env=GGML_SYCL_SPARSE_FA=${GGML_SYCL_SPARSE_FA:-unset} GGML_SYCL_FA_DPAS_SG8=${GGML_SYCL_FA_DPAS_SG8:-unset} GGML_SYCL_SPARSE_FA_PREFILL=${GGML_SYCL_SPARSE_FA_PREFILL:-unset} GGML_SYCL_FA_ONEDNN=${GGML_SYCL_FA_ONEDNN:-unset} GGML_SYCL_DPAS_GEMM=${GGML_SYCL_DPAS_GEMM:-unset} LLAMA_SERVER_SLOTS_DEBUG=${LLAMA_SERVER_SLOTS_DEBUG:-unset} LLAMA_DFLASH_DEV=${LLAMA_DFLASH_DEV:-unset} ZES_ENABLE_SYSMAN=${ZES_ENABLE_SYSMAN:-unset}"
    echo "env8_note=source DEFAULT GGML_SYCL_SPARSE_FA=0 (ggml-sycl.cpp:517); firing depends on this explicit =1 (CR carry C5, S8-01 correction)"
    echo "fa_probe=ACTUAL GGML_SYCL_FA_PROBE=${GGML_SYCL_FA_PROBE:-unset} [$pdesc]"
    echo "census=ACTUAL GGML_SYCL_GRAPH_CENSUS=${GGML_SYCL_GRAPH_CENSUS:-unset} [$cens]"
    echo "mkl_fa_debug=ACTUAL GGML_SYCL_MKL_FA_DEBUG=${GGML_SYCL_MKL_FA_DEBUG:-unset} (cross-check arm only; C5 cap 1 arm)"
    echo "GGML_SYCL_ENABLE_GRAPH=${GGML_SYCL_ENABLE_GRAPH:-unset->default0 (source ggml-sycl.cpp int g_ggml_sycl_enable_graph = 0; env read)}"
    echo "verbosity=-lv 4 (same declared deviation as S7-02/S7-03: per-token timing visibility)"
    echo "fixture=$fixd"
    echo "dev_phys_map_note=TSV dev_phys rows are authoritative; sycl-ls level_zero:0=B60/level_zero:1=A770 and lspci 10:00.0 B60 / 06:00.0 A770 measured in phase0 log"
  } > "$od/conditions.txt"
  L "conditions -> $od/conditions.txt"
}

# start_monitor <outdir> <hardcap_s> <stall_s> [tsv]  (30 s samples; harness caps protect the window:
# census TSV mtime stall > stall_s OR elapsed > hardcap_s -> kill server, HARNESS-CAP event, batch aborts)
start_monitor(){
  local od=$1 hard=$2 stall=$3 tsv=${4:-}
  local mon="$od/monitor.txt"
  (
    local mstart=$SECONDS
    while :; do
      if ! kill -0 "${SRV_PID:-0}" 2>/dev/null; then break; fi
      el=$((SECONDS - mstart))
      rows=""; last=0
      if [ -n "$tsv" ] && [ -f "$tsv" ]; then
        rows=$(wc -l < "$tsv")
        last=$(( $(date +%s) - $(stat -c %Y "$tsv") ))
      fi
      echo "$(date -u +%FT%T.%3NZ) up el=${el}s tsv_rows=${rows:-na} tsv_age_s=${last} free_mb=$(free -m | awk 'NR==2{print $7}')" >> "$mon"
      if [ -n "$tsv" ] && [ "$last" -gt "$stall" ]; then
        echo "$(date -u +%FT%T.%3NZ) HARNESS-CAP tsv-stall ${last}s > ${stall}s; killing server pid=$SRV_PID" >> "$mon"
        tl "$CURRENT_RUN HARNESS_CAP tsv_stall=${last}s"
        kill "$SRV_PID" 2>/dev/null
        break
      fi
      if [ "$el" -gt "$hard" ]; then
        echo "$(date -u +%FT%T.%3NZ) HARNESS-CAP hard ${el}s > ${hard}s; killing server pid=$SRV_PID" >> "$mon"
        tl "$CURRENT_RUN HARNESS_CAP hard=${el}s"
        kill "$SRV_PID" 2>/dev/null
        break
      fi
      sleep 30
    done
  ) &
  MON_PID=$!
}
stop_monitor(){ [ -n "${MON_PID:-}" ] && kill "$MON_PID" 2>/dev/null; MON_PID=""; }
