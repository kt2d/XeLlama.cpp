#!/bin/bash
# S7-07 W4 batch (packet-007, 108k ablation): Row-dispatch run table 2026-12-18 =
#   k108_warm (census OFF, non-measurement) -> k108_base -> k108_K2_fa.
# K3 idx_topk NOT run: R3 retreat confirmed in S7-06 (died during LOAD 2/2 -> load precedes
# context scaling; retry would re-hash plan R3; not retried absent an owner order).
# rc contract (s707_run.sh): 0 ok | 2 BAD halt | 3 C1 non-firing HALT (do NOT continue; report) |
# 4 R3 retreat (arm declared not ablatable; continue). Break the window on rc 2/3.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
RUNS="k108_warm k108_base k108_K2_fa"
TL=/mnt/nvme/XeLlama.cpp/.packet002/p007-run/s707/timeline.txt
echo "$(date -u +%FT%T.%3NZ) BATCH_START runs='$RUNS'" >> "$TL"
R3LIST=""
for r in $RUNS; do
  bash "$SELF_DIR/s707_run.sh" "$r"
  rc=$?
  echo "$(date -u +%FT%T.%3NZ) BATCH_ARMRC run=$r rc=$rc" >> "$TL"
  if [ "$rc" = 4 ]; then
    R3LIST="$R3LIST $r"
    echo "$(date -u +%FT%T.%3NZ) BATCH_R3_CONTINUE run=$r (ablation not possible; continuing window)" >> "$TL"
    continue
  fi
  if [ "$rc" != 0 ]; then
    echo "$(date -u +%FT%T.%3NZ) BATCH_ABORT at=$r rc=$rc (rc=3 means C1 NON-FIRING: STOP, report owner)" >> "$TL"
    exit "$rc"
  fi
done
echo "$(date -u +%FT%T.%3NZ) BATCH_DONE all-ok r3_retreats=[$R3LIST]" >> "$TL"
exit 0
