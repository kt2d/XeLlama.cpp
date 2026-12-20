#!/bin/bash
# S9-05 common library (packet-009 GPU window W1: D2 chain-tie + K3-A microbench + K5-A split).
# Arc host, bash-only (login shell is dash -> ALWAYS `bash script.sh`).
# Derived from s808_lib.sh (proven W3) with:
#   - BIN = p009-probe build (wt-p009probe/p009probe/bin). Identity discriminator = OWN sha
#     5-point ONLY (S9-04C lesson: --version string 12990@d29ab46d5 equals p008-fa-meas = no
#     discriminating power). Expected shas = CR-confirmed carry (TASK-S9-04 errata L95-103).
#   - env9 = env8 + GGML_SYCL_SPARSE_FA_QMAX=4 (PREMISE-CORRECTION production premise).
#   - C7 (CR carry): NO export of any instrument/production measurement var. Every binary
#     launch is `env <VAR=... pairs> <bin>` per-command, and every launch additionally carries
#     -u P009_CPY_SPLIT -u P009_SKIP -u P007_ABLATE -u P007_MEAS_MODE unless that arm
#     intentionally sets the var (fail-CLOSED tripwires can then only fire deliberately).
#     census/sub paths are NEW per run (census opens append).
#   - C2 (CR carry): P009_SKIP is NOT loaded on ANY arm of this window (declared in every
#     conditions.txt; design §11-3 leading-round gate not mounted; substitute = harness kill
#     caps + sub-stream seq audit).
#   - Production protection unchanged: guards() is read-only; never starts/stops llama-server.
# Production disk-bin chain (C4): the live production bin lives under /home/kent (mode 750,
# ops account cannot read - re-measured at window head). The disk re-hash of c4319491... /
# fingerprint b13015-2badfc287 is therefore recorded as OWNER-REPORT GRADE (owner ruling B)
# + indirect unit evidence, and the MEASUREMENT-SIDE chain is mechanical: instrument 5-sha
# MATCH + base replay greedy sha == S7 genealogy (D2). This is disclosed, not silently skipped.

P002=/mnt/nvme/XeLlama.cpp/.packet002
BINDIR=$P002/wt-p009probe/p009probe/bin
BIN=$BINDIR/llama-server
SERVER_SHA_EXPECT=7950c0580911994e3f169435a085a73334bede55de566fd9b04496520872683b
LIBLLAMA_SHA_EXPECT=1dca57401f7fe82622c1362bb4f7b1d09b1480c612a9749a299d580b0d56a875
LIBCOMMON_SHA_EXPECT=6e0e9609b8cf5f531bd48b7465c30def09a78594664e76204211f266ee88dd6a
LIBGGML_SHA_EXPECT=4694aba65896bc91b9b86faedbb11bffb5edf71e7a230210aee2771a7db59350
LIBSYCL_SHA_EXPECT=3b28d033a12d70a874a52c1444144d03eb057f0c4057e491fdd44d3c476cac9b
PROD_SYCL_SHA_EXPECT=c4319491505889aa2b3e647d1c784ae621d051a276f920db79d0aaa17fbaf6ed
PROD_FINGERPRINT_EXPECT=b13015-2badfc287
VERSION_EXPECT_BUILD=12990
VERSION_EXPECT_COMMIT=d29ab46d5
L0TOOL=$P002/p004-run/run/tools/l0_vram.py
ASK=$P002/p007-run/s702/tools/ask.py
ASK_SHA_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
FIX40=$P002/p006-run/s604/fixtures/s604-40k.txt
FIX40_SHA_EXPECT=136579bd7f13aca84fe12cd85677574a1f513f3d86c8365ec0519cb6f3e038fd
FIXSHORT=$P002/p005-run/s510/fixtures/greedy-a.txt
FIXSHORT_SHA_EXPECT=57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626
SMOKE904=$P002/xfer-s904/s904_smoke   # effective-env dumper (same libggml-sycl as server)
S905DIR=$P002/p009-run/s905
CEDIR=$S905DIR/census
TL=$S905DIR/timeline.txt
MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
PORT=18099
CTX=262144
UB=2048
BUILD_MODE='JIT (owner-confirmed 2026-12-16; GGML_SYCL_DEVICE_ARCH unset)'
# D2 genealogy (S9-02 lineage_canon §2): QMAX4_CANON sha values = S7 lineage values.
SHA_BASE_SHORT=ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630
SHA_BASE_K40=d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8
NEOCACHE=$HOME/.cache/neo_compiler_cache
EXPECT_JIT_FILES=398
EXPECT_JIT_KB=731680

# C2 run-table declaration (one line, carried verbatim into every conditions.txt):
C2_DECL='P009_SKIP unused - design §11-3 leading-round gate not mounted (K3-B/K5-B not executed; substitute = harness kill + sub-stream seq audit)'

bad(){ echo "[S905][BAD] $*" >&2; exit 2; }
say(){ echo; echo "=== $* ==="; }
L(){ echo "[$(date -u +%FT%TZ)] [S905] $*"; }
tl(){ echo "$(date -u +%FT%T.%3NZ) $*" >> "$TL"; echo "[$(date -u +%FT%T.%3NZ)] TL $*"; }

s905_setvars(){ set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true; export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$BINDIR"; }

# env9 per-command fragments (never exported):
ENVP9=(
  GGML_SYCL_SPARSE_FA=1
  GGML_SYCL_SPARSE_FA_QMAX=4
  GGML_SYCL_FA_DPAS_SG8=1
  GGML_SYCL_SPARSE_FA_PREFILL=32
  GGML_SYCL_FA_ONEDNN=0
  GGML_SYCL_DPAS_GEMM=0
  LLAMA_SERVER_SLOTS_DEBUG=1
  LLAMA_DFLASH_DEV=0
  ZES_ENABLE_SYSMAN=1
)
# tripwire hygiene (C7): every launch unsets instrument vars not intentionally set
ENVU=(-u P009_CPY_SPLIT -u P009_SKIP -u P007_ABLATE -u P007_MEAS_MODE)

guards(){ # read-only production protection (D5 new-form: active = window on hold)
  local svc pcount fus l0 used
  svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
  [ "$svc" = active ] && bad "guards: llama-server.service ACTIVE -> window ON HOLD (report, do not touch)"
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

bin_check(){ # instrument 5-point sha (the ONLY discriminator, S9-04C) + --version corroboration
  local g
  g=$(sha256sum "$BIN" | cut -d' ' -f1); [ "$g" = "$SERVER_SHA_EXPECT" ] || bad "bin drift llama-server: $g"
  g=$(sha256sum "$BINDIR/libllama.so.1.1.0" | cut -d' ' -f1); [ "$g" = "$LIBLLAMA_SHA_EXPECT" ] || bad "bin drift libllama.so: $g"
  g=$(sha256sum "$BINDIR/libllama-common.so.1.1.0" | cut -d' ' -f1); [ "$g" = "$LIBCOMMON_SHA_EXPECT" ] || bad "bin drift libllama-common: $g"
  g=$(sha256sum "$BINDIR/libggml.so.1.1.1" | cut -d' ' -f1); [ "$g" = "$LIBGGML_SHA_EXPECT" ] || bad "bin drift libggml.so: $g"
  g=$(sha256sum "$BINDIR/libggml-sycl.so.1.1.1" | cut -d' ' -f1); [ "$g" = "$LIBSYCL_SHA_EXPECT" ] || bad "bin drift libggml-sycl: $g"
  local ver; ver=$( (cd /home/opencode && "$BIN" --version 2>&1) | tr '\n' '|' | cut -c1-200 )
  case "$ver" in *"build $VERSION_EXPECT_BUILD"*"$VERSION_EXPECT_COMMIT"*) : ;; *) bad "--version lacks 12990/d29ab46d5: $ver";; esac
  L "bin re-check MATCH 5-point + --version corroboration: $ver"
}

prod_chain_evidence(){ # C4 chain evidence block (read-only; permission wall disclosed)
  local od=$1
  {
    echo "== production disk-bin chain (C4) =="
    echo "expected: libggml-sycl.so sha256=$PROD_SYCL_SHA_EXPECT system_fingerprint=$PROD_FINGERPRINT_EXPECT (PREMISE-CORRECTION)"
    echo "ExecStart=$(systemctl show llama-server -p ExecStart --value 2>/dev/null)"
    echo "ExecMainStartTimestamp=$(systemctl show llama-server -p ExecMainStartTimestamp --value 2>/dev/null) ExecMainExitTimestamp=$(systemctl show llama-server -p ExecMainExitTimestamp --value 2>/dev/null)"
    ls -ld /home/kent 2>&1 | sed 's/^/ls_home: /'
    ls /home/kent/XeLlama.cpp/ >/dev/null 2>&1 && echo "home_tree=READABLE" || echo "home_tree=PERMISSION_DENIED (ops account cannot read production bin; same wall as S9-01 / PROMOTION-RECORD)"
    echo "verdict=OWNER-REPORT GRADE (ruling B: restart + health PASS + fingerprint b13015-2badfc287 confirmed by owner) + indirect unit timestamps above + readable-tree sweep (no candidate 13015 bin found; wt-p008merge/p008prom still 13014@1d0d5c21d c004f0ec)"
    echo "measurement-side mechanical chain: instrument 5-sha MATCH + base replay greedy sha == S7 genealogy (D2)"
  } > "$od/prod_chain_evidence.txt"
  cat "$od/prod_chain_evidence.txt" | sed 's/^/[S905] chain| /'
}

fixture_check(){ local got; [ -f "$1" ] || bad "fixture missing: $1"
  got=$(sha256sum "$1" | cut -d' ' -f1); [ "$got" = "$2" ] || bad "fixture drift $1: $got != $2"; echo "$got"; }

neo_snap(){ local n d; n=$(find "$NEOCACHE" -type f 2>/dev/null | wc -l); d=$(du -sk "$NEOCACHE" 2>/dev/null | cut -f1); echo "neo_cache_files=$n neo_cache_kb=$d at=$(date -u +%FT%TZ)"; }
jit_check(){ # jit_check <OD> <before|after> ; RECORD-ONLY (S9-05: p009-probe bin may legitimately
  # pick up JIT entries vs the S8/W3 baseline; deltas are disclosed by desk analysis, not auto-fatal.
  local od=$1 mode=$2 snap
  snap=$(neo_snap); echo "$snap expect_baseline=$EXPECT_JIT_FILES/$EXPECT_JIT_KB" > "$od/jit_$mode.txt"
  L "jit[$mode]: $snap (baseline $EXPECT_JIT_FILES/$EXPECT_JIT_KB)"
  tl "$CURRENT_RUN JIT_SNAP mode=$mode [$snap]"
}

# start_server <variant> <log> <extra env assignments...>; per-command env only (C7)
start_server(){
  local variant=$1 log=$2; shift 2
  SRV_PID=""
  mkdir -p "$(dirname "$log")"
  if [ "$variant" = dflash ]; then
    ( cd /home/opencode && env "${ENVU[@]}" "${ENVP9[@]}" "$@" "$BIN" -m "$MODEL" -md "$DRAFTER" \
      --spec-type draft-dflash --spec-draft-n-max 3 \
      --spec-draft-n-ubatch 256 -devd SYCL0 -ngld 99 \
      -ngl 99 -sm tensor -ts 6,4 \
      -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 \
      -b 4096 -ub "$UB" -c "$CTX" \
      --ctx-checkpoints 4 --checkpoint-min-step 8192 \
      --jinja --host 127.0.0.1 --port "$PORT" -lv 4 ) > "$log" 2>&1 &
  else
    ( cd /home/opencode && env "${ENVU[@]}" "${ENVP9[@]}" "$@" "$BIN" -m "$MODEL" \
      -ngl 99 -sm tensor -ts 6,4 \
      -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 \
      -b 4096 -ub "$UB" -c "$CTX" \
      --ctx-checkpoints 4 --checkpoint-min-step 8192 \
      --jinja --host 127.0.0.1 --port "$PORT" -lv 4 ) > "$log" 2>&1 &
  fi
  SRV_PID=$!
  local i=0 t_load=$SECONDS
  while [ "$i" -lt 360 ]; do
    if curl -s "http://127.0.0.1:$PORT/health" 2>/dev/null | grep -q '"status":"ok"'; then
      LOAD_S=$((SECONDS - t_load))
      L "server healthy (variant=$variant) load_s=$LOAD_S pid=$SRV_PID"
      tl "$CURRENT_RUN server_healthy variant=$variant load_s=$LOAD_S pid=$SRV_PID"
      return 0
    fi
    kill -0 "$SRV_PID" 2>/dev/null || { tail -30 "$log"; bad "server exited during load (see $log)"; }
    sleep 2; i=$((i + 1))
  done
  tail -30 "$log"; bad "server not healthy after ~12 min"
}

stop_server(){
  if [ -n "${SRV_PID:-}" ]; then
    kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null
    SRV_PID=""; L "server stopped; draining 5 s"; sleep 5
  fi
}

# effective-env dump via s904_smoke (identical libggml-sycl; census excluded -> p009 inert)
qmax_dump_evidence(){ local od=$1 out rc
  out=$( cd /home/opencode && env "${ENVU[@]}" "${ENVP9[@]}" timeout 120 "$SMOKE904" 2>&1 ); rc=$?
  { echo "# effective-env dump via xfer-s904/s904_smoke (same libggml-sycl; no census -> P009 inert); rc=$rc"; echo "$out"; } > "$od/qmax_dump.txt"
  grep -E 'GGML_SYCL_SPARSE_FA|GGML_SYCL_FA_DPAS_SG8|GGML_SYCL_FA_ONEDNN:|GGML_SYCL_DPAS_GEMM|SMOKE_OK' "$od/qmax_dump.txt" | sed 's/^/[S905] dump| /'
  [ "$rc" = 0 ] && echo "$out" | grep -q SMOKE_OK || bad "$CURRENT_RUN: effective-env smoke rc=$rc / no SMOKE_OK"
}

conditions(){ # conditions <run> <variant> <cens_desc> <probe_desc> <fixture_desc> <od>
  local run=$1 variant=$2 cens=$3 pdesc=$4 fixd=$5 od=$6
  mkdir -p "$od"
  {
    echo "== measurement conditions (packet-009 W1 / S9-02 canon tuple ENV + env9) =="
    echo "run=$run date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "model=$MODEL"
    echo "drafter=$DRAFTER (variant=$variant)"
    echo "bin=$BIN"
    echo "bin_identity=$( (cd /home/opencode && "$BIN" --version 2>&1) | tr '\n' '|') libllama.so=sha256:$LIBLLAMA_SHA_EXPECT libllama-common.so=sha256:$LIBCOMMON_SHA_EXPECT libggml.so=sha256:$LIBGGML_SHA_EXPECT libggml-sycl.so=sha256:$LIBSYCL_SHA_EXPECT llama-server=sha256:$SERVER_SHA_EXPECT"
    echo "build_mode=$BUILD_MODE"
    echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $UB -c $CTX"
    echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192 (-mg 0 omitted = default 0)"
    if [ "$variant" = dflash ]; then echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99)"; else echo "dflash=NONE (normal decode arm)"; fi
    echo "env9=GGML_SYCL_SPARSE_FA=1 GGML_SYCL_SPARSE_FA_QMAX=4 GGML_SYCL_FA_DPAS_SG8=1 GGML_SYCL_SPARSE_FA_PREFILL=32 GGML_SYCL_FA_ONEDNN=0 GGML_SYCL_DPAS_GEMM=0 LLAMA_SERVER_SLOTS_DEBUG=1 LLAMA_DFLASH_DEV=0 ZES_ENABLE_SYSMAN=1 (per-command env only, C7; effective values dumped post-load in qmax_dump.txt)"
    echo "census=$cens"
    echo "p009=$pdesc"
    echo "$C2_DECL"
    echo "GGML_SYCL_ENABLE_GRAPH=unset->default0"
    echo "verbosity=-lv 4 (declared deviation inherited from S7-02/S8 lineage)"
    echo "fixture=$fixd"
  } > "$od/conditions.txt"
  L "conditions -> $od/conditions.txt"
}

greedy_check(){ # greedy_check <run> <od> <base_sha> <base_src>  (HARD: mismatch = D2 stop)
  local run=$1 od=$2 base=$3 src=$4 predsha verdict
  predsha=$(python3 -c "import json; print(json.loads(open('$od/requests.jsonl').read().splitlines()[-1])['content_sha256'])" 2>/dev/null || echo ERR)
  if [ "$predsha" = "$base" ]; then verdict=MATCH; else verdict=MISMATCH; fi
  {
    echo "content_sha256=$predsha"
    echo "genealogy_base_expect=$base (source: $src)"
    echo "GREEDY_MODE: hard (D2: sha mismatch = STOP everything, retain artifacts, no re-run before triage)"
    echo "GREEDY_VERDICT: $verdict"
  } > "$od/greedy_sha_evidence.txt"
  L "greedy sha $verdict ($run)"
  [ "$verdict" = MATCH ] || { tl "$run GREEDY_MISMATCH_HARD_STOP"; bad "$run: greedy content sha != genealogy base (D2 chain-tie FAILED)"; }
}
