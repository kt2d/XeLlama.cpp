#!/bin/bash
# [TAG_P009] S9-09d common library (packet-009 GPU window W5: ablation ceiling fa@108k GATE,
# base arm re-proves D2 canon 108k; instrument = p009-ablate, identical bin to W4 - ZERO code change).
# Arc host, bash-only (login shell is dash -> ALWAYS `bash script.sh`, NEVER inline multi-line ssh).
# Derived from s909b_lib.sh (W4, proven 2026-12-20) with ONLY these deltas (transport constants only,
# per w5_decision.md §4.1 - "the instrument requires no new code for 108k"):
#   - window dir = .packet002/p009-run/s909d (timeline/census/runs under it; NEW census path per run)
#   - fixture = FIX108 s701-108k.txt (sha a2324a90..ebcd02), npred=32 (S7-03/S9-07 verbatim),
#     D2 canon SHA_BASE_K108=a2433232..f3df72 (S9-02 lineage canon; closed in W3) - sources:
#     S9-07/scripts/s907_lib.sh L36-37/L49 (carried, not re-invented).
#   - ASK_CAP_K108=1200 (observed W3 ask 1007 s + margin) / LOAD cap 720x2 s (s907 108k allowance;
#     observed load 14-16 s).
#   - 108k mechanisms merged back from s907_lib.sh: vram_poll_start/stop (5 s L0 MOD samples),
#     vram_postload, pcache_kb, monitor() (census-stall 600 s kill / silence alert 1800 s /
#     hard kill 2700 s; S7-03/S9-07 proven values, never fired in W3).
#   - modes base|abl only (OFF arm NOT needed: inertness closed in W4 on the SAME bin, code unchanged
#     -> transfer valid, w5_decision §4.2).
#   - CR-S9-09C carry identical to W4: firing = rc0 AND census-exists AND >=1 row (abl_mask=32 AND
#     abl_skip_fa>0) + arming audit (banner alone is NOT evidence, advisory C1); -u P009_SKIP per
#     advisory C2; base census header must equal the W2 canon BYTES (cmp vs canon53).
#   - JIT baseline 400/734272 (re-verified at dispatch time); deltas are RECORD-ONLY with the note
#     "kernel-cache compilation, not binary drift" (bin identity = 5-sha set).
# Production protection unchanged: guards() is read-only; never starts/stops llama-server.
# C4 chain: disk production bin under /home/kent is permission-walled for the ops account
#   (re-measured W1; OWNER-REPORT GRADE + measurement-side mechanical chain, disclosed).

P002=/mnt/nvme/XeLlama.cpp/.packet002
BINDIR=$P002/wt-p009ablate/p009ablate/bin
BIN=$BINDIR/llama-server
SERVER_SHA_EXPECT=3a4266ff19c1cef5a4d49574130c1bee081fc48c926f339da6f05a1ae089b6e2
LIBLLAMA_SHA_EXPECT=c5a7e9ebd4256002e96980bc013ea7ea1a3696a9a3baec741b16f8c585fc0b4b
LIBCOMMON_SHA_EXPECT=c7b7508aaec7a81ae377439529d3e438f56bb6533dde99bd2a2f96a50904d3fd
LIBGGML_SHA_EXPECT=e9e8ebd451e6a7508934fcd510c42d8f8e8bc5a71e8b47e3c03ce7ed411a8628
LIBSYCL_SHA_EXPECT=f7cc82b0c2be38c359b4e3a6f7f2c3aeb7a574ac70bdd89d0eda3695c5662e85
PROD_SYCL_SHA_EXPECT=c4319491505889aa2b3e647d1c784ae621d051a276f920db79d0aaa17fbaf6ed
PROD_FINGERPRINT_EXPECT=b13015-2badfc287
VERSION_EXPECT_BUILD=12991
VERSION_EXPECT_COMMIT=2449a2a23
L0TOOL=$P002/p004-run/run/tools/l0_vram.py
ASK=$P002/p007-run/s702/tools/ask.py
ASK_SHA_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
# 108k transport constants (carried from S9-07/scripts/s907_lib.sh L36-37/L49 - verified present there):
FIX108=$P002/p007-run/fixtures/s701-108k.txt
FIX108_SHA_EXPECT=a2324a90c3bbe5f2d11284405e222fe6fe2f386d3ca71216bc94c3ae72ebcd02
SHA_BASE_K108=a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72
SMOKE904=$P002/xfer-s904/s904_smoke   # effective-env dumper (p009-probe-lineage; QMAX env read path identical)
CANON53=$P002/xfer-s909b/canon53-w2-header.txt   # 53-col census header == W2 canon BYTES (sha 6c45b1f2..04737, == S9-09a bundle)
S909DIR=$P002/p009-run/s909d
CEDIR=$S909DIR/census
TL=$S909DIR/timeline.txt
MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
PORT=18099
CTX=262144
UB=2048
BUILD_MODE='JIT (owner-confirmed 2026-12-16; GGML_SYCL_DEVICE_ARCH unset)'
NEOCACHE=$HOME/.cache/neo_compiler_cache
EXPECT_JIT_FILES=400      # re-verified 2026-12-20T23:18Z pre-window check (CR-S9-09C §4-5 baseline + W4 smoke delta)
EXPECT_JIT_KB=734272
# R3 retreat cap (per-arm, seconds): ask-phase wall. LOAD phase cap = start_server loop (720x2 s, s907).
ASK_CAP_K108=1200         # w5_decision §4.2: observed W3 ask 1007 s + margin
# silence/abort thresholds (S7-03/S9-07 proven values, re-declared in PRE_DECLARATION;
# W3 max request wall was 1006.9 s with census-row max gap 2.9 s):
STALL_KILL_ON=600     # census-ON run: census TSV rows frozen this long -> kill
SILENCE_ALERT=1800    # request beyond this -> dump diagnostics to monitor log (continue)
HARD_KILL=2700        # request wall beyond this -> kill server (ask timeout 1200 fires first)

# run-table declarations (carried verbatim into every conditions.txt):
C2_DECL='P009_SKIP unused on ALL W5 arms (advisory C2: -u P009_SKIP per launch; interlock also refuses co-mount)'
C1_DECL='firing = rc0 AND census-exists AND >=1 row (abl_mask=32 AND abl_skip_fa>0) AND arming audit (CR-S9-09C C1 AND-formula; banner alone never evidence)'

bad(){ echo "[S909D][BAD] $*" >&2; exit 2; }          # rc=2: window STOP (infra / D2 / LOAD death / struct violation)
nofire(){ echo "[S909D][NOFIRE] $*" >&2; exit 3; }    # rc=3: C1 NO-FIRING -> window STOP (S7-06 rc contract)
retreat(){ echo "[S909D][R3-RETREAT] $*" >&2; exit 4; } # rc=4: R3 retreat (ablate arm cap-kill) -> window CONTINUES
say(){ echo; echo "=== $* ==="; }
L(){ echo "[$(date -u +%FT%TZ)] [S909D] $*"; }
tl(){ echo "$(date -u +%FT%T.%3NZ) $*" >> "$TL"; echo "[$(date -u +%FT%T.%3NZ)] TL $*"; }

s909d_setvars(){ set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true; export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$BINDIR"; }

# env9 per-command fragments (never exported) - same production premise as W1/W2/W3/W4:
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
# tripwire hygiene (C7): every launch unsets instrument vars not intentionally set.
# advisory C2: P009_SKIP disappears BY NAME; P009_ABLATE added to the unset set (abl arm re-sets it AFTER).
ENVU=(-u P009_CPY_SPLIT -u P009_SKIP -u P007_ABLATE -u P007_MEAS_MODE -u P009_ABLATE)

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

bin_check(){ # instrument 5-point sha (the ONLY discriminator, S9-04C/S9-09C) + --version corroboration
  local g
  g=$(sha256sum "$BIN" | cut -d' ' -f1); [ "$g" = "$SERVER_SHA_EXPECT" ] || bad "bin drift llama-server: $g"
  g=$(sha256sum "$BINDIR/libllama.so.1.1.0" | cut -d' ' -f1); [ "$g" = "$LIBLLAMA_SHA_EXPECT" ] || bad "bin drift libllama.so: $g"
  g=$(sha256sum "$BINDIR/libllama-common.so.1.1.0" | cut -d' ' -f1); [ "$g" = "$LIBCOMMON_SHA_EXPECT" ] || bad "bin drift libllama-common: $g"
  g=$(sha256sum "$BINDIR/libggml.so.1.1.1" | cut -d' ' -f1); [ "$g" = "$LIBGGML_SHA_EXPECT" ] || bad "bin drift libggml.so: $g"
  g=$(sha256sum "$BINDIR/libggml-sycl.so.1.1.1" | cut -d' ' -f1); [ "$g" = "$LIBSYCL_SHA_EXPECT" ] || bad "bin drift libggml-sycl: $g"
  local ver; ver=$( (cd /home/opencode && "$BIN" --version 2>&1) | tr '\n' '|' | cut -c1-200 )
  case "$ver" in *"build $VERSION_EXPECT_BUILD"*"$VERSION_EXPECT_COMMIT"*) : ;; *) bad "--version lacks 12991/2449a2a23: $ver";; esac
  L "bin re-check MATCH 5-point + --version corroboration (non-discriminating): $ver"
}

ask_check(){ local g; g=$(sha256sum "$ASK" | cut -d' ' -f1); [ "$g" = "$ASK_SHA_EXPECT" ] || bad "ask.py drift: $g"; L "ask.py sha MATCH"; }

prod_chain_evidence(){ # C4 chain evidence block (read-only; permission wall disclosed)
  local od=$1
  {
    echo "== production disk-bin chain (C4) =="
    echo "expected: libggml-sycl.so sha256=$PROD_SYCL_SHA_EXPECT system_fingerprint=$PROD_FINGERPRINT_EXPECT (PREMISE-CORRECTION)"
    echo "ExecStart=$(systemctl show llama-server -p ExecStart --value 2>/dev/null)"
    echo "ExecMainStartTimestamp=$(systemctl show llama-server -p ExecMainStartTimestamp --value 2>/dev/null) ExecMainExitTimestamp=$(systemctl show llama-server -p ExecMainExitTimestamp --value 2>/dev/null)"
    ls -ld /home/kent 2>&1 | sed 's/^/ls_home: /'
    ls /home/kent/XeLlama.cpp/ >/dev/null 2>&1 && echo "home_tree=READABLE" || echo "home_tree=PERMISSION_DENIED (ops account cannot read production bin; same wall as S9-01/S9-05/S9-06/S9-07/S9-09b)"
    echo "verdict=OWNER-REPORT GRADE (ruling B: restart + health PASS + fingerprint b13015-2badfc287 confirmed by owner) + indirect unit timestamps above"
    echo "measurement-side mechanical chain: instrument 5-sha MATCH + greedy sha == S7 genealogy (D2; 108k closed in W3; re-proved in the W5 base arm)"
  } > "$od/prod_chain_evidence.txt"
  cat "$od/prod_chain_evidence.txt" | sed 's/^/[S909D] chain| /'
}

fixture_check(){ local got; [ -f "$1" ] || bad "fixture missing: $1"
  got=$(sha256sum "$1" | cut -d' ' -f1); [ "$got" = "$2" ] || bad "fixture drift $1: $got != $2"; echo "$got"; }

vram(){ python3 "$L0TOOL" 2>&1 | tail -1; }
pcache_kb(){ free -k | awk 'NR==2{print $6}'; }  # buff/cache kB (S7-03 fixed form: not /proc/meminfo Mem:)

neo_snap(){ local n d; n=$(find "$NEOCACHE" -type f 2>/dev/null | wc -l); d=$(du -sk "$NEOCACHE" 2>/dev/null | cut -f1); echo "neo_cache_files=$n neo_cache_kb=$d at=$(date -u +%FT%TZ)"; }
jit_check(){ # jit_check <OD> <before|after> ; RECORD-ONLY. CR-S9-09C §4-5 note: any delta = kernel-cache
             # compilation (NEO cache), NOT bin drift; bin identity = the 5-sha set (checked separately).
  local od=$1 mode=$2 snap
  snap=$(neo_snap); echo "$snap expect_baseline=$EXPECT_JIT_FILES/$EXPECT_JIT_KB note=kernel-cache-compilation-not-drift" > "$od/jit_$mode.txt"
  L "jit[$mode]: $snap (baseline $EXPECT_JIT_FILES/$EXPECT_JIT_KB)"
  tl "$CURRENT_RUN JIT_SNAP mode=$mode [$snap]"
}

vram_poll_start(){ # vram_poll_start <outfile> ; samples every 5 s incl. per-device MOD lines (S7-03/S9-07 proven)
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

# start_server <variant> <log> <extra env assignments...>; per-command env only (C7).
# 108k allowance: up to ~24 min for load (720 x 2 s, s907 value; observed 14-16 s).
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
    bad "W5 arm set is dflash/verify-shape only (variant=$VARIANT)"
  fi
  SRV_PID=$!
  local i=0 t_load=$SECONDS
  while [ "$i" -lt 720 ]; do
    if curl -s "http://127.0.0.1:$PORT/health" 2>/dev/null | grep -q '"status":"ok"'; then
      LOAD_S=$((SECONDS - t_load))
      L "server healthy (variant=$variant) load_s=$LOAD_S pid=$SRV_PID"
      tl "$CURRENT_RUN server_healthy variant=$variant load_s=$LOAD_S pid=$SRV_PID"
      return 0
    fi
    kill -0 "$SRV_PID" 2>/dev/null || { tail -30 "$log"; bad "server exited during load (see $log) [LOAD death = model contradiction = window STOP per R3 protocol; localize via census row count vs W3 canon 17628]"; }
    sleep 2; i=$((i + 1))
  done
  tail -30 "$log"; bad "server not healthy after ~24 min (LOAD-phase cap; window STOP)"
}

stop_server(){
  if [ -n "${SRV_PID:-}" ]; then
    kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null
    SRV_PID=""; L "server stopped; draining 5 s"; sleep 5
  fi
}

monitor(){ # monitor <run> <census 0|1> <census_tsv_or_-> <srv_log> ; backgrounded, self-exits when server dies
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
      echo "$(date -u +%FT%T.%3NZ) MON $run el=${el}s $mb $l" >> "$S909DIR/runs/$run/monitor.txt"
      if [ "$census" = 1 ] && [ $((SECONDS - last_moved)) -gt "$STALL_KILL_ON" ]; then
        echo "$(date -u +%FT%T.%3NZ) S909D-ABORT $run census-stall ${STALL_KILL_ON}s (rows=$rows)" >> "$TL"
        kill "$SRV_PID" 2>/dev/null
      fi
      if [ "$el" -gt "$SILENCE_ALERT" ] && [ "$alerted" = 0 ]; then
        alerted=1
        echo "$(date -u +%FT%T.%3NZ) S909D-ALERT $run request-el=${el}s > alert=${SILENCE_ALERT}s (still running)" >> "$TL"
        tail -3 "$log" | sed "s/^/$(date -u +%FT%T.%3NZ) ALERTTAIL /" >> "$S909DIR/runs/$run/monitor.txt"
      fi
      if [ "$el" -gt "$HARD_KILL" ]; then
        echo "$(date -u +%FT%T.%3NZ) S909D-ABORT $run hard-kill el=${el}s>${HARD_KILL}s" >> "$TL"
        kill "$SRV_PID" 2>/dev/null
      fi
      sleep 30
    done ) &
  MON_PID=$!
}

# effective-env dump via s904_smoke (p009-probe-lineage dumper; census excluded -> QMAX env values only;
# P009_ABLATE deliberately NOT passed here: this dump evidences env9, the ablate state is evidenced by
# the startup banner + abl_mask census column in the arm itself).
qmax_dump_evidence(){ local od=$1 out rc
  out=$( cd /home/opencode && env "${ENVU[@]}" "${ENVP9[@]}" timeout 120 "$SMOKE904" 2>&1 ); rc=$?
  { echo "# effective-env dump via xfer-s904/s904_smoke (p009-probe-lineage; no census -> P009 probe/ablate inert); rc=$rc"; echo "$out"; } > "$od/qmax_dump.txt"
  grep -E 'GGML_SYCL_SPARSE_FA|GGML_SYCL_FA_DPAS_SG8|GGML_SYCL_FA_ONEDNN:|GGML_SYCL_DPAS_GEMM|SMOKE_OK' "$od/qmax_dump.txt" | sed 's/^/[S909D] dump| /'
  [ "$rc" = 0 ] && echo "$out" | grep -q SMOKE_OK || bad "$CURRENT_RUN: effective-env smoke rc=$rc / no SMOKE_OK"
}

conditions(){ # conditions <run> <variant> <cens_desc> <abl_desc> <p009_desc> <fixture_desc> <role> <od>
  local run=$1 variant=$2 cens=$3 abld=$4 pdesc=$5 fixd=$6 role=$7 od=$8
  mkdir -p "$od"
  {
    echo "== measurement conditions (packet-009 W5 / S9-09d ablation fa@108k; instrument p009-ablate@98dc8b9ae NEVER MERGE; bin identical to W4) =="
    echo "run=$run date=$(date -u +%Y-%m-%dT%H:%M:%SZ) role=$role"
    echo "model=$MODEL"
    echo "drafter=$DRAFTER (variant=$variant)"
    echo "bin=$BIN"
    echo "bin_identity=$( (cd /home/opencode && "$BIN" --version 2>&1) | tr '\n' '|') libllama.so=sha256:$LIBLLAMA_SHA_EXPECT libllama-common.so=sha256:$LIBCOMMON_SHA_EXPECT libggml.so=sha256:$LIBGGML_SHA_EXPECT libggml-sycl.so=sha256:$LIBSYCL_SHA_EXPECT llama-server=sha256:$SERVER_SHA_EXPECT"
    echo "build_mode=$BUILD_MODE"
    echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $UB -c $CTX"
    echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192 (-mg 0 omitted = default 0)"
    echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99) [W5 arms are all dflash/verify shape]"
    echo "env9=GGML_SYCL_SPARSE_FA=1 GGML_SYCL_SPARSE_FA_QMAX=4 GGML_SYCL_FA_DPAS_SG8=1 GGML_SYCL_SPARSE_FA_PREFILL=32 GGML_SYCL_FA_ONEDNN=0 GGML_SYCL_DPAS_GEMM=0 LLAMA_SERVER_SLOTS_DEBUG=1 LLAMA_DFLASH_DEV=0 ZES_ENABLE_SYSMAN=1 (per-command env only, C7; effective values dumped post-load in qmax_dump.txt)"
    echo "census=$cens"
    echo "P009_ABLATE=$abld"
    echo "p009=$pdesc"
    echo "$C1_DECL"
    echo "$C2_DECL"
    echo "GGML_SYCL_ENABLE_GRAPH=unset->default0"
    echo "verbosity=-lv 4 (declared deviation inherited from S7-02/S8 lineage)"
    echo "fixture=$fixd"
    echo "npred=32 (S7-03/S9-07 verbatim for 108k arms)"
    echo "ask_cap=${ASK_CAP_K108}s (R3 per-arm cap; w5_decision ASK_CAP_K108=1200; observed W3 ask 1006.9 s)"
    echo "abort_rules=census-ON stall ${STALL_KILL_ON}s kill / silence alert ${SILENCE_ALERT}s / hard kill ${HARD_KILL}s (S9-07 measured ask 1006.9 s census-ON, row gap max 2.9 s)"
  } > "$od/conditions.txt"
  L "conditions -> $od/conditions.txt"
}
