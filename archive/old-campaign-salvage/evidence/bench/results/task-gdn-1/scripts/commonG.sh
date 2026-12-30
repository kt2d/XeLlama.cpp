#!/bin/bash
# TASK-B-GDN-1 — common window library (S-1/W-1/W-2). Derived from the C-R3
# record-#16 machinery (task-b005/src16/common16.sh) with the GDN-1 surfaces:
# scratch = /mnt/nvme/.task003/gdn1 (host writes ONLY here + evidence mirror),
# subject = gdn_micro (scratch harness; sampler lifecycle remains SCRIPT-owned,
# C-R3 item 1: exactly one owned sampler per timed leg, zero-count pre-start
# gate, EXIT-clean stop with TERM->KILL escalation, EXIT-trap containment,
# registry monotonic brackets, leg-tagged CSVs, journal samplers= face).
# Budget B = 0.17 % of one core; declared face (100,5); ladder
# (100,5)->(200,10)->(500,25), max ONE advance per window; rate deltas NEVER
# adjudicate (RATE_DELTA_NONINFORMATIVE). P-B7 attestations + idle baselines
# (B60 ~23.8634 / A770 ~15.8913 GiB free) per 47_ §12.1/§8.4. NO privilege use;
# sg render env exports live only inside script files (PAM sanitization) — the
# window scripts re-export everything they need. No b003 read/write (FROZEN);
# /mnt/nvme/llama.cpp read-only; llama-server.service observe-only.
G=/mnt/nvme/.task003/gdn1
E=$G/evidence
SAMPLER=$G/tools/sysman_sampler
MICRO=$G/build/gdn_micro
SAMPLER_SHA=99bee5552655a33fd1ceebe71d76d2f47c5f1fc23718ea3ce174db077daaf986
BUDGET=0.17
FACE_IV=100
FACE_ME=5
LADDER_ADVANCES=0
LADDER_POS=0   # 0 = rung (100,5); 1 = (200,10); 2 = (500,25)
SHAPES_DOC=$E/gdn1-shapes-v1.md
FROZEN_SHAS=7bc9261d4eb34f635f525352886bb8eb9996cb19b43204f0fded2c0b7a80a7aa  # gdn1-shapes-v1.md (M0 freeze, fused-face revision)

ts() { date -u +%FT%TZ; }
now_ns() { python3 -c 'import time;print(int(time.clock_gettime(time.CLOCK_MONOTONIC)*1e9))'; }

env_setup() {
  source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
  export ZES_ENABLE_SYSMAN=1
  unset XELLAMA_KVW_Q8_0 XELLAMA_PATCH_LOG
}
foreign() {
  pgrep -af "llama-|xellama|dump_forward|vllama" | grep -vE "attest|pgrep|gdn1|gdn_micro|sysman_sampler|grep" || true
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
    sha256sum "$MICRO" "$SAMPLER" 2>&1 | sed 's/^/sha256=/'
    # D-b (record #33 fix): real cmake output layout is bin/, not ggml/ — path face only
    sha256sum "$G/build/ggml/bin/libggml.so" "$G/build/ggml/bin/libggml-sycl.so" 2>&1 | sed 's/^/sha256=/'
    lspci -nn 2>/dev/null | grep -iE "8086:e211|8086:56a0" | sed 's/^/pci=/'
    sycl-ls 2>/dev/null | sed 's/^/syclls=/'
    # frozen-identity faces (§8-5/§8-10): build record present, shapes doc intact
    echo "build_record_sha=$(sha256sum "$G/build/BUILD_RECORD.txt" 2>/dev/null | cut -d' ' -f1)"
    echo "shapes_doc_sha=$(sha256sum "$SHAPES_DOC" 2>/dev/null | cut -d' ' -f1) expect=$FROZEN_SHAS"
  } >> "$LOG" 2>&1
  local ss; ss=$(sha256sum "$SAMPLER" 2>/dev/null | awk '{print $1}')
  [ "$ss" = "$SAMPLER_SHA" ] || { echo "SAMPLER_SHA_MISMATCH $(ts)" >> "$LOG"; return 1; }
  local ds; ds=$(sha256sum "$SHAPES_DOC" 2>/dev/null | awk '{print $1}')
  [ "$ds" = "$FROZEN_SHAS" ] || { echo "SHAPES_DOC_SHA_MISMATCH $(ts)" >> "$LOG"; return 1; }
  return 0
}
# need_guard <name> <needed_seconds>: cap discipline BEFORE starting a sampler
# leg. Fires window INVALID cap-budget if remaining < needed.
need_guard() {
  local rem=$(( CAP_END - $(date +%s) ))
  echo "PHASE $1 remaining=${rem}s needed=${2}s $(ts)" >> "$LOG"
  if [ "$rem" -lt "$2" ]; then
    echo "CAP_BUDGET_STOP $1 remaining=$rem needed=$2 — window closes, partial data flagged" >> "$LOG"
    window_abort_invalid cap-budget-$1
  fi
}
# ---- C-R3 sampler lifecycle (47_ §16.3 items 1-8; identical machinery to rec#16)
crl3_leg() {
  local tag=$1; shift; [ "$1" = "--" ] && shift
  local d=$G/legs/$W/$tag; mkdir -p "$d"
  local c; c=$(sc_count)
  echo "CRL3 PRECHECK leg=$tag samplers=$c $(ts)" >> "$LOG"
  if [ "$c" != "0" ]; then
    echo "LEAK_PRESTART leg=$tag count=$c (C-R3 item 2i: refused; window invalid) $(ts)" >> "$LOG"
    window_abort_invalid sampler-leak-prestart-$tag
  fi
  echo ON > "$d/state"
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
crl3_contain() {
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
  echo "env: ZES_ENABLE_SYSMAN=1 knobs-unset(XELLAMA_KVW_Q8_0,XELLAMA_PATCH_LOG)" >> "$LOG"
  echo "subject: gdn_micro (scratch); frozen shapes: gdn1-shapes-v1 ($SHAPES_DOC)" >> "$LOG"
  echo "C-R3: face declared 100/5; B=${BUDGET} % of one core; ladder 100/5->200/10->500/25 max-1-advance; rate deltas NONINFORMATIVE (never adjudicate)" >> "$LOG"
  echo "single-process rule: one gdn_micro process at a time; per-leg one owned sampler process (C-R3 item 1)" >> "$LOG"
  echo "# registry $W created $(ts)" > "$REG"
}
window_abort_invalid() {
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
# gcell <tag> <need_s> <args...>: C-R3 leg running gdn_micro -> leg CSV under E.
# rc mapping (caller must honor): 3 attest fail / 6 device-lost / 7 leg rc.
gcell() {
  local tag=$1 need=$2; shift 2
  attest "$tag pre" || { echo "CELL_ABORT attest-pre $tag $(ts)" >> "$LOG"; return 3; }
  cell "$tag" "$need" -- "$MICRO" "$@" --out "$E/${W}_${tag}_micro.csv"
  local rc=$?
  attest "$tag post" || { echo "CELL_ABORT attest-post $tag $(ts)" >> "$LOG"; return 3; }
  if [ $rc -ne 0 ]; then
    if grep -aiE "device lost|DEVICE_LOST|ZE_RESULT_ERROR_DEVICE_LOST" "$LOG" | tail -5 | grep -q .; then
      echo "CELL_ABORT device-lost $tag $(ts)" >> "$LOG"; return 6
    fi
    echo "CELL_INVALID $tag rc=$rc (§8-3 STOP) $(ts)" >> "$LOG"; return 7
  fi
  return 0
}
