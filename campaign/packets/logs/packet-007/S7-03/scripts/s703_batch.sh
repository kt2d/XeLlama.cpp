#!/bin/bash
# S7-03 W2 batch (core): warmup (OFF, non-measurement) -> verify_on -> decode_on. Break on first failure.
# Optional 4th arm k108_verify_off is dispatched separately (only if time budget allows).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
RUNS="${1:-k108_warm k108_verify_on k108_decode_on}"
TL=/mnt/nvme/XeLlama.cpp/.packet002/p007-run/s703/timeline.txt
echo "$(date -u +%FT%T.%3NZ) BATCH_START runs='$RUNS'" >> "$TL"
for r in $RUNS; do
  bash "$SELF_DIR/s703_run.sh" "$r"
  rc=$?
  echo "$(date -u +%FT%T.%3NZ) BATCH_ARMRC run=$r rc=$rc" >> "$TL"
  if [ "$rc" != 0 ]; then
    echo "$(date -u +%FT%T.%3NZ) BATCH_ABORT at=$r rc=$rc" >> "$TL"
    exit "$rc"
  fi
done
echo "$(date -u +%FT%T.%3NZ) BATCH_DONE all-ok" >> "$TL"
