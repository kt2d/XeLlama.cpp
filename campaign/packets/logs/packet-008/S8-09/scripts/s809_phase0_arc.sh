#!/bin/bash
# S8-09 phase 0 (Arc, pre-window): guards + modules + meas bin identity + fixture + ask.py
# + smoke-tool copy (xfer-s808 -> xfer-s809, cmp HARD + sha record, Delta-3 chain)
# + NEO canon + disk + Arc ref. NO model load, NO inference. Run once before the batch.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S809DIR=${S809DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s809}
mkdir -p "$S809DIR/census" "$S809DIR/runs" "$S809DIR/xfer"
source "$SELF_DIR/s809_lib.sh"
CURRENT_RUN=phase0
s809_setvars
guards | tee "$S809DIR/phase0_guards.txt"
modules | tee -a "$S809DIR/phase0_guards.txt"
bin_check | tee "$S809DIR/phase0_bin.txt"
fixture_check "$FIX108" "$FIX108_SHA_EXPECT" | tee "$S809DIR/phase0_fixtures.txt"
a=$(sha256sum "$ASK" | cut -d ' ' -f1); [ "$a" = "$ASK_SHA_EXPECT" ] || bad "ask.py drift: $a"
echo "ask.py MATCH $a" | tee -a "$S809DIR/phase0_fixtures.txt"
# smoke tool: byte-identical reuse of the S8-08 evid-C tool (same-lib init dump, Delta-3)
mkdir -p "$(dirname "$SMOKE")"
[ -x "$SMOKE_SRC" ] || bad "source smoke tool missing: $SMOKE_SRC"
cp -p "$SMOKE_SRC" "$SMOKE"
cmp "$SMOKE_SRC" "$SMOKE" || bad "smoke copy not byte-identical"
{ echo "# smoke-tool reuse chain (Delta-3): xfer-s808/s808_smoke (S8-07 evid-C build, same libs) -> xfer-s809/s809_smoke"
  sha256sum "$SMOKE_SRC" "$SMOKE"; } > "$S809DIR/xfer/smoke_reuse.txt"
cat "$S809DIR/xfer/smoke_reuse.txt"
[ -z "$(ls -A "$S809DIR/census" 2>/dev/null)" ] || bad "census dir not empty: $(ls "$S809DIR/census")"
neo_snap | tee "$S809DIR/phase0_neo.txt"
find "$NEOCACHE" -type f 2>/dev/null | wc -l | { read n; [ "$n" = "$EXPECT_JIT_FILES" ] || bad "pre-window NEO files=$n != $EXPECT_JIT_FILES"; }
df -BG /mnt/nvme | tail -1 | sed 's/^/disk: /' | tee "$S809DIR/phase0_disk.txt"
git -C "$REPO" rev-parse p008-fa-meas | tee "$S809DIR/phase0_ref.txt"
[ "$(cat "$S809DIR/phase0_ref.txt")" = "$MEAS_TIP" ] || bad "Arc ref p008-fa-meas != $MEAS_TIP"
# worktree tree-state: tracked files clean (window = read-only execution)
git -C "$P002/wt-p008fameas" status --porcelain | grep -v '^??' | head -3 > "$S809DIR/phase0_worktree.txt" || true
echo "tracked_dirty_lines=$(git -C "$P002/wt-p008fameas" status --porcelain | grep -vc '^??')" >> "$S809DIR/phase0_worktree.txt"
cat "$S809DIR/phase0_worktree.txt"
tl "phase0 done (W4 pre-window checks green)"
L "PHASE-0 OK"
