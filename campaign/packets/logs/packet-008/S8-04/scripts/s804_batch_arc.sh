#!/bin/bash
# S8-04 W2 batch (packet-008 GPU window W2: 108k). Order: warm/off-control, verify measured,
# decode measured (+FA-DISP), short census-OFF zero probe. Break on first failure
# (stop-and-report; no fudging). Resume pattern as S8-03: S804_RUNS env selects the run list.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S804DIR=${S804DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s804}
RUNS="${S804_RUNS:-w2_k108_warm_off w2_k108_verify_on w2_k108_decode_on w2_short_censoff}"
TL=$S804DIR/timeline.txt
echo "$(date -u +%FT%T.%3NZ) BATCH_START runs='$RUNS'" >> "$TL"
for r in $RUNS; do
  bash "$SELF_DIR/s804_run.sh" "$r"
  rc=$?
  echo "$(date -u +%FT%T.%3NZ) BATCH_ARMRC run=$r rc=$rc" >> "$TL"
  if [ "$rc" != 0 ]; then
    echo "$(date -u +%FT%T.%3NZ) BATCH_ABORT at=$r rc=$rc" >> "$TL"
    exit "$rc"
  fi
done
echo "$(date -u +%FT%T.%3NZ) BATCH_DONE all-ok" >> "$TL"
