#!/bin/bash
# S8-08 phase 0 (Arc, pre-window): guards + modules + meas bin identity + fixtures + ask.py
# + NEO canon + disk. NO model load, NO inference. Run once before the batch.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S808DIR=${S808DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s808}
mkdir -p "$S808DIR/census" "$S808DIR/runs"
source "$SELF_DIR/s808_lib.sh"
CURRENT_RUN=phase0
s808_setvars
guards | tee "$S808DIR/phase0_guards.txt"
modules | tee -a "$S808DIR/phase0_guards.txt"
bin_check | tee "$S808DIR/phase0_bin.txt"
fixture_check "$FIX40" "$FIX40_SHA_EXPECT" | tee "$S808DIR/phase0_fixtures.txt"
fixture_check "$FIXSHORT" "$FIXSHORT_SHA_EXPECT" | tee -a "$S808DIR/phase0_fixtures.txt"
fixture_check "$NEEDLE_DIR/needle-early-short.txt" "$NEEDLE_EARLY_SHORT_SHA" | tee -a "$S808DIR/phase0_fixtures.txt"
fixture_check "$NEEDLE_DIR/needle-early-long.txt" "$NEEDLE_EARLY_LONG_SHA" | tee -a "$S808DIR/phase0_fixtures.txt"
fixture_check "$NEEDLE_DIR/needle-late-long.txt" "$NEEDLE_LATE_LONG_SHA" | tee -a "$S808DIR/phase0_fixtures.txt"
a=$(sha256sum "$ASK" | cut -d ' ' -f1); [ "$a" = "$ASK_SHA_EXPECT" ] || bad "ask.py drift: $a"
echo "ask.py MATCH $a" | tee -a "$S808DIR/phase0_fixtures.txt"
[ -z "$(ls -A "$S808DIR/census" 2>/dev/null)" ] || bad "census dir not empty: $(ls "$S808DIR/census")"
neo_snap | tee "$S808DIR/phase0_neo.txt"
find "$NEOCACHE" -type f 2>/dev/null | wc -l | { read n; [ "$n" = "$EXPECT_JIT_FILES" ] || bad "pre-window NEO files=$n != $EXPECT_JIT_FILES"; }
df -BG /mnt/nvme | tail -1 | sed 's/^/disk: /' | tee "$S808DIR/phase0_disk.txt"
git -C "$REPO" rev-parse p008-fa-meas | tee "$S808DIR/phase0_ref.txt"
[ "$(cat "$S808DIR/phase0_ref.txt")" = "$MEAS_TIP" ] || bad "Arc ref p008-fa-meas != $MEAS_TIP"
tl "phase0 done (W3 pre-window checks green)"
L "PHASE-0 OK"
