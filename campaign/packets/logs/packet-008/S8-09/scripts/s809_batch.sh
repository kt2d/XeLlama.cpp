#!/bin/bash
# S8-09 W4 batch driver (Arc). Sequential arms, one server per arm; abort on ANY arm failure.
# Order (window head first as fail-safe: JIT steady + DEBUG OVERFLOW + gate-mode legality on a
# REAL 108k TSV before any measured arm -- the W3 Δ1 discovery path):
#   1 w4_warm_gate   (non-measured: JIT absorb/record + OVERFLOW/q-coverage + Δ1 gate-mode pre-check)
#   2 w4_k108_base   (MEASURED; sha HARD = D6 chain to S7 genealogy a2433232..)
#   3 w4_k108_gate   (MEASURED; sha SOFT -> control triage below)
#   [README sec.5-1 control] if gate sha != base sha -> w4_k108_base_replay -> classify -> STOP-escalate
# Exit: 0 all good | 2 arm failure (guards/jit/gate/request) | 42 sha-control escalated.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S809DIR=${S809DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s809}
export S809DIR
log(){ echo "[$(date -u +%FT%TZ)] [S809-BATCH] $*"; }
sha_of(){ python3 -c "import json; print(json.loads(open('$S809DIR/runs/$1/requests.jsonl').read().splitlines()[-1])['content_sha256'])" 2>/dev/null || echo ERR; }

arm(){
  log "---- $1 ----"
  bash "$SELF_DIR/s809_run.sh" "$1"; rc=$?
  log "---- $1 rc=$rc ----"
  if [ "$rc" != 0 ]; then log "BATCH ABORT at $1 (rc=$rc)"; exit "$rc"; fi
}

tl(){ echo "$(date -u +%FT%T.%3NZ) BATCH $*" >> "$S809DIR/timeline.txt"; echo "[TL] BATCH $*"; }

tl batch_start
arm w4_warm_gate
arm w4_k108_base
arm w4_k108_gate

bs=$(sha_of w4_k108_base); gs=$(sha_of w4_k108_gate)
if [ "$bs" != "$gs" ]; then
  tl "sha_mismatch gate=$gs base=$bs -> README sec.5-1 control (base replay)"
  log "GATE SHA MISMATCH (gate=$gs base=$bs) -> immediate base-replay control (same window, same binary, QMAX unset)"
  arm w4_k108_base_replay
  rs=$(sha_of w4_k108_base_replay)
  if [ "$gs" = "$bs" ] || [ "$gs" = "$rs" ]; then
    v=INSTRUMENT_NOISE   # gate sha inside base run-to-run sha set -> report, NEVER auto-pass
  else
    v=TRUE_MISMATCH     # outside the set -> accuracy is outside adjudication
  fi
  {
    echo "sha_arbitration (README sec.5-1, canonical triage; owner-final 2026-12-19)"
    echo "w4_k108_base         = $bs"
    echo "w4_k108_gate         = $gs"
    echo "w4_k108_base_replay  = $rs"
    echo "gate sha inside base run-to-run set: $([ "$gs" = "$bs" ] || [ "$gs" = "$rs" ] && echo YES || echo NO)"
    echo "ARBITRATION: $v"
    echo "policy: both outcomes are stop-and-escalate (accuracy point cannot auto-pass)"
  } > "$S809DIR/sha_arbitration.txt"
  cat "$S809DIR/sha_arbitration.txt"
  tl "batch_stop sha_arbitration=$v"
  exit 42
fi
tl "sha exact-match (D5-2): base==gate==$gs"
tl batch_done
log "W4 BATCH COMPLETE"
