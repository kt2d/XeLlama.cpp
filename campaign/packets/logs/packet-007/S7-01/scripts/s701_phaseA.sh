#!/bin/bash
# S7-01 Phase A (Arc): accept the census v2 patch from the git bundle into the nest clone.
# fetch --no-tags + graft detector (bounded range count; rev-list --count before/after measured
# ON THE RECEIVING SIDE per lesson) + branch p007-census2 (p006-gdn-fuse must stay at bba7cbd4e)
# + static gates (both-side protocol; this is the Arc side). NO GPU.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s701
BUNDLE=$S/p007-s701.bundle
BASE=bba7cbd4ea63ca58dda87f36d586e4733f41b3ce
PATCH=${PATCH:?set PATCH to the expected p007-census2 commit sha}
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$S" || exit 40

say "start: bundle sha256: $(sha256sum "$BUNDLE" | cut -d' ' -f1)"
sha256sum -c "$S/bundle.sha256" || { say "FATAL: bundle sha mismatch"; exit 41; }
git -C "$R" bundle verify "$BUNDLE" > "$S/bundle-verify.txt" 2>&1; ve=$?
say "bundle verify exit=$ve"; head -5 "$S/bundle-verify.txt"
[ $ve -eq 0 ] || exit 42

echo "nest before: branch=$(git -C "$R" branch --show-current) HEAD=$(git -C "$R" rev-parse HEAD)"
[ "$(git -C "$R" branch --show-current)" = "p006-gdn-fuse" ] || { say "FATAL: nest not on p006-gdn-fuse"; exit 43; }
[ "$(git -C "$R" rev-parse HEAD)" = "$BASE" ] || { say "FATAL: nest HEAD != bba7cbd4e"; exit 43; }
git -C "$R" status --porcelain --untracked-files=no > "$S/tracked-dirty-before.txt" 2>&1
say "tracked dirty before: $(wc -l < "$S/tracked-dirty-before.txt")"
[ "$(wc -l < "$S/tracked-dirty-before.txt")" = "0" ] || { say "FATAL: tracked dirty"; exit 43; }
CNT0=$(git -C "$R" rev-list --count HEAD)
say "rev-list --count HEAD before: $CNT0 (receiving-side expectation baseline)"

git -C "$R" fetch --no-tags "$BUNDLE" p007-census2 > "$S/fetch.txt" 2>&1; fe=$?
say "fetch --no-tags exit=$fe"; cat "$S/fetch.txt"
[ $fe -eq 0 ] || exit 44
FH=$(git -C "$R" rev-parse FETCH_HEAD)
say "FETCH_HEAD=$FH (expect $PATCH)"
[ "$FH" = "$PATCH" ] || { say "FATAL: FETCH_HEAD != patch sha"; exit 45; }
RANGE_NEST=$(git -C "$R" rev-list --count "${BASE}..FETCH_HEAD")
say "graft detector: bounded range count nest side = $RANGE_NEST (expect 1)"
[ "$RANGE_NEST" = "1" ] || { say "FATAL: graft detector (range != 1)"; exit 46; }
git -C "$R" merge-base --is-ancestor "$BASE" "$FH" && say "is-ancestor BASE..PATCH: OK" || { say "FATAL: not a descendant"; exit 46; }

# create + checkout the new branch WITHOUT moving p006-gdn-fuse
git -C "$R" branch p007-census2 "$FH" || exit 47
git -C "$R" checkout p007-census2 > "$S/checkout.txt" 2>&1 || exit 47
[ "$(git -C "$R" rev-parse HEAD)" = "$PATCH" ] || { say "FATAL: HEAD != patch after checkout"; exit 48; }
[ "$(git -C "$R" rev-parse p006-gdn-fuse)" = "$BASE" ] || { say "FATAL: p006-gdn-fuse moved!"; exit 48; }
CNT1=$(git -C "$R" rev-list --count HEAD)
say "rev-list --count HEAD after: $CNT1 (delta $((CNT1-CNT0)), expect +1)"
[ $((CNT1-CNT0)) -eq 1 ] || { say "FATAL: count delta != +1 (graft?)"; exit 49; }

say "=== static census v2 gates (Arc side) ==="
F=$R/ggml/src/ggml-sycl/ggml-sycl.cpp
sed -n '/^namespace p006_census {/,/^} \/\/ namespace p006_census$/p' "$F" > "$S/census-block.txt"
say "census block lines: $(wc -l < "$S/census-block.txt")"
FO=$(grep -c "std::fopen" "$S/census-block.txt"); say "fopen in census block: $FO (expect 1 - v2 adds no file)"
[ "$FO" = "1" ] || { say "FATAL: fopen count"; exit 50; }
GE=$(grep -c 'getenv("GGML_SYCL_GRAPH_CENSUS")' "$F"); say "getenv(GGML_SYCL_GRAPH_CENSUS): $GE (expect 1 - env unchanged)"
[ "$GE" = "1" ] || { say "FATAL: getenv count"; exit 50; }
GE2=$(grep -cE 'getenv\("(P007|CENSUS2)' "$F" || true); say "new env vars introduced: $GE2 (expect 0)"
[ "$GE2" = "0" ] || { say "FATAL: v2 introduced a new env var"; exit 50; }
FO2=$(grep -c "FILE \*" "$S/census-block.txt"); say "FILE* members: $FO2 (expect 1)"
[ "$FO2" = "1" ] || { say "FATAL: FILE* count"; exit 50; }

git -C "$R" diff --numstat "$BASE" HEAD -- ggml/src/ggml-sycl/ggml-sycl.cpp > "$S/diff-numstat.txt"
say "numstat (ggml-sycl.cpp): $(cat "$S/diff-numstat.txt")"
DEL=$(awk '{print $2}' "$S/diff-numstat.txt")
[ "$DEL" = "3" ] || { say "FATAL: deleted lines != 3 (declared: header/format/args tails)"; exit 51; }
git -C "$R" diff "$BASE" HEAD -- ggml/src/ggml-sycl/ggml-sycl.cpp | grep -E '^-[^-]' > "$S/deleted-lines.txt"
say "deleted lines (must be exactly the 3 TSV header/format/args tails):"; cat "$S/deleted-lines.txt"
grep -q 'fuse_unary_mul' "$S/deleted-lines.txt" && grep -q 'label);' "$S/deleted-lines.txt" && \
  [ "$(wc -l < "$S/deleted-lines.txt")" = "3" ] || { say "FATAL: deleted lines not the declared trio"; exit 51; }
# 23-column header literal is a byte-prefix of the v2 header (existing columns unchanged)
grep -Fq '"fuse_alpha\tfuse_convwin\tfuse_gdn_cache\tfuse_unary_mul\tlabel\t"' "$F" \
  && say "23-col header preserved as v2 prefix: PASS" || { say "FATAL: 23-col header not a prefix"; exit 52; }
# new header column count = 53 (23 + 30 appended)
HDR=$(python3 - "$F" <<'PY'
import re,sys
src=open(sys.argv[1]).read()
m=re.search(r'std::fputs\((.*?), s\.out\);', src, re.S)
lit=''.join(re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1)))
print(lit.count('\\t')+1)
PY
)
say "v2 header column count from source literal: $HDR (expect 53)"
[ "$HDR" = "53" ] || { say "FATAL: header column count"; exit 53; }
git -C "$R" diff "$BASE" HEAD -- ggml/src/ggml-sycl/ggml-sycl.cpp > "$S/patch-ggml-sycl.diff"
git -C "$R" show --stat --format="%H %ad %s" HEAD > "$S/patch-show.txt" 2>&1

say "bash -n on bundle scripts (Arc side):"
for f in "$S/scripts/"*.sh; do bash -n "$f" && echo "bash -n OK: $f" || { say "FATAL: bash -n $f"; exit 54; }; done

say "service state after: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "nest after: branch=$(git -C "$R" branch --show-current) HEAD=$(git -C "$R" rev-parse HEAD) tracked-dirty=$(git -C "$R" status --porcelain --untracked-files=no | wc -l)"
say "=== PHASE A DONE (gates PASS) ==="
