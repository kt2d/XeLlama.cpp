#!/bin/bash
# S6-01 Phase A (Arc ryzen-5600, nest clone .packet002/repo):
#   guards (production llama-server: confirm only), shared-tree HEAD before (READ-ONLY
#   via --no-optional-locks), nest clone HEAD/refs/count BEFORE update, existing-asset
#   shas BEFORE, bundle sha verify -> git bundle verify -> git fetch --no-tags
#   (one-directional, to FETCH_HEAD only; old local ref campaign-2026-12 intentionally
#   untouched per S5-01 precedent), graft detector (rev-list --count + shallow probe),
#   checkout -b p006-gdn-fuse from 79ab8b248 (both-sides requirement).
#   NO BUILD here (Phase B). No GPU processes started (build-only step).
#   Lessons honored: absolute paths; no $0 self-reference.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s601
BUNDLE=$S/p006-campaign-0375491d.bundle
BUNDLE_SHA=75a061008c4ce36d29fc95783ab0df0a1c957bc6b65afb8dba22018b1db18cb4
TIP=0375491d301110ea68c8b908a1e9dd417811a67e
BASE=79ab8b248104ee353ba9d19885c6c218e90b613f
EXPECTED_COUNT_BASE=355   # workspace-measured: git rev-list --count 79ab8b248
EXPECTED_COUNT_TIP=356    # BASE count + tracking commit
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
mkdir -p "$S"

say "=== shared tree git state BEFORE (READ-ONLY via --no-optional-locks) ==="
say "shared HEAD: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "shared branch: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp branch --show-current 2>&1)"

say "=== guard: production llama-server (confirm only, NEVER touch) ==="
say "systemctl is-active llama-server: $(systemctl is-active llama-server 2>&1)"
say "pgrep llama-server count: $(pgrep -x llama-server 2>/dev/null | wc -l)"

say "=== nest clone state BEFORE update ==="
cd "$R"
say "nest HEAD before: $(git rev-parse HEAD) (branch: $(git branch --show-current 2>/dev/null || echo DETACHED))"
say "nest shallow? $(git rev-parse --is-shallow-repository)"
say "nest rev-list count HEAD before: $(git rev-list --count HEAD 2>/dev/null)"
git for-each-ref --format='%(refname) %(objectname:short)' refs/heads > "$S/nest-refs-before.txt"
cat "$S/nest-refs-before.txt"
say "tracked dirty lines BEFORE checkout (expect 0): $(git status --porcelain | grep -v '^??' | wc -l)"
say "build dirs present: $(ls -d "$R"/p00* 2>/dev/null | tr '\n' ' ')"

say "=== existing assets BEFORE ==="
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p004log/bin/"libllama.so.* > "$S/assets-before.txt" 2>&1; cat "$S/assets-before.txt"
sha256sum "$P002/p004-run/run-p004-replay.sh" "$P002/s09-control/run-topk-mask-v3.sh" >> "$S/assets-before.txt" 2>&1; tail -2 "$S/assets-before.txt"
{ ls -d "$R"/p004-run "$R"/p003-run "$P002"/p004-run "$P002"/p003-run 2>/dev/null; } > "$S/run-dirs.txt" || true
say "run dirs present: $(tr '\n' ' ' < "$S/run-dirs.txt")"

say "=== bundle verify + fetch --no-tags (one direction: workspace -> bundle -> nest clone) ==="
say "bundle sha256 expected: $BUNDLE_SHA"
say "bundle sha256 actual:   $(sha256sum "$BUNDLE" | cut -d' ' -f1)"
[ "$(sha256sum "$BUNDLE" | cut -d' ' -f1)" = "$BUNDLE_SHA" ] || { say "FATAL bundle sha"; exit 43; }
git bundle verify "$BUNDLE" > "$S/bundle-verify.txt" 2>&1; say "bundle verify exit=$?"
tail -4 "$S/bundle-verify.txt"
git fetch --no-tags "$BUNDLE" campaign-2026-12 > "$S/fetch.txt" 2>&1; say "fetch --no-tags exit=$?"
cat "$S/fetch.txt"
FV=$(git rev-parse FETCH_HEAD); say "FETCH_HEAD=$FV"
[ "$FV" = "$TIP" ] || { say "FATAL: FETCH_HEAD $FV != $TIP"; exit 43; }

say "=== graft detector (lessons fact 4: after fetch check rev-list --count) ==="
FTC=$(git rev-list --count FETCH_HEAD 2>/dev/null); say "rev-list --count FETCH_HEAD = $FTC (expect $EXPECTED_COUNT_TIP)"
SHALLOW=$(git rev-parse --is-shallow-repository); say "shallow repo now: $SHALLOW (expect false)"
if [ "$FTC" != "$EXPECTED_COUNT_TIP" ] || [ "$SHALLOW" != "false" ]; then
  say "FATAL: history cut (graft/shallow). STOP. NO checkout done. Repair (--unshallow / full re-bundle) required."
  exit 47
fi
say "graft detector PASS (history intact, tip objects present)"

say "=== cut working branch p006-gdn-fuse from BASE ==="
git rev-parse -q --verify p006-gdn-fuse > /dev/null 2>&1 && { say "FATAL: p006-gdn-fuse already exists on nest clone"; exit 44; }
git cat-file -e "${BASE}^{commit}" 2>/dev/null || { say "FATAL: BASE object missing in nest clone"; exit 44; }
git checkout -b p006-gdn-fuse "$BASE" > "$S/checkout.txt" 2>&1; say "checkout exit=$?"
tail -2 "$S/checkout.txt"
say "BRANCH now: $(git branch --show-current) @ $(git rev-parse HEAD)"
[ "$(git rev-parse HEAD)" = "$BASE" ] || { say "FATAL: HEAD != BASE after checkout"; exit 44; }
say "rev-list --count HEAD after checkout = $(git rev-list --count HEAD) (expect $EXPECTED_COUNT_BASE)"
say "tracked dirty lines after checkout (expect 0): $(git status --porcelain | grep -v '^??' | wc -l)"
git log --format='%H %s' -1 > "$S/nest-gitlog1.txt"; cat "$S/nest-gitlog1.txt"
say "=== PHASE A DONE (proceed to Phase B build) ==="
