#!/bin/bash
# S7-02 W1 batch: 4 census-ON arms first (core deliverable), then 3 OFF probes. Break on first failure.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
RUNS="short_verify_on short_decode_on k40_verify_on k40_decode_on short_verify_off short_decode_off k40_verify_off"
TL=/mnt/nvme/XeLlama.cpp/.packet002/p007-run/s702/timeline.txt
echo "$(date -u +%FT%T.%3NZ) BATCH_START runs='$RUNS'" >> "$TL"
for r in $RUNS; do
  bash "$SELF_DIR/s702_run.sh" "$r"
  rc=$?
  echo "$(date -u +%FT%T.%3NZ) BATCH_ARMRC run=$r rc=$rc" >> "$TL"
  if [ "$rc" != 0 ]; then
    echo "$(date -u +%FT%T.%3NZ) BATCH_ABORT at=$r rc=$rc" >> "$TL"
    exit "$rc"
  fi
done
echo "$(date -u +%FT%T.%3NZ) BATCH_DONE all-ok" >> "$TL"
