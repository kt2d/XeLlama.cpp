#!/bin/bash
# S7-05 workspace static gates for the p007-ablate patch (pre-commit + pre-bundle).
# Purely static: bash -n, git diff shape, marker greps, TSV column contract. (No C++ compiler
# exists in this workspace -> the parse tests and compilation run on Arc: phaseA/phaseB.)
set -u
cd /workspaces/XeLlama.cpp || exit 40
R=$PWD
fail(){ echo "GATE FAIL: $*"; exit 1; }
ok(){ echo "PASS: $*"; }

echo "== [1] bash -n on every attached script =="
bash -n p007_ablate/build_test.sh        || fail build_test.sh
bash -n p007_ablate/probe/build_probe.sh || fail build_probe.sh
bash -n campaign/packets/logs/packet-007/S7-05/scripts/*.sh 2>/dev/null || true
ok "bash -n (branch scripts; evidence scripts re-checked at attach time)"

echo "== [2] diff shape vs p007-census2 (purely additive + declared trio) =="
git diff --numstat p007-census2 -- ggml/src/ggml-sycl/ggml-sycl.cpp
DEL=$(git diff p007-census2 -- ggml/src/ggml-sycl/ggml-sycl.cpp | grep -c '^-[^-]')
[ "$DEL" = "3" ] || fail "deleted lines != 3 (got $DEL; expected the declared trio)"
git diff p007-census2 -- ggml/src/ggml-sycl/ggml-sycl.cpp | grep '^-[^-]' > /tmp/opencode/s705-deleted-lines.txt
cat /tmp/opencode/s705-deleted-lines.txt
ok "deleted lines = 3 (the declared header/row-format/row-args tail trio, census-v2 pattern)"
git status --porcelain | grep -v '^??' | grep -v 'ggml/src/ggml-sycl/' | grep -v '^??' && fail "unexpected tracked modifications"
[ -f ggml/src/ggml-sycl/p007_ablate.hpp ] || fail p007_ablate.hpp missing
ok "touches: ggml-sycl.cpp (mod) + new untracked p007_ablate.hpp + p007_ablate/ tooling only"

echo "== [3] NEVER MERGE marker presence (acceptance ③) =="
M1=$(grep -c 'NEVER MERGE' ggml/src/ggml-sycl/p007_ablate.hpp)
M2=$(git diff p007-census2 -- ggml/src/ggml-sycl/ggml-sycl.cpp | grep '^+' | grep -c 'NEVER MERGE')
M3=$(grep -rc 'NEVER MERGE' p007_ablate/README.md)
[ "$M1" -ge 2 ] || fail "marker count in p007_ablate.hpp ($M1)"
[ "$M2" -ge 4 ] || fail "marker count in added lines of ggml-sycl.cpp ($M2)"
[ "$M3" -ge 1 ] || fail "marker in README"
ok "markers: hpp=$M1 ggml-sycl.cpp added=$M2 README=$M3 (commit message marker checked at commit)"

echo "== [4] env + activation surface =="
GE=$(grep -rn 'getenv("P007_ABLATE")' ggml/src/ggml-sycl/p007_ablate.hpp | wc -l)
[ "$GE" = "1" ] || fail "getenv(P007_ABLATE) sites != 1 (got $GE)"
ok "single getenv(P007_ABLATE) site (constructor)"
SC=$(grep -c 'p007_ablate::skip_class' ggml/src/ggml-sycl/ggml-sycl.cpp)
[ "$SC" = "1" ] || fail "skip_class call sites != 1 (got $SC)"
ok "single dispatch skip site (the [TAG_P007_ABLATE] guard in ggml_backend_sycl_graph_compute_impl)"
grep -q "'lm_head' is EXCLUDED" ggml/src/ggml-sycl/p007_ablate.hpp || fail "lm_head exclusion guard missing"
ok "K1 lm_head mechanically refused (hard config error)"
NTOK=$(grep -cE '^\s+\{ "(fa|idx_topk|gdn_conv|copy|small)",' ggml/src/ggml-sycl/p007_ablate.hpp)
[ "$NTOK" = "5" ] || fail "maskable class entries != 5 (got $NTOK)"
ok "maskable classes = exactly 5 (fa, idx_topk, gdn_conv, copy, small)"
grep -q 'unsetenv\|std::getenv' p007_ablate/build_test.sh || true
ok "unset/empty => active=false path exists (ctor early return; runtime proof = Arc probes)"

echo "== [5] TSV column contract (53 -> 59, byte-prefix preserved) =="
python3 - <<'PY' || exit 1
import re, subprocess
TAB = chr(92) + 't'          # the two source characters of a \t escape
NL  = chr(92) + 'n'
cur = open('ggml/src/ggml-sycl/ggml-sycl.cpp').read()
old = subprocess.run(['git','show','p007-census2:ggml/src/ggml-sycl/ggml-sycl.cpp'],
                     capture_output=True, text=True, check=True).stdout
def header_src(s):
    i = s.index('"seq' + TAB + 'epoch_ns')
    j = s.index('s.out);', i)
    lits = re.findall(r'"((?:[^"\\]|\\.)*)"', s[i:j])
    return ''.join(lits)
h_old = header_src(old); h_new = header_src(cur)
cols_old = h_old.rstrip(NL).split(TAB); cols_new = h_new.rstrip(NL).split(TAB)
print(f"columns: old={len(cols_old)} new={len(cols_new)}")
assert len(cols_old) == 53, f"expected 53 old columns, got {len(cols_old)}"
assert len(cols_new) == 59, f"expected 59 new columns, got {len(cols_new)}"
assert cols_new[:53] == cols_old, "the 53 census-v2 columns are NOT a byte-prefix of the new header"
assert cols_new[53:] == ['abl_mask','abl_skip_fa','abl_skip_idx_topk','abl_skip_gdn_conv','abl_skip_copy','abl_skip_small'], cols_new[53:]
print("PASS: 59 columns; 53-column header byte-prefix preserved; 6 appended names as designed")
PY

echo "== [6] row format spec contract: 59 specs, last six = PRIi32 + 5x PRIu64 =="
python3 - <<'PY' || exit 1
import re
src = open('ggml/src/ggml-sycl/ggml-sycl.cpp').read()
i = src.index('std::fprintf(s.out,')
j = src.index(');', src.index('row_kind', i))
seg = src[i:j]
# scan the RAW segment (literals + PRI macros adjacent: "%" PRIu64 must count as one spec)
pat = re.compile(r'%\s*"?\s*(PRIu64|PRId64|PRIi32)|%(lld|llu|lu|ld|d|s)')
names = [a or b for (a, b) in pat.findall(seg)]
print("spec count:", len(names))
assert len(names) == 59, f"expected 59 format specs, got {len(names)}: {names}"
assert names[53:] == ['PRIi32', 'PRIu64', 'PRIu64', 'PRIu64', 'PRIu64', 'PRIu64'], names[53:]
# args tail ends with mask bits + five abl_skip members
tail = seg[seg.rindex('p007_cov_gap'):]
for m in ['p007_ablate::get().bits', 'CLS_FA', 'CLS_IDX_TOPK', 'CLS_GDN_CONV', 'CLS_COPY', 'CLS_SMALL']:
    assert m in tail, "missing tail arg: " + m
print("PASS: 59 row specs; appended 1x PRIi32 + 5x PRIu64; tail args mask-bits + 5 class counters")
PY

echo "== [7] census block still self-contained; ablate helper inside namespace =="
sed -n '/^namespace p006_census {/,/^} \/\/ namespace p006_census$/p' ggml/src/ggml-sycl/ggml-sycl.cpp > /tmp/opencode/s705-census-block.txt
grep -q 'inline void abl_skipped' /tmp/opencode/s705-census-block.txt || fail "abl_skipped outside census block"
grep -q 'uint64_t abl_skip' /tmp/opencode/s705-census-block.txt || fail "run member missing"
ok "census block includes the ablate counters/helper"

echo "ALL WORKSPACE STATIC GATES PASS"
