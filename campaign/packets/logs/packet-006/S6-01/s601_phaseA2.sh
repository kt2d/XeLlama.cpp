#!/bin/bash
# S6-01 Phase A v2 (Arc): corrected graft detector + branch cut p006-gdn-fuse.
# v1 halted (exit 47) on a WRONG expected constant: EXPECTED_COUNT 355/356 came from the
# workspace repo, which is ITSELF shallow (its own boundary truncates rev-list).
# True detector (measured 2026-12-18, v1 log + read-only diagnostics):
#   - nest clone shallow=true is PRE-EXISTING (measured BEFORE this fetch); 3 boundary
#     commits (196ccf48/4e79b861/92158bf8) are ancient lineages, NOT on the FETCH_HEAD chain.
#   - campaign-scope history is complete: rev-list --count d957b22e2..FETCH_HEAD = 11
#     == workspace exact (bounded range), and count FETCH_HEAD = 12987 = 12976 (build
#     number embedded in S5-01 --version) + 11. No graft in scope -> --unshallow NOT needed.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s601
TIP=0375491d301110ea68c8b908a1e9dd417811a67e
BASE=79ab8b248104ee353ba9d19885c6c218e90b613f
PREREQ=d957b22e294f6140149890eea6c86565682c41bb
EXPECTED_RANGE=11          # workspace: git rev-list --count d957b22e2..0375491d
EXPECTED_COUNT_TIP=12987   # 12976 (@d957b22e2, = S5-01 --version build) + 11
EXPECTED_COUNT_BASE=12986
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
say "=== corrected graft detector ==="
say "shallow flag (pre-existing): $(git rev-parse --is-shallow-repository)"
say "shallow boundary commits: $(tr '\n' ' ' < .git/shallow 2>/dev/null)"
for b in $(cat .git/shallow 2>/dev/null); do
  git merge-base --is-ancestor "$b" "$TIP" && say "boundary $b IS on TIP chain (would be a cut!)" || say "boundary $b NOT on TIP chain (unrelated ancient lineage)"
done
FV=$(git rev-parse FETCH_HEAD); say "FETCH_HEAD=$FV (expect $TIP)"
[ "$FV" = "$TIP" ] || { say "FATAL: FETCH_HEAD != TIP"; exit 43; }
RNG=$(git rev-list --count "${PREREQ}..${TIP}" 2>/dev/null); say "count d957b22e2..TIP = $RNG (expect $EXPECTED_RANGE)"
FTC=$(git rev-list --count "$TIP" 2>/dev/null); say "count TIP = $FTC (expect $EXPECTED_COUNT_TIP)"
git merge-base --is-ancestor "$BASE" "$TIP"; say "is-ancestor BASE TIP exit=$?"
if [ "$RNG" != "$EXPECTED_RANGE" ] || [ "$FTC" != "$EXPECTED_COUNT_TIP" ]; then
  say "FATAL: history cut confirmed (range/count mismatch). STOP, NO checkout."; exit 47
fi
say "graft detector PASS v2: campaign-scope chain complete (no repair needed; shallow flag is pre-existing, out of scope)"

say "=== cut working branch p006-gdn-fuse from BASE (acceptance: both sides) ==="
git rev-parse -q --verify p006-gdn-fuse > /dev/null 2>&1 && { say "FATAL: p006-gdn-fuse already exists on nest clone"; exit 44; }
git checkout -b p006-gdn-fuse "$BASE" > "$S/checkout.txt" 2>&1; say "checkout exit=$?"
tail -2 "$S/checkout.txt"
say "BRANCH now: $(git branch --show-current) @ $(git rev-parse HEAD)"
[ "$(git branch --show-current)" = "p006-gdn-fuse" ] || { say "FATAL branch name"; exit 44; }
[ "$(git rev-parse HEAD)" = "$BASE" ] || { say "FATAL: HEAD != BASE after checkout"; exit 44; }
say "count HEAD after checkout = $(git rev-list --count HEAD) (expect $EXPECTED_COUNT_BASE)"
say "tracked dirty lines after checkout (expect 0): $(git status --porcelain | grep -v '^??' | wc -l)"
git log --format='%H %s' -1 > "$S/nest-gitlog1.txt"; cat "$S/nest-gitlog1.txt"
say "nest refs after:"; git for-each-ref --format='%(refname) %(objectname:short)' refs/heads | tee "$S/nest-refs-after.txt"
say "=== PHASE A2 DONE (proceed to Phase B build) ==="
