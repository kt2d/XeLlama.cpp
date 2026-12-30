#!/bin/bash
# S8-08 W3 batch driver (Arc). Sequential arms, one server per arm; abort on ANY arm failure.
# Order (window head first; measured pair after both non-measured arms; needle last):
#   1 w3_warm_dbg_gate  (CR carry 2+3 folded: JIT +1 absorb + OVERFLOW/q-coverage pre-check)
#   2 w3_k40_dbg_base   (D5-1 selection-count twin; non-measured)
#   3 w3_k40_base       (MEASURED; sha HARD = D6 chain)
#   4 w3_k40_gate       (MEASURED; sha SOFT -> control triage below)
#   [README sec.5-1 control] if gate sha != base sha -> w3_k40_base_replay -> classify -> STOP-escalate
#   5 w3_short_base  6 w3_short_gate  (regression pair; structural OFF; sha HARD)
#   7 w3_needle_gate    (accuracy point 3, anomaly band early-long included)
# Exit: 0 all good | 2 arm failure (guards/jit/gate/request) | 42 sha-control escalated.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S808DIR=${S808DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s808}
export S808DIR
log(){ echo "[$(date -u +%FT%TZ)] [S808-BATCH] $*"; }
sha_of(){ python3 -c "import json; print(json.loads(open('$S808DIR/runs/$1/requests.jsonl').read().splitlines()[-1])['content_sha256'])" 2>/dev/null || echo ERR; }

arm(){
  log "---- $1 ----"
  bash "$SELF_DIR/s808_run.sh" "$1"; rc=$?
  log "---- $1 rc=$rc ----"
  if [ "$rc" != 0 ]; then log "BATCH ABORT at $1 (rc=$rc)"; exit "$rc"; fi
}

tl(){ echo "$(date -u +%FT%T.%3NZ) BATCH $*" >> "$S808DIR/timeline.txt"; echo "[TL] BATCH $*"; }

tl batch_start
arm w3_warm_dbg_gate
arm w3_k40_dbg_base
arm w3_k40_base
arm w3_k40_gate

bs=$(sha_of w3_k40_base); gs=$(sha_of w3_k40_gate)
if [ "$bs" != "$gs" ]; then
  tl "sha_mismatch gate=$gs base=$bs -> README sec.5-1 control (base replay)"
  log "GATE SHA MISMATCH (gate=$gs base=$bs) -> immediate base-replay control (same window, same binary, QMAX unset)"
  arm w3_k40_base_replay
  rs=$(sha_of w3_k40_base_replay)
  if [ "$gs" = "$bs" ] || [ "$gs" = "$rs" ]; then
    v=INSTRUMENT_NOISE   # gate sha inside base run-to-run sha set -> report, NEVER auto-pass
  else
    v=TRUE_MISMATCH     # outside the set -> accuracy is outside adjudication
  fi
  {
    echo "sha_arbitration (README sec.5-1, canonical triage; owner-final 2026-12-19)"
    echo "w3_k40_base         = $bs"
    echo "w3_k40_gate         = $gs"
    echo "w3_k40_base_replay  = $rs"
    echo "gate sha inside base run-to-run set: $([ "$gs" = "$bs" ] || [ "$gs" = "$rs" ] && echo YES || echo NO)"
    echo "ARBITRATION: $v"
    echo "policy: both outcomes are stop-and-escalate (accuracy point cannot auto-pass)"
  } > "$S808DIR/sha_arbitration.txt"
  cat "$S808DIR/sha_arbitration.txt"
  tl "batch_stop sha_arbitration=$v"
  exit 42
fi
tl "sha exact-match (D5-2): base==gate==$gs"

arm w3_short_base
arm w3_short_gate
arm w3_needle_gate
tl batch_done
log "W3 BATCH COMPLETE"
