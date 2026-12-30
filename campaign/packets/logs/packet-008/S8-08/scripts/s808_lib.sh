#!/bin/bash
# S8-08 common library (packet-008 GPU window W3: correctness 3 points + 40k speed gate).
# Arc host, bash-only (login shell is dash -> ALWAYS `bash script.sh`).
# Derived from s804_lib.sh (proven W2) with:
#   - bin = p008-fa-meas build 12990@d29ab46d5 (probe@9d4a7a986 + S8-07 gate cherry-pick).
#     MEASUREMENT ONLY (probe lineage marker). Identity expectations are the MEAS build's OWN
#     shas (CR-S807 carry-4 lesson: never reuse p008-fa 13008/probe 12989 shas here), and
#     libllama-common is checked too (carry-4 append lesson).
#   - greedy lineage: k40 = S8-03 d17ff43c.., short = S7-02 ae691a.. (seed 1234).
#   - HARD sha check on: k40_base (D6 chain: QMAX-unset must equal S7 genealogy -> deviation
#     = stop-report), short arms (structurally OFF -> must equal). SOFT (verdict recorded, batch
#     proceeds to the README-sec.5-1 base-replay control) on: k40_gate, warm (gate env rides).
#   - JIT model CHANGED vs W2 (CR carry 2): the gate's sparse_fa_union_rows is a first ride ->
#     the head warm run (gate ON) ABSORBS the declared +1 entry; steady state is recorded from
#     the warm arm and every LATER arm must be invariant at that steady value (drift = STOP).
#   - needle fixtures (S-05 exact geometry, shas pinned) + ask.py NEEDLE_CODE path.
# Production protection: guards() is read-only; never starts/stops llama-server.service.

P002=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P002/repo
BINDIR=$P002/wt-p008fameas/p008fa/bin
BIN=$BINDIR/llama-server
SERVER_SHA_EXPECT=f4bb1f5e62a34ef1296818060ec94835738c255b987d6b44e963685348b32784
LIBLLAMA_SHA_EXPECT=a7236fb8a5c8c35e90d9c6b78807507a9fc348e96b7c744f2766a509e782572a
LIBSYCL_SHA_EXPECT=303b4e04c28d09d9ea84de165c2ef3473fb308d23cb32fe4fa7f014ec6fa6edc
LIBCOMMON_SHA_EXPECT=e555d8b3602a8dfcadf8100117df9c22ed55bfc620d6fc2f2c9b62aa8ffa5dfa
VERSION_EXPECT_BUILD=12990
VERSION_EXPECT_COMMIT=d29ab46d5
MEAS_BRANCH=p008-fa-meas
MEAS_TIP=d29ab46d5f72546c16ba4ea5a015961713e28783
MEAS_PARENT=9d4a7a986a5dcfbc334a77ac1388774228f931f0   # probe lineage @ 9d4a7a986
L0TOOL=$P002/p004-run/run/tools/l0_vram.py
ASK=$P002/p006-run/s604/tools/ask.py
ASK_SHA_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
FIX40=$P002/p006-run/s604/fixtures/s604-40k.txt
FIX40_SHA_EXPECT=136579bd7f13aca84fe12cd85677574a1f513f3d86c8365ec0519cb6f3e038fd
FIXSHORT=$P002/p005-run/s510/fixtures/greedy-a.txt
FIXSHORT_SHA_EXPECT=57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626
NEEDLE_DIR=$P002/wt-p008probe/campaign/packets/logs/packet-002/S-05-run/run/fixtures
NEEDLE_CODE=KX-7391-QZ
NEEDLE_EARLY_LONG_SHA=d17d1d08604d79dcfdd496f1b2feba7e077f2cfe1a758ee2c260d2a4fb9103f7
NEEDLE_EARLY_SHORT_SHA=1ac318359c078788eb4816a3b1f14de893a1fa22cefb6c22b5f44df2cceaff59
NEEDLE_LATE_LONG_SHA=584deed6772efd1ee1e2fa0e7dec6f5ea84d0931b6fe038ce680aebef54bee05
CEDIR=$S808DIR/census
TL=$S808DIR/timeline.txt
MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
PORT=18099
CTX=262144
UB=2048
BUILD_MODE='JIT (owner-confirmed 2026-12-16; GGML_SYCL_DEVICE_ARCH unset)'
# S7/S8 genealogy base greedy content shas (seed 1234; source: requests.jsonl of the lineage runs):
#   k40  : S8-03 w1_k40_* (all arms identical; packet-007 S7-02 k40_* lineage), comp npred 32
#   short: packet-007 S7-02 short_* runs, npred 64
SHA_BASE_K40=d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8
SHA_BASE_SHORT=ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630
# NEO JIT cache: pre-window canon 398 files / 731,680 kB (W1+W2 invariant). The gate adds ONE
# first-ride entry (sparse_fa_union_rows) absorbed by the head warm run; steady = recorded there.
NEOCACHE=$HOME/.cache/neo_compiler_cache
EXPECT_JIT_FILES=398
EXPECT_JIT_KB=731680
JIT_STEADY=$S808DIR/jit_steady.txt

bad(){ echo "[S808][BAD] $*" >&2; exit 2; }
L(){ echo "[$(date -u +%FT%TZ)] [S808] $*"; }
tl(){ # timeline event (millisecond UTC): operator-visible silence is computed from this stream
  echo "$(date -u +%FT%T.%3NZ) $*" >> "$TL"; echo "[$(date -u +%FT%T.%3NZ)] TL $*";
}

s808_setvars(){ set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true; export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$BINDIR"; }

# production env 8 vars (premise-sheet v1 正本; C5 lesson: source DEFAULT GGML_SYCL_SPARSE_FA=0).
s808_env8(){
  export GGML_SYCL_SPARSE_FA=1
  export GGML_SYCL_FA_DPAS_SG8=1
  export GGML_SYCL_SPARSE_FA_PREFILL=32
  export GGML_SYCL_FA_ONEDNN=0
  export GGML_SYCL_DPAS_GEMM=0
  export LLAMA_SERVER_SLOTS_DEBUG=1
  export LLAMA_DFLASH_DEV=0
  export ZES_ENABLE_SYSMAN=1
}

guards(){ # read-only production protection (identical procedure as S6-04/S7-02/S7-03/S8-03/S8-04)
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

bin_check(){ # meas-build OWN identity: --version (build+commit) + sha256 of 4 artifacts (carry-4: +libllama-common)
  local gotll gotsv getsy gotcm ver
  gotll=$(sha256sum "$BINDIR/libllama.so.1.1.0" | cut -d ' ' -f1)
  [ "$gotll" = "$LIBLLAMA_SHA_EXPECT" ] || bad "bin drift libllama.so: $gotll"
  gotsv=$(sha256sum "$BIN" | cut -d ' ' -f1)
  [ "$gotsv" = "$SERVER_SHA_EXPECT" ] || bad "bin drift llama-server: $gotsv"
  getsy=$(sha256sum "$BINDIR/libggml-sycl.so.1.1.1" | cut -d ' ' -f1)
  [ "$getsy" = "$LIBSYCL_SHA_EXPECT" ] || bad "bin drift libggml-sycl: $getsy"
  gotcm=$(sha256sum "$BINDIR/libllama-common.so.1.1.0" | cut -d ' ' -f1)
  [ "$gotcm" = "$LIBCOMMON_SHA_EXPECT" ] || bad "bin drift libllama-common: $gotcm"
  ver=$( (cd /home/opencode && "$BIN" --version 2>&1) | tr '\n' '|' | cut -c1-200 )
  case "$ver" in
    *"build $VERSION_EXPECT_BUILD"*) : ;;
    *) bad "bin drift: --version lacks build $VERSION_EXPECT_BUILD: $ver" ;;
  esac
  case "$ver" in
    *"$VERSION_EXPECT_COMMIT"*) : ;;
    *) bad "bin drift: --version lacks commit $VERSION_EXPECT_COMMIT: $ver" ;;
  esac
  L "bin re-check MATCH: p008-fa-meas libllama=$gotll server=$gotsv sycl=$getsy common=$gotcm | $ver"
}

fixture_check(){ # fixture_check <path> <expected sha>
  local got
  [ -f "$1" ] || bad "fixture missing: $1"
  got=$(sha256sum "$1" | cut -d ' ' -f1)
  [ "$got" = "$2" ] || bad "fixture drift $1: $got != $2"
  echo "$got"
}

# ---- JIT model (CR carry 2): warm absorbs the declared +1 entry; later arms = strict steady ----
vram(){ python3 "$L0TOOL" 2>&1 | tail -1; }
pcache_kb(){ free -k | awk 'NR==2{print $6}'; }
neo_snap(){
  local n d
  n=$(find "$NEOCACHE" -type f 2>/dev/null | wc -l)
  d=$(du -sk "$NEOCACHE" 2>/dev/null | cut -f1)
  echo "neo_cache_files=$n neo_cache_kb=$d at=$(date -u +%FT%TZ)"
}
neo_counts(){ neo_snap | awk '{print $1" "$2}' | sed 's/neo_cache_//g;s/=//g'; } # "files=N kb=M"
jit_check(){ # jit_check <OD> <before|after> <warm|steady>
  local od=$1 mode=$2 kind=$3 snap n d
  snap=$(neo_snap)
  echo "$snap" > "$od/jit_$mode.txt"
  n=$(echo "$snap" | awk '{print $1}' | cut -d= -f2)
  d=$(echo "$snap" | awk '{print $2}' | cut -d= -f2)
  L "jit[$mode][$kind]: $snap"
  if [ "$kind" = warm ]; then
    if [ "$mode" = before ]; then
      # tolerance for a re-run of the warm arm after an absorbed attempt: steady file (if any)
      local want_warm="neo_cache_files=$EXPECT_JIT_FILES neo_cache_kb=$EXPECT_JIT_KB "
      [ -f "$JIT_STEADY" ] && want_warm="neo_cache_files=$(sed -n 's/.*files=\([0-9]*\).*/\1/p' "$JIT_STEADY") neo_cache_kb=$(sed -n 's/.*kb=\([0-9]*\).*/\1/p' "$JIT_STEADY") "
      case "$snap" in
        "$want_warm"*) : ;;
        *) tl "$CURRENT_RUN JIT_WARM_BEFORE_UNEXPECTED [$snap]"; \
           bad "warm arm JIT before != canon/steady (cache polluted before W3? STOP) [$snap]";;
      esac
      return 0
    fi
    # after (warm): +1 (sparse_fa_union_rows first ride) EXPECTED; any positive delta = absorbed.
    if [ "$n" -lt "$EXPECT_JIT_FILES" ]; then
      tl "$CURRENT_RUN JIT_ANOMALY warm_after_less [$snap]"; bad "JIT after warm < canon (impossible) [$snap]"
    fi
    if [ "$n" -eq "$EXPECT_JIT_FILES" ]; then
      tl "$CURRENT_RUN JIT_WARM_NO_DELTA [$snap] (declared +1 not seen: union kernel already cached?)"
    else
      tl "$CURRENT_RUN JIT_WARM_DELTA +$((n - EXPECT_JIT_FILES)) [$snap] (absorbed by design; later arms strict)"
    fi
    echo "files=$n kb=$d set_by=$CURRENT_RUN" > "$JIT_STEADY"
    L "JIT steady recorded: $(cat "$JIT_STEADY")"
    return 0
  fi
  # kind=steady: before AND after must equal the warm-recorded steady state (drift = new compile = STOP)
  [ -f "$JIT_STEADY" ] || bad "JIT steady file missing (warm arm must run first): $JIT_STEADY"
  local sf sk want got
  sf=$(sed -n 's/.*files=\([0-9]*\).*/\1/p' "$JIT_STEADY")
  sk=$(sed -n 's/.*kb=\([0-9]*\).*/\1/p' "$JIT_STEADY")
  want="neo_cache_files=$sf neo_cache_kb=$sk"
  got="neo_cache_files=$n neo_cache_kb=$d"
  [ "$got" = "$want" ] || { tl "$CURRENT_RUN JIT_DRIFT mode=$mode [$got] steady=[$want]"; \
    bad "post-warm JIT DRIFT (unexpected new kernel compilation after warm absorbs): [$got] != steady [$want]"; }
}

# start_server <variant: dflash|nospec> <SRV_LOG> ; instrument env already exported by caller.
# argv byte-copy of S7-02/S8-03/S8-04 (production shape + '-lv 4' declared deviation); cwd=/home/opencode.
start_server(){
  local variant=$1 log=$2
  SRV_PID=""
  mkdir -p "$(dirname "$log")"
  if [ "$variant" = dflash ]; then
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

conditions(){ # conditions <runname> <variant> <qmax_desc> <probe_desc> <census_desc> <fixture_desc> <outdir>
  local run=$1 variant=$2 qdesc=$3 pdesc=$4 cens=$5 fixd=$6 od=$7
  mkdir -p "$od"
  {
    echo "== measurement conditions (premise-sheet v1 + S8-07 gate + S7/S8 lineage) =="
    echo "run=$run date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "model=$MODEL"
    echo "drafter=$DRAFTER (variant=$variant)"
    echo "bin=$BIN"
    echo "bin_identity=$( (cd /home/opencode && "$BIN" --version 2>&1) | tr '\n' '|') libllama.so=sha256:$LIBLLAMA_SHA_EXPECT libggml-sycl.so=sha256:$LIBSYCL_SHA_EXPECT libllama-common.so=sha256:$LIBCOMMON_SHA_EXPECT llama-server=sha256:$SERVER_SHA_EXPECT"
    echo "build_mode=$BUILD_MODE"
    echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $UB -c $CTX"
    echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192 (-mg 0 omitted = default 0, same interpretation as packet-004 ARM_NOTES)"
    if [ "$variant" = dflash ]; then
      echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99)"
    else
      echo "dflash=NONE (normal decode arm)"
    fi
    echo "env=GGML_SYCL_SPARSE_FA=${GGML_SYCL_SPARSE_FA:-unset} GGML_SYCL_FA_DPAS_SG8=${GGML_SYCL_FA_DPAS_SG8:-unset} GGML_SYCL_SPARSE_FA_PREFILL=${GGML_SYCL_SPARSE_FA_PREFILL:-unset} GGML_SYCL_FA_ONEDNN=${GGML_SYCL_FA_ONEDNN:-unset} GGML_SYCL_DPAS_GEMM=${GGML_SYCL_DPAS_GEMM:-unset} LLAMA_SERVER_SLOTS_DEBUG=${LLAMA_SERVER_SLOTS_DEBUG:-unset} LLAMA_DFLASH_DEV=${LLAMA_DFLASH_DEV:-unset} ZES_ENABLE_SYSMAN=${ZES_ENABLE_SYSMAN:-unset}"
    echo "env8_note=source DEFAULT GGML_SYCL_SPARSE_FA=0 (ggml-sycl.cpp); firing depends on this explicit =1 (CR carry C5)"
    echo "sparse_fa_qmax=ACTUAL GGML_SYCL_SPARSE_FA_QMAX=${GGML_SYCL_SPARSE_FA_QMAX:-unset} [$qdesc] (server dump line recorded post-launch in qmax_dump.txt, C5 lesson)"
    echo "sparse_fa_debug=ACTUAL GGML_SYCL_SPARSE_FA_DEBUG=${GGML_SYCL_SPARSE_FA_DEBUG:-unset}"
    echo "fa_probe=ACTUAL GGML_SYCL_FA_PROBE=${GGML_SYCL_FA_PROBE:-unset} [$pdesc]"
    echo "census=ACTUAL GGML_SYCL_GRAPH_CENSUS=${GGML_SYCL_GRAPH_CENSUS:-unset} [$cens]"
    echo "GGML_SYCL_ENABLE_GRAPH=${GGML_SYCL_ENABLE_GRAPH:-unset->default0}"
    echo "verbosity=-lv 4 (same declared deviation as S7-02/S7-03/S8-03/S8-04)"
    echo "fixture=$fixd"
  } > "$od/conditions.txt"
  L "conditions -> $od/conditions.txt"
}

# Effective-env evidence (CR carry 4 intent, mechanism corrected): llama-server NEVER prints the
# GGML_LOG_INFO env-dump block (verified: S7-02/S7-03/S8-03/S8-04 server logs all contain zero
# dump lines; only the smoke tool's direct registry init prints it). So we re-run backend init
# with the SAME libs under the FULL arm env (minus GGML_SYCL_GRAPH_CENSUS: the probe is
# census-gated and must NOT touch the TSV path) BEFORE the server launches. The dump prints the
# EFFECTIVE parsed values (QMAX incl.) from the identical libggml-sycl the server process uses;
# rc!=0 here = fail-CLOSED config corruption (never reach the measured request).
qmax_dump_evidence(){ # qmax_dump_evidence <OD>
  local od=$1 out rc
  [ -x "$P002/xfer-s808/s808_smoke" ] || bad "smoke tool missing: $P002/xfer-s808/s808_smoke"
  out=$( cd /home/opencode && env -u GGML_SYCL_GRAPH_CENSUS "$P002/xfer-s808/s808_smoke" 2>&1 ); rc=$?
  {
    echo "# effective-env dump via xfer-s808/s808_smoke (identical libggml-sycl as the server;"
    echo "#   full arm env except GGML_SYCL_GRAPH_CENSUS, probe census-gated -> inert); rc=$rc"
    echo "$out"
  } > "$od/qmax_dump.txt"
  grep -E 'GGML_SYCL_SPARSE_FA|GGML_SYCL_FA_DPAS_SG8|GGML_SYCL_FA_ONEDNN:|GGML_SYCL_DPAS_GEMM|SMOKE_OK' "$od/qmax_dump.txt" | sed 's/^/[S808] dump| /'
  [ "$rc" = 0 ] || bad "$CURRENT_RUN: effective-env smoke rc=$rc (fail-CLOSED; config corrupted arm)"
  echo "$out" | grep -q SMOKE_OK || bad "$CURRENT_RUN: effective-env smoke lacks SMOKE_OK"
}

# start_monitor <outdir> <hardcap_s> <stall_s> [tsv]  (same harness caps pattern as S8-03/S8-04)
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

# greedy content sha evidence. MODE=hard -> mismatch is fatal (base/D6-chain/structural-OFF arms).
# MODE=soft -> verdict recorded, exit 0 always (gate arm: README sec.5-1 base-replay control decides).
greedy_check(){ # greedy_check <run> <OD> <base_sha> <base_src> <hard|soft>
  local run=$1 od=$2 base=$3 src=$4 mode=$5 predsha verdict
  predsha=$(python3 -c "import json; print(json.loads(open('$od/requests.jsonl').read().splitlines()[-1])['content_sha256'])" 2>/dev/null || echo ERR)
  if [ "$predsha" = "$base" ]; then verdict=MATCH; else verdict=MISMATCH; fi
  {
    echo "purpose=greedy content sha lineage (D5-2 exact-match discipline; CR carry 1; mode=$mode)"
    echo "content_sha256=$predsha"
    echo "genealogy_base_expect=$base (source: $src)"
    echo "GREEDY_MODE: $mode"
    echo "GREEDY_VERDICT: $verdict"
  } > "$od/greedy_sha_evidence.txt"
  L "greedy sha $verdict ($run mode=$mode)"
  if [ "$mode" = hard ]; then
    [ "$verdict" = MATCH ] || { tl "$run GREEDY_MISMATCH_HARD"; bad "$run: greedy content sha != genealogy base (hard, mode=$mode) -- see $od/greedy_sha_evidence.txt"; }
  else
    [ "$verdict" = MATCH ] || tl "$run GREEDY_MISMATCH_SOFT (base-replay control decides; README sec.5-1)"
  fi
}

# [FA-SPARSE] debug evidence (DEBUG arms): OVERFLOW count 0 + q coverage + (n_kv,h_cnt) sequences.
debug_evidence(){ # debug_evidence <run> <OD> <SRV_LOG>
  local run=$1 od=$2 log=$3
  grep -E '\[FA-SPARSE' "$log" > "$od/debug_fa_sparse_lines.txt" 2>/dev/null || true
  grep -E '^\[FA-SPARSE\] ' "$od/debug_fa_sparse_lines.txt" > "$od/debug_decode_lines.txt" 2>/dev/null || true
  local n tot ovf
  n=$(wc -l < "$od/debug_decode_lines.txt")
  tot=$n
  ovf=$(grep -c 'OVERFLOW' "$od/debug_fa_sparse_lines.txt" 2>/dev/null || true); ovf=${ovf:-0}
  {
    echo "debug_lines_FA_SPARSE_decode=$tot ([FA-SPARSE] only; PF lines below)"
    grep -c '\[FA-SPARSE-PF\]' "$od/debug_fa_sparse_lines.txt" 2>/dev/null | sed 's/^/debug_lines_FA_SPARSE_PF=/' || echo "debug_lines_FA_SPARSE_PF=0"
    echo "OVERFLOW_markers=$ovf (expect 0; CR-S807-03: only runtime mechanical guard h_cnt>n_kv_g; decode+PF counted)"
    echo "-- per-q stats on decode lines (q= ride row count; q=2..4 = new gate rides; h_cnt = true selected/gathered count):"
    awk '{ q=""; ng=""; hc="";
      for (i=1;i<=NF;i++) { a=$i;
        if (a ~ /^q=/) q=substr(a,3);
        else if (a ~ /^n_kv_g=/) ng=substr(a,8);
        else if (a ~ /^finite=/) hc=substr(a,8) }
      if (q=="") next;
      c[q]++;
      if (!(q in hmin) || hc+0<hmin[q]) hmin[q]=hc+0;
      if (!(q in hmax) || hc+0>hmax[q]) hmax[q]=hc+0;
      if (!(q in gmin) || ng+0<gmin[q]) gmin[q]=ng+0;
      if (!(q in gmax) || ng+0>gmax[q]) gmax[q]=ng+0 }
      END { for (q in c) printf "q=%s n=%d h_cnt=[%d..%d] n_kv_g=[%d..%d]\n", q, c[q], hmin[q], hmax[q], gmin[q], gmax[q] }' "$od/debug_decode_lines.txt" | sort -t= -k2 -n
    echo "-- q=1 (n_kv h_cnt) call sequence (for cross-arm selection-count comparison):"
    awk '{ q=""; nk=""; hc=""; for (i=1;i<=NF;i++) { if ($i ~ /^q=/) q=substr($i,3); if ($i ~ /^n_kv=[0-9]+/) nk=substr($i,6); if ($i ~ /^finite=/) hc=substr($i,8) } ; if (q=="1") print nk, hc }' "$od/debug_decode_lines.txt" > "$od/debug_q1_seq.txt"
    echo "q1_seq_lines=$(wc -l < "$od/debug_q1_seq.txt")"
  } > "$od/debug_evidence.txt"
  L "debug evidence: lines=$tot OVERFLOW=$ovf (details -> $od/debug_evidence.txt)"
  [ "$ovf" = 0 ] || { tl "$run OVERFLOW_NONZERO count=$ovf"; bad "$run: OVERFLOW marker on [FA-SPARSE] ($ovf) -- union cap violated, STOP (CR-S807-03)"; }
}
