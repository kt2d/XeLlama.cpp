#!/bin/bash
# S6-02 Phase A (Arc): accept census patch via bundle (fetch --no-tags + ff-only),
# graft detector (bounded range count), static census gates (S6-02 acceptance:
# env-unset zero output + purely additive diff), service state before. NO GPU actions at all.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s602
BASE=79ab8b248104ee353ba9d19885c6c218e90b613f
PATCH=bba7cbd4ea63ca58dda87f36d586e4733f41b3ce
BUNDLE=$S/p006-s602.bundle
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$S" || exit 40
say "start: bundle sha256: $(sha256sum "$BUNDLE" | cut -d' ' -f1)"
sha256sum -c "$S/bundle.sha256" || { say "FATAL: bundle sha mismatch"; exit 41; }
git -C "$R" bundle verify "$BUNDLE" > "$S/bundle-verify.txt" 2>&1; ve=$?
say "bundle verify exit=$ve"; head -5 "$S/bundle-verify.txt"
[ $ve -eq 0 ] || exit 42
say "nest state before: branch=$(git -C "$R" branch --show-current) HEAD=$(git -C "$R" rev-parse HEAD)"
[ "$(git -C "$R" branch --show-current)" = "p006-gdn-fuse" ] || { say "FATAL: wrong branch"; exit 43; }
[ "$(git -C "$R" rev-parse HEAD)" = "$BASE" ] || { say "FATAL: nest HEAD != BASE"; exit 43; }
git -C "$R" status --porcelain --untracked-files=no > "$S/tracked-dirty-before.txt" 2>&1
say "tracked dirty before: $(wc -l < "$S/tracked-dirty-before.txt")"
git -C "$R" fetch --no-tags "$BUNDLE" p006-gdn-fuse > "$S/fetch.txt" 2>&1; fe=$?
say "fetch --no-tags exit=$fe"; cat "$S/fetch.txt"
[ $fe -eq 0 ] || exit 44
FH=$(git -C "$R" rev-parse FETCH_HEAD)
say "FETCH_HEAD=$FH (expect $PATCH)"
[ "$FH" = "$PATCH" ] || { say "FATAL: FETCH_HEAD != patch sha"; exit 45; }
RANGE_NEST=$(git -C "$R" rev-list --count "${BASE}..FETCH_HEAD")
say "graft detector: bounded range count nest side = $RANGE_NEST (expect 1)"
[ "$RANGE_NEST" = "1" ] || { say "FATAL: graft detector (range != 1)"; exit 46; }
git -C "$R" merge --ff-only FETCH_HEAD > "$S/ffmerge.txt" 2>&1; me=$?
say "ff-only merge exit=$me"; cat "$S/ffmerge.txt"
[ $me -eq 0 ] || exit 47
[ "$(git -C "$R" rev-parse HEAD)" = "$PATCH" ] || { say "FATAL: HEAD != patch after merge"; exit 48; }
say "HEAD count after: $(git -C "$R" rev-list --count HEAD) (was 12986 at BASE; +1 expected)"
say "=== static census gates (S6-02 acceptance) ==="
F=$R/ggml/src/ggml-sycl/ggml-sycl.cpp
sed -n '/^namespace p006_census {/,/^} \/\/ namespace p006_census$/p' "$F" > "$S/census-block.txt"
say "census block lines: $(wc -l < "$S/census-block.txt")"
FO=$(grep -c "std::fopen" "$S/census-block.txt")
GE=$(grep -c 'getenv("GGML_SYCL_GRAPH_CENSUS")' "$F")
say "fopen occurrences inside census block: $FO (expect 1)"
say "getenv(GGML_SYCL_GRAPH_CENSUS) occurrences in file: $GE (expect 1)"
[ "$FO" = "1" ] && [ "$GE" = "1" ] || { say "FATAL: static gate (fopen/getenv count)"; exit 49; }
sed -n '/state() {/,/^        }$/p' "$S/census-block.txt" > "$S/census-ctor.txt"
FL=$(grep -n "std::fopen" "$S/census-ctor.txt" | head -1 | cut -d: -f1)
EL=$(grep -n "enabled = true;" "$S/census-ctor.txt" | head -1 | cut -d: -f1)
UL=$(grep -n 'if (v == nullptr || v\[0\]' "$S/census-ctor.txt" | head -1 | cut -d: -f1)
say "ctor lines: unset-guard=$UL enabled=true@$EL fopen@$FL (guard returns before fopen)"
[ -n "$UL" ] && [ -n "$EL" ] && [ -n "$FL" ] && [ "$UL" -lt "$EL" ] && [ "$EL" -lt "$FL" ] || { say "FATAL: ctor order gate"; exit 50; }
git -C "$R" diff --numstat "$BASE" HEAD -- ggml/src/ggml-sycl/ggml-sycl.cpp > "$S/diff-numstat.txt" 2>&1
say "diff numstat (BASE..HEAD, ggml-sycl.cpp): $(cat "$S/diff-numstat.txt")"
DEL=$(awk '{print $2}' "$S/diff-numstat.txt")
[ "$DEL" = "0" ] && say "purely additive diff (0 deleted lines): PASS" || { say "FATAL: diff not purely additive"; exit 51; }
git -C "$R" diff "$BASE" HEAD -- ggml/src/ggml-sycl/ggml-sycl.cpp > "$S/patch-ggml-sycl.diff" 2>&1
git -C "$R" show --stat --format="%H %ad %s" HEAD > "$S/patch-show.txt" 2>&1
say "service state before: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "nest state after: HEAD=$(git -C "$R" rev-parse HEAD) tracked-dirty=$(git -C "$R" status --porcelain --untracked-files=no | wc -l)"
say "=== PHASE A DONE (gates PASS) ==="
