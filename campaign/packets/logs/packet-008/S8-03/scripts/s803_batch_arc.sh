#!/bin/bash
# S8-03 W1 batch (packet-008 GPU window W1). Order: 4 measured probe-L1 arms (core deliverable),
# then OFF-probe + base reproduction (k40), then census-OFF zero probe (short), then L2 verification
# short run last (diagnostic). Break on first failure (stop-and-report; no fudging).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S803DIR=${S803DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s803}
RUNS="${S803_RUNS:-w1_short_verify_on w1_short_decode_on w1_k40_verify_on w1_k40_decode_on w1_k40_base_off w1_short_censoff w1_short_verify_l2}"
TL=$S803DIR/timeline.txt
echo "$(date -u +%FT%T.%3NZ) BATCH_START runs='$RUNS'" >> "$TL"
for r in $RUNS; do
  bash "$SELF_DIR/s803_run.sh" "$r"
  rc=$?
  echo "$(date -u +%FT%T.%3NZ) BATCH_ARMRC run=$r rc=$rc" >> "$TL"
  if [ "$rc" != 0 ]; then
    echo "$(date -u +%FT%T.%3NZ) BATCH_ABORT at=$r rc=$rc" >> "$TL"
    exit "$rc"
  fi
done
echo "$(date -u +%FT%T.%3NZ) BATCH_DONE all-ok" >> "$TL"
