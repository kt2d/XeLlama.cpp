#!/bin/bash
# S7-06 W3 batch: owner run table 2026-12-18 = short {base,K2..K6} 6 runs + 40k {base,K2,K3} 3 runs.
# rc contract (s706_run.sh): 0 ok | 2 BAD halt | 3 C1 non-firing HALT (do NOT continue; report) |
# 4 R3 retreat (arm declared not ablatable; continue). Break the window on rc 2/3.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
RUNS="short_base short_K2_fa short_K3_idx_topk short_K4_gdn_conv short_K5_copy short_K6_small k40_base k40_K2_fa k40_K3_idx_topk"
TL=/mnt/nvme/XeLlama.cpp/.packet002/p007-run/s706/timeline.txt
echo "$(date -u +%FT%T.%3NZ) BATCH_START runs='$RUNS'" >> "$TL"
R3LIST=""
for r in $RUNS; do
  bash "$SELF_DIR/s706_run.sh" "$r"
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
