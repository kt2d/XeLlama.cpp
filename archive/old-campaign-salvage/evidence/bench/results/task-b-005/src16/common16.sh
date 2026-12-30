#!/bin/bash
# TASK-B-005 / RECORD #16 — common window library, C-R3 edition (47_ §16.3).
# Derived from record-#14 common.sh (kept unmodified at ../src/). Sampler
# lifecycle implements C-R3 items 1-8 (per-leg one-process ownership; pre-start
# zero-count gate; EXIT-clean-stop with TERM->KILL escalation; EXIT-trap
# containment; registry monotonic brackets; leg-tagged CSVs; journal samplers=
# count face). Budget B = 0.17 % of one core; declared face (100,5); ladder
# (100,5)->(200,10)->(500,25), max ONE advance per window (item 6 reading:
# first exceed advances the ladder and is reported; a second exceed after the
# window's advance, or any exceed at the final rung, => WINDOW_INVALID
# sampler-budget). Rate deltas NEVER adjudicate (item 7): labeled
# RATE_DELTA_NONINFORMATIVE wherever they arise.
# P-B7 window faces per 47_ §8.4 unchanged. NO privilege use; sg render env
# exports only inside script files (PAM sanitization). No window variables are
# clobbered at source time (record-#14 misdeclared-start lesson).
R=/tmp/opencode/task-b005
E=${E16:-/mnt/nvme/llama.cpp/xellama/bench/results/task-b-005}
B=/mnt/nvme/.task003/b003
MODEL=/mnt/nvme/llama.cpp/models/MTP/Qwen3.8-27B-UD-Q4_K_XL.gguf
F1BIN=$B/build-f1/bin/llama-bench
F1LIB=$B/build-f1/install/lib
PIN="-ngl 99 -sm tensor -dev SYCL0/SYCL1 -fa on -ctk q8_0 -ctv q5_1 -b 4096 -ub 2048"
MODEL_SHA=3f227079003add2511437e5b1e94812e363385225bf6a9b47b0054a72bc8b01e
SAMPLER=$R/bin/sysman_sampler
BUDGET=0.17
FACE_IV=100
FACE_ME=5
LADDER_ADVANCES=0
LADDER_POS=0   # 0 = rung (100,5); 1 = (200,10); 2 = (500,25)

ts() { date -u +%FT%TZ; }
now_ns() { python3 -c 'import time;print(int(time.clock_gettime(time.CLOCK_MONOTONIC)*1e9))'; }

env_setup() {
  source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
  export ZES_ENABLE_SYSMAN=1 GGML_SYCL_GET_MEM_API=0
  unset XELLAMA_KVW_Q8_0 XELLAMA_PATCH_LOG
}
foreign() {
  pgrep -af "llama-|xellama|dump_forward|vllama" | grep -vE "attest|pgrep|task-b005|b005_decode|sysman_sampler|b003|grep" || true
}
sc_count() { local c; c=$(pgrep -xc sysman_sampler 2>/dev/null) || true; echo "${c:-0}"; }
sc_sweep() { # kill-switch face (exact comm; TERM->KILL). Containment only — never a leg path.
  local p
  for p in $(pgrep -x sysman_sampler 2>/dev/null); do kill -TERM $p 2>/dev/null; done
  sleep 1
  for p in $(pgrep -x sysman_sampler 2>/dev/null); do kill -KILL $p 2>/dev/null; done
}
# attest <tag>: P-B7 attestation block -> window log; rc=1 on foreign presence
attest() {
  {
    echo "== attest $1 $(ts)"
    echo "service=$(systemctl is-active llama-server.service 2>&1)"
    local f; f=$(foreign)
    echo "foreign=${f:-none}"
    ZES_ENABLE_SYSMAN=1 /mnt/nvme/.task001/sysmanprobe 2>/dev/null | grep -E "free=" | sed 's/^ *//'
    sycl-ls 2>/dev/null | grep -c "level_zero:gpu" | sed 's/^/level_zero_gpu_count=/'
  } >> "$LOG" 2>&1
  local f; f=$(foreign)
  [ -z "$f" ]
}
# idle_baseline_ok: sysman free at recorded idle face (B60 23.8634 / A770 15.8913 GiB, class tolerance)
idle_baseline_ok() {
  local vals b60 a770
  vals=$(ZES_ENABLE_SYSMAN=1 /mnt/nvme/.task001/sysmanprobe 2>/dev/null | grep -oE "\([0-9.]+ GiB free" | grep -oE "[0-9.]+" | sort -u)
  b60=$(echo "$vals" | tail -1); a770=$(echo "$vals" | head -1)
  echo "IDLE_BASELINE b60=${b60:-NA} a770=${a770:-NA} (expect ~23.8634 / ~15.8913)" >> "$LOG"
  awk -v a="$b60" -v b="$a770" 'BEGIN{ exit !(a>23.84 && a<23.89 && b>15.87 && b<15.92) }'
}
identity_block() {
  {
    echo "== identity block $(ts)"
    echo "host=$(hostname) kernel=$(uname -r)"
    dpkg -l 2>/dev/null | grep -iE "intel-opencl-icd |intel-level-zero|intel-compute|level-zero" | awk '{print "pkg:", $2, $3}'
    echo "icpx=$(icpx --version 2>/dev/null | head -1)"
    sha256sum "$MODEL" | sed 's/^/model_sha256=/'
    sha256sum $F1BIN $F1LIB/libggml.so.1.0.0 $F1LIB/libggml-sycl.so.1.0.0 $R/bin/b005_decode $R/bin/sysman_sampler 2>&1 | sed 's/^/sha256=/'
    lspci -nn 2>/dev/null | grep -iE "8086:e211|8086:56a0" | sed 's/^/pci=/'
    sycl-ls 2>/dev/null | sed 's/^/syclls=/'
  } >> "$LOG" 2>&1
  local ms; ms=$(sha256sum "$MODEL" | awk '{print $1}')
  [ "$ms" = "$MODEL_SHA" ]
}
# need_guard <name> <needed_seconds>: cap discipline BEFORE starting a sampler
# leg (§10-7). Fires window INVALID cap-budget if remaining < needed.
need_guard() {
  local rem=$(( CAP_END - $(date +%s) ))
  echo "PHASE $1 remaining=${rem}s needed=${2}s $(ts)" >> "$LOG"
  if [ "$rem" -lt "$2" ]; then
    echo "CAP_BUDGET_STOP $1 remaining=$rem needed=$2 — window closes, partial data flagged (§10-7)" >> "$LOG"
    window_abort_invalid cap-budget-$1
  fi
}
# d1cell <tag> <ts> <p> <n> <d> <r> [allow_refuse]: D1 cell + config-identity
# check. Returns rc (never exits the window itself): 0 ok / 3 attest / 6
# device-lost / 7 cell-rc (or recorded REFUSE = 0) / 8 config-identity.
d1cell() {
  local tag=$1 ts=$2 p=$3 n=$4 d=$5 r=$6 refuse=${7:-0}
  local jf=$E/${W}_${tag}.json
  local args="$PIN -ts $ts -p $p -n $n"
  [ "$d" != "0" ] && args="$args -d $d"
  attest "$tag pre" || { echo "CELL_ABORT attest-pre $tag $(ts)" >> "$LOG"; return 3; }
  echo "CELL $tag $(ts) LD=$F1LIB args: -m \$MODEL $args -r $r -o json" >> "$LOG"
  local t0=$(date +%s)
  LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH /usr/bin/time -v $F1BIN -m "$MODEL" $args -r $r -o json > "$jf" 2>> "$LOG"
  local rc=$?
  echo "CELL $tag rc=$rc wall=$(( $(date +%s) - t0 ))s $(ts)" >> "$LOG"
  if [ $rc -ne 0 ]; then
    if grep -aiE "device lost|DEVICE_LOST|ZE_RESULT_ERROR_DEVICE_LOST" "$LOG" | tail -5 | grep -q .; then
      echo "CELL_ABORT device-lost $tag $(ts)" >> "$LOG"; return 6
    fi
    if [ "$refuse" = "1" ]; then
      echo "FACE_REFUSE $tag ts=$ts rc=$rc (recorded outcome c, §2.2/§7-3) $(ts)" >> "$LOG"
      return 0
    fi
    echo "CELL_INVALID $tag rc=$rc $(ts)" >> "$LOG"; return 7
  fi
  python3 $R/src/cfgcheck.py "$jf" "$ts" "$p" "$n" "$d" "$r" >> "$LOG" 2>&1 \
    || { echo "CELL_INVALID config-identity $tag $(ts)" >> "$LOG"; return 8; }
  attest "$tag post" || { echo "CELL_ABORT attest-post $tag $(ts)" >> "$LOG"; return 3; }
  return 0
}
# ---- C-R3 sampler lifecycle (47_ §16.3 items 1-8) --------------------------
# crl3_leg <tag> -- <command...>: treatment leg. Exactly one owned sampler for
# the whole leg; failure of any lifecycle face aborts the window (no leg ever
# proceeds without the gate). Leg command runs in a subshell so that ANY leg
# failure path still reaches the clean EXIT stop (W1 defect class closed).
crl3_leg() {
  local tag=$1; shift; [ "$1" = "--" ] && shift
  local d=$R/legs16/$W/$tag; mkdir -p "$d"
  local c; c=$(sc_count)
  echo "CRL3 PRECHECK leg=$tag samplers=$c $(ts)" >> "$LOG"
  if [ "$c" != "0" ]; then
    echo "LEAK_PRESTART leg=$tag count=$c (C-R3 item 2i: refused; window invalid) $(ts)" >> "$LOG"
    window_abort_invalid sampler-leak-prestart-$tag
  fi
  echo ON > "$d/state"
  # mono_start is stamped BEFORE the spawn: the envelope [m0, m1] then strictly
  # contains every instant at which this leg's sampler can exist, so any journal
  # samplers>0 outside an envelope is necessarily a foreign/leaked process and
  # any journal samplers=0 inside the leg CORE (m0+2s..m1-2s) is necessarily a
  # dead-sampler defect — no boundary races in either direction.
  local m0; m0=$(now_ns)
  ZES_ENABLE_SYSMAN=1 "$SAMPLER" --interval-ms $FACE_IV --mem-every $FACE_ME --state-file "$d/state" > "$E/${W}_${tag}_sampler.csv" 2> "$d/sampler.err" &
  local sp=$!
  sleep 0.5
  if ! kill -0 $sp 2>/dev/null || [ "$(sc_count)" != "1" ]; then
    echo "CRL3 START_FAIL leg=$tag (alive or count!=1) $(ts)" >> "$LOG"
    kill -KILL $sp 2>/dev/null; sc_sweep
    window_abort_invalid sampler-start-$tag
  fi
  echo "$(ts) registry leg=$tag pid=$sp face=${FACE_IV}/${FACE_ME} mono_start_ns=$m0" >> "$REG"
  echo "CRL3 START leg=$tag pid=$sp face=${FACE_IV}/${FACE_ME} mono_start_ns=$m0 $(ts)" >> "$LOG"
  # independent /proc attribution face (CPU-only; rec15-proven)
  ( while kill -0 $sp 2>/dev/null; do
      local lu="" ls="" w=""
      { read -r _f1 _f2 _f3 _f4 _f5 _f6 _f7 _f8 _f9 _f10 _f11 _f12 _f13 lu ls _rest < /proc/$sp/stat || true; } 2>/dev/null
      w=$(awk '{print $1}' /proc/uptime)
      echo "$(ts) procface leg=$tag samplers=$(sc_count) pid=$sp cpu_ticks=${lu:-NA}+${ls:-NA} uptime=${w:-NA}" >> "$E/${W}_${tag}_procface.log"
      sleep 5
    done ) &
  local pp=$!
  local rc=0
  ( "$@" ); rc=$?
  local esc=none
  echo EXIT > "$d/state" 2>/dev/null
  local i=0; while [ $i -lt 50 ]; do kill -0 $sp 2>/dev/null || break; sleep 0.1; i=$((i+1)); done
  if kill -0 $sp 2>/dev/null; then kill -TERM $sp 2>/dev/null; esc=TERM; sleep 1; fi
  if kill -0 $sp 2>/dev/null; then kill -KILL $sp 2>/dev/null; esc=KILL; sleep 0.5; fi
  wait $sp 2>/dev/null
  kill $pp 2>/dev/null; wait $pp 2>/dev/null
  local c2; c2=$(sc_count)
  local m1; m1=$(now_ns)
  echo "$(ts) registry leg=$tag mono_end_ns=$m1 post_count=$c2 escalation=$esc" >> "$REG"
  local acct polls
  acct=$(grep -E "^H,cpu_frac_pct," "$E/${W}_${tag}_sampler.csv" 2>/dev/null | tail -1 | cut -d, -f3)
  polls=$(grep -E "^H,polls," "$E/${W}_${tag}_sampler.csv" 2>/dev/null | tail -1 | cut -d, -f3)
  echo "CRL3 STOP leg=$tag rc=$rc mono_end_ns=$m1 post_count=$c2 esc=$esc acct_pct=${acct:-NA} polls=${polls:-NA} $(ts)" >> "$LOG"
  if [ "$c2" != "0" ]; then
    echo "LEAK_POSTSTOP leg=$tag count=$c2 (item 2ii) $(ts)" >> "$LOG"
    sc_sweep
    window_abort_invalid sampler-leak-poststop-$tag
  fi
  if [ -z "$acct" ]; then
    echo "CRL3 NO_ACCOUNTING leg=$tag (clean-exit tail missing; sampler died?) $(ts)" >> "$LOG"
    window_abort_invalid sampler-accounting-$tag
  fi
  if awk -v a="$acct" -v b="$BUDGET" 'BEGIN{exit !(a>b)}'; then
    if [ "$LADDER_ADVANCES" -ge 1 ] || [ "$LADDER_POS" -ge 2 ]; then
      echo "CRL3 BUDGET_EXCEEDED leg=$tag acct=$acct > B=$BUDGET at rung ${FACE_IV}/${FACE_ME} (post-advance or final rung; item 6) $(ts)" >> "$LOG"
      window_abort_invalid sampler-budget-$tag
    fi
    LADDER_ADVANCES=$((LADDER_ADVANCES+1)); LADDER_POS=$((LADDER_POS+1))
    case $LADDER_POS in
      1) FACE_IV=200; FACE_ME=10;;
      2) FACE_IV=500; FACE_ME=25;;
    esac
    echo "CRL3 LADDER_ADVANCE leg=$tag acct=${acct}>B first-exceed: remaining legs at ${FACE_IV}/${FACE_ME} (item 6; max one advance) $(ts)" >> "$LOG"
  fi
  return $rc
}
# cell <tag> <need_s> -- <command...>: need_guard + C-R3 leg wrapper; returns leg rc.
cell() {
  local tag=$1 need=$2; shift 2; [ "$1" = "--" ] && shift
  need_guard "$tag" "$need"
  crl3_leg "$tag" -- "$@"
}
# journal: continuous co-run audit (S6); C-R3 item 2-iii: EVERY line carries
# samplers=<count> + monotonic stamp (from /proc/uptime; same clock as the
# registry). Expectation at close: 1 inside leg brackets ±1 s, 0 outside.
journal_start() {
  JF=$E/journal_$W.log
  ( while :; do
      local f c u m
      f=$(foreign); c=$(sc_count); u=$(awk '{print $1}' /proc/uptime)
      m=$(awk -v u="$u" 'BEGIN{printf "%d", u*1000000000}')
      echo "$(ts) journal mono_ns=$m foreign=${f:-none} samplers=$c" >> "$JF"
      sleep 30
    done ) &
  JP=$!
  echo "JOURNAL pid=$JP 30s-cadence samplers-field=on $(ts)" >> "$LOG"
}
journal_stop() {
  [ -n "$JP" ] && kill $JP 2>/dev/null
  wait $JP 2>/dev/null
  echo "JOURNAL_STOP $(ts)" >> "$LOG"
}
crl3_contain() { # containment for trap paths: journal + sampler sweep
  [ -n "$JP" ] && kill $JP 2>/dev/null
  sc_sweep
}
# window_init <W> <cap> <content>
window_init() {
  W=$1; CAP=$2; local content=$3
  START=$(date +%s); CAP_END=$(( START + CAP ))
  LOG=$E/window_$W.log
  REG=$E/${W}_registry
  trap 'crl3_contain >/dev/null 2>&1' EXIT
  trap 'echo "== CAP_EXCEEDED $(ts)" >> "$LOG"; crl3_contain >/dev/null 2>&1; trap "" TERM; kill -TERM 0 2>/dev/null; sleep 2; kill -KILL 0 2>/dev/null; exit 9' TERM
  echo "== window $W start=$(ts) cap=${CAP}s content: $content" > "$LOG"
  echo "pinset: $PIN" >> "$LOG"
  echo "env: ZES_ENABLE_SYSMAN=1 GGML_SYCL_GET_MEM_API=0 knobs-unset(XELLAMA_KVW_Q8_0,XELLAMA_PATCH_LOG); S3MODE=DENIED (OPTION-1-ONLY)" >> "$LOG"
  echo "C-R3: face declared 100/5; B=${BUDGET} % of one core; ladder 100/5->200/10->500/25 max-1-advance; rate deltas NONINFORMATIVE (never adjudicate)" >> "$LOG"
  echo "single-process rule: one measurement process at a time; per-leg one owned sampler process (C-R3 item 1)" >> "$LOG"
  echo "# registry $W created $(ts)" > "$REG"
}
window_abort_invalid() { # <reason>: close INVALID, contain, report
  echo "== window $W end=$(ts) valid=0 reason=$1" >> "$LOG"
  journal_stop
  crl3_contain
  echo "WINDOW_INVALID $1"
  exit 40
}
window_close() { # <valid 0/1> <reason>
  echo "elapsed=$(( $(date +%s) - START ))s cap=${CAP}s $(ts)" >> "$LOG"
  echo "CRL3_FINAL samplers=$(sc_count) $(ts)" >> "$LOG"
  echo "== window $W end=$(ts) valid=$1 reason=$2" >> "$LOG"
}
