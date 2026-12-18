#!/bin/bash
# S7-05 Phase A (Arc): accept the ablation patch bundle into the nest clone.
# fetch --no-tags + graft detector (bounded range count == 1; rev-list --count measured on the
# RECEIVING side) + branch p007-ablate (p007-census2 must stay at 54dfcb425, p006 branches stay).
# Arc-side static gates + offline parser test (CPU-only). NO GPU. NO PRODUCTION TOUCH.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s705
BUNDLE=$S/p007-s705.bundle
BASE=54dfcb425089ee7ff5104aa758c6c2d5db0596d3
PATCH=${PATCH:?set PATCH to the expected p007-ablate commit sha}
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
mkdir -p "$S" || exit 40
cd "$S" || exit 40

say "start: bundle sha256: $(sha256sum "$BUNDLE" | cut -d' ' -f1)"
EXPECT_SHA=$(cut -d' ' -f1 "$S/bundle.sha256")
ACT_SHA=$(sha256sum "$BUNDLE" | cut -d' ' -f1)
[ "$EXPECT_SHA" = "$ACT_SHA" ] || { say "FATAL: bundle sha mismatch expect=$EXPECT_SHA act=$ACT_SHA"; exit 41; }
say "bundle sha256 verified against workspace manifest"
git -C "$R" bundle verify "$BUNDLE" > "$S/bundle-verify.txt" 2>&1; ve=$?
say "bundle verify exit=$ve"; head -6 "$S/bundle-verify.txt"
[ $ve -eq 0 ] || exit 42

echo "nest before: branch=$(git -C "$R" branch --show-current) HEAD=$(git -C "$R" rev-parse HEAD)"
[ "$(git -C "$R" branch --show-current)" = "p007-census2" ] || { say "FATAL: nest not on p007-census2"; exit 43; }
[ "$(git -C "$R" rev-parse HEAD)" = "$BASE" ] || { say "FATAL: nest HEAD != 54dfcb425"; exit 43; }
git -C "$R" status --porcelain --untracked-files=no > "$S/tracked-dirty-before.txt" 2>&1
say "tracked dirty before: $(wc -l < "$S/tracked-dirty-before.txt")"
[ "$(wc -l < "$S/tracked-dirty-before.txt")" = "0" ] || { say "FATAL: tracked dirty"; exit 43; }
CNT0=$(git -C "$R" rev-list --count HEAD)
say "rev-list --count HEAD before (receiving side): $CNT0"

git -C "$R" fetch --no-tags "$BUNDLE" p007-ablate > "$S/fetch.txt" 2>&1; fe=$?
say "fetch --no-tags exit=$fe"; cat "$S/fetch.txt"
[ $fe -eq 0 ] || exit 44
FH=$(git -C "$R" rev-parse FETCH_HEAD)
say "FETCH_HEAD=$FH (expect $PATCH)"
[ "$FH" = "$PATCH" ] || { say "FATAL: FETCH_HEAD != patch sha"; exit 45; }
RANGE_NEST=$(git -C "$R" rev-list --count "${BASE}..FETCH_HEAD")
say "graft detector: bounded range count nest side = $RANGE_NEST (expect 1)"
[ "$RANGE_NEST" = "1" ] || { say "FATAL: graft detector (range != 1)"; exit 46; }
git -C "$R" merge-base --is-ancestor "$BASE" "$FH" && say "is-ancestor BASE..PATCH: OK" || { say "FATAL: not a descendant"; exit 46; }

git -C "$R" branch p007-ablate "$FH" || exit 47
git -C "$R" checkout p007-ablate > "$S/checkout.txt" 2>&1 || exit 47
[ "$(git -C "$R" rev-parse HEAD)" = "$PATCH" ] || { say "FATAL: HEAD != patch after checkout"; exit 48; }
[ "$(git -C "$R" rev-parse p007-census2)" = "$BASE" ] || { say "FATAL: p007-census2 moved!"; exit 48; }
[ "$(git -C "$R" rev-parse p006-gdn-fuse)" = "bba7cbd4ea63ca58dda87f36d586e4733f41b3ce" ] || { say "FATAL: p006-gdn-fuse moved!"; exit 48; }
[ "$(git -C "$R" rev-parse p006-probe)" = "8e27b0df467477a2b922ce679ad51f6657f92976" ] || { say "FATAL: p006-probe moved!"; exit 48; }
CNT1=$(git -C "$R" rev-list --count HEAD)
say "rev-list --count HEAD after: $CNT1 (delta $((CNT1-CNT0)), expect +1; expect $CNT1 -> p007ablate build number)"
[ $((CNT1-CNT0)) -eq 1 ] || { say "FATAL: count delta != +1 (graft?)"; exit 49; }

say "=== Arc-side static gates (mirror of the workspace gates) ==="
F=$R/ggml/src/ggml-sycl/ggml-sycl.cpp
H=$R/ggml/src/ggml-sycl/p007_ablate.hpp
DEL=$(git -C "$R" diff "$BASE" "$PATCH" -- ggml/src/ggml-sycl/ggml-sycl.cpp | grep -c '^-[^-]')
say "diff p007-census2..p007-ablate deleted lines in ggml-sycl.cpp: $DEL (expect 3 = declared trio)"
git -C "$R" diff "$BASE" "$PATCH" --numstat | tee "$S/patch-numstat.txt"
[ "$DEL" = "3" ] || { say "FATAL: deleted != 3"; exit 50; }
M1=$(grep -c 'MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY' "$H"); say "marker lines in p007_ablate.hpp: $M1 (expect >=4)"
M2=$(git -C "$R" diff "$BASE" "$PATCH" -- ggml/src/ggml-sycl/ggml-sycl.cpp | grep '^+' | grep -c 'NEVER MERGE')
say "marker lines in added ggml-sycl.cpp lines: $M2 (expect >=4)"
[ "$M1" -ge 4 ] && [ "$M2" -ge 4 ] || { say "FATAL: markers"; exit 50; }
GE=$(grep -c 'getenv("P007_ABLATE")' "$H"); say "getenv(P007_ABLATE) sites: $GE (expect 1)"
[ "$GE" = "1" ] || { say "FATAL: getenv sites"; exit 50; }
SC=$(grep -c 'p007_ablate::skip_class' "$F"); say "skip_class call sites: $SC (expect 1)"
[ "$SC" = "1" ] || { say "FATAL: skip sites"; exit 50; }
grep -q "'lm_head' is EXCLUDED" "$H" && say "K1 lm_head refusal: present" || { say "FATAL: lm_head refusal missing"; exit 50; }
NTOK=$(grep -cE '^\s+\{ "(fa|idx_topk|gdn_conv|copy|small)",' "$H"); say "maskable classes: $NTOK (expect 5)"
[ "$NTOK" = "5" ] || { say "FATAL: token count"; exit 50; }
bash -n "$R/p007_ablate/build_test.sh" && bash -n "$R/p007_ablate/probe/build_probe.sh" && say "bash -n branch scripts: OK" || { say "FATAL bash -n"; exit 51; }

say "=== skip-site line references (for the class->skip table) ==="
grep -n 'TAG_P007_ABLATE' "$F" > "$S/ablate-site.txt" 2>&1
grep -n 'p007ab_cls' "$F" >> "$S/ablate-site.txt" 2>&1
grep -n 'K2\|K3\|K4\|K5\|K6' "$H" | head -8 >> "$S/ablate-site.txt" 2>&1
sed -n '/\[TAG_P007_ABLATE\] MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY (plan/,/^\(        \)\?}$/p' "$F" | head -16 >> "$S/ablate-site.txt" 2>&1
cat "$S/ablate-site.txt"

say "=== offline parser/state test (CPU-only, no GPU, no server) ==="
bash "$R/p007_ablate/build_test.sh" "$R" "$S/test-ablate.txt"
tve=$?
say "test_ablate exit=$tve (expect 0)"
[ $tve -eq 0 ] || { say "FATAL test_ablate"; tail -30 "$S/test-ablate.txt"; exit 52; }

say "=== post-state ==="
say "service: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "nest: branch=$(git branch --show-current 2>/dev/null || git -C "$R" branch --show-current) HEAD=$(git -C "$R" rev-parse HEAD) tracked-dirty=$(git -C "$R" status --porcelain --untracked-files=no | wc -l)"
say "=== PHASE A DONE ==="
