#!/bin/bash
# S5-06 Phase A: guards -> fetch #32730 by-sha (depth=2) -> GRAFT DETECTOR (review S5-05 4.1,
# S5-04 lesson: rev-list --count HEAD right after fetch; repair via shared-tree origin if cut)
# -> cherry-pick -x attempt, record raw conflict -> abort (A2 applies scripted resolution).
# GPU untouched. Shared tree /mnt/nvme/XeLlama.cpp: read-only (git --no-optional-locks).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s506
SHA=6e782a1e679bc9dcc1d9ea65b0f97baa97666008
TIP=d54627ec77cd28559501e154f2e8a97f0add906c   # stage1 tip (S5-04)
EXPECT_COUNT=12978                              # baseline 12976 + 2 stage1 commits
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
mkdir -p "$S"
cd "$R"
say "start: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD) git=$(git --version)"
[ "$(git rev-parse HEAD)" = "$TIP" ] && [ "$(git branch --show-current)" = p005-xmx ] || { say "FATAL: not on p005-xmx@$TIP"; exit 44; }
[ -z "$(git status --porcelain | grep -v '^??')" ] || { say "FATAL: tracked dirty"; exit 44; }
[ -f .git/CHERRY_PICK_HEAD ] && { say "FATAL: cherry-pick already in progress"; exit 44; }
[ -d p005s2 ] && { say "FATAL: p005s2 already exists"; exit 44; }
say "service before: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "shared tree HEAD before: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "disk: $(df -h /mnt/nvme | tail -1)"
say "rev-list HEAD before fetch: $(git rev-list --count HEAD) (must be $EXPECT_COUNT)"
[ "$(git rev-list --count HEAD)" = "$EXPECT_COUNT" ] || { say "FATAL: pre-fetch count wrong"; exit 44; }

say "=== 1. fetch per-sha depth=2 (design-memo 8 main route) ==="
t0=$(date +%s)
git fetch --depth=2 https://github.com/ggml-org/llama.cpp "$SHA:refs/research/p005-32730" > "$S/fetch.txt" 2>&1
fe=$?; t1=$(date +%s)
say "fetch exit=$fe in $((t1-t0))s"
[ $fe -eq 0 ] || { say "FATAL fetch"; tail -5 "$S/fetch.txt"; exit 45; }
say "fetched: $(git rev-parse refs/research/p005-32730) parent_type=$(git cat-file -t refs/research/p005-32730^)"

say "=== 2. GRAFT DETECTOR (review 4.1): rev-list --count HEAD immediately after fetch ==="
{
  echo "# S5-06 graft detector (review S5-05 4.1 / S5-04 lesson): by-sha --depth=2 fetch grafts the whole nest clone"
  echo "expected rev-list --count HEAD: $EXPECT_COUNT"
} > "$S/graft_check.txt"
N=$(git rev-list --count HEAD)
B=$(git rev-list --boundary HEAD | grep -c '^-')
echo "measured after fetch: count=$N boundaries_on_HEAD_chain=$B" >> "$S/graft_check.txt"
if [ "$N" != "$EXPECT_COUNT" ] || [ "$B" != "0" ]; then
  say "GRAFT CUT DETECTED (count=$N boundaries=$B): repairing via shared-tree origin (fetch --unshallow)"
  t2=$(date +%s)
  git fetch --unshallow origin >> "$S/graft_check.txt" 2>&1
  ue=$?; t3=$(date +%s)
  echo "unshallow origin exit=$ue in $((t3-t2))s" >> "$S/graft_check.txt"
  N=$(git rev-list --count HEAD)
  B=$(git rev-list --boundary HEAD | grep -c '^-')
  {
    echo "--- after repair ---"
    echo "rev-list --count HEAD: $N (must be $EXPECT_COUNT)"
    echo "boundaries on HEAD chain: $B (must be 0)"
    echo "is-shallow-repository: $(git rev-parse --is-shallow-repository) (research-chain-only boundaries acceptable)"
    echo "fsck errors (excl. dangling):"; git fsck --no-progress 2>&1 | grep -v '^dangling' || true
    echo "origin: $(git remote get-url origin)"
  } >> "$S/graft_check.txt" 2>&1
else
  {
    echo "no repair needed (count intact, HEAD chain complete)"
    echo "is-shallow-repository: $(git rev-parse --is-shallow-repository) (pre-existing research-chain-only boundaries, S5-04 state)"
  } >> "$S/graft_check.txt"
fi
cat "$S/graft_check.txt"
[ "$N" = "$EXPECT_COUNT" ] && [ "$B" = "0" ] || { say "FATAL: history still truncated"; exit 46; }
say "graft detector OK: count=$N boundaries=$B"

say "=== 3. cherry-pick -x attempt (workspace dry-run predicted 4 conflict files; F-08 re-measurement applies) ==="
git cherry-pick -x "$SHA" > "$S/cherry_pick_attempt.txt" 2>&1
ce=$?
say "cherry-pick exit=$ce (nonzero = conflict expected)"
{ echo "cherry-pick exit=$ce"; echo "--- output ---"; cat "$S/cherry_pick_attempt.txt"; echo "--- status porcelain ---"; git status --porcelain; } > "$S/conflict_status.txt" 2>&1
say "unmerged files:"; git diff --name-only --diff-filter=U | tee "$S/unmerged_files.txt"
say "=== raw conflict regions (verbatim, full <<<<<<<..>>>>>>> blocks) ==="
: > "$S/conflict_raw.txt"
for f in $(cat "$S/unmerged_files.txt"); do
  echo "===== FILE: $f =====" >> "$S/conflict_raw.txt"
  awk '/^<<<<<<< /{p=1} p{print NR": "$0} /^>>>>>>> /{p=0; print "----"}' "$f" >> "$S/conflict_raw.txt" 2>&1
done
say "conflict_raw lines: $(wc -l < "$S/conflict_raw.txt")"

say "=== 4. abort to clean state (A2 applies scripted resolution) ==="
git cherry-pick --abort
say "abort exit=$?; HEAD now $(git rev-parse HEAD) branch=$(git branch --show-current) tracked_dirty=$(git status --porcelain | grep -vc '^??')"
say "rev-list HEAD after abort: $(git rev-list --count HEAD)"
say "=== PHASE A DONE ==="
