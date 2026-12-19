#!/bin/bash
# S7-01 workspace-side static gates (both-side protocol; Arc side re-runs the same checks in
# s701_phaseA.sh). Run from the workspace repo root while on branch p007-census2.
set -u
cd "$(git rev-parse --show-toplevel)"
F=ggml/src/ggml-sycl/ggml-sycl.cpp
BASE=bba7cbd4ea63ca58dda87f36d586e4733f41b3ce
fail=0
ok(){ echo "PASS: $*"; }
no(){ echo "FAIL: $*"; fail=1; }

echo "== bash -n (every attached script; lesson: first thing, quote traps) =="
for f in campaign/packets/logs/packet-007/S7-01/scripts/*.sh p007_census2/build_test.sh; do
  bash -n "$f" && ok "bash -n $f" || no "bash -n $f"
done

echo "== census block structure (default OFF) =="
sed -n '/^namespace p006_census {/,/^} \/\/ namespace p006_census$/p' "$F" > /tmp/opencode/s701_census_block.txt
[ "$(grep -c 'std::fopen' /tmp/opencode/s701_census_block.txt)" = "1" ] \
  && ok "fopen count in census block = 1 (v2 adds no second file)" || no "fopen count"
grep -q "v == nullptr || v\\[0\\]" /tmp/opencode/s701_census_block.txt \
  && ok "ctor inactive-guard (env null/empty -> return before fopen) intact" || no "ctor guard"
[ "$(grep -c 'getenv("GGML_SYCL_GRAPH_CENSUS")' "$F")" = "1" ] \
  && ok "env unchanged: exactly 1 getenv(GGML_SYCL_GRAPH_CENSUS)" || no "getenv count"
[ "$(grep -cE 'getenv\("(P007|CENSUS2)' "$F")" = "0" ] \
  && ok "no new env var introduced" || no "new env var"
grep -q 'if (rr.st == nullptr)' "$F" \
  && ok "launch_timer no-ops when census inactive (st == nullptr)" || no "timer inactive path"
grep -q 'p007_count_node(r, node); // \[TAG_P007_CENSUS2\]' "$F" \
  && ok "class counting only inside census begin() (n_computed path)" || no "count site"

echo "== diff shape vs $BASE (pure-add intent, declared deviation) =="
git diff --numstat "$BASE" -- "$F"
D=$(git diff --numstat "$BASE" -- "$F" | awk '{print $2}')
[ "$D" = "3" ] && ok "deleted lines = 3 (declared)" || no "deleted lines = $D (expect 3)"
git diff "$BASE" -- "$F" | grep -E '^-[^-]' > /tmp/opencode/s701_deleted.txt
[ "$(wc -l < /tmp/opencode/s701_deleted.txt)" = "3" ] \
  && ok "exactly 3 deleted lines" || no "deleted line count"
cat /tmp/opencode/s701_deleted.txt
grep -q 'fuse_unary_mul' /tmp/opencode/s701_deleted.txt && grep -q 'label);' /tmp/opencode/s701_deleted.txt \
  && ok "deleted trio = TSV header literal / fprintf format / args tail (all 'append at end' rewrites)" \
  || no "deleted lines are not the declared trio"
grep -Fq '"fuse_alpha\tfuse_convwin\tfuse_gdn_cache\tfuse_unary_mul\tlabel\t"' "$F" \
  && ok "23-col header preserved byte-prefix-wise in v2 header" || no "23-col prefix"

echo "== v2 schema counts from source =="
python3 - "$F" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
m = re.search(r'std::fputs\((.*?), s\.out\);', src, re.S)
lit = ''.join(re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1)))
cols = lit.count('\\t') + 1
i = src.index('std::fprintf(s.out,')
tail = 'p007_cov_gap, r.n_rope, row_kind);'
call = src[i:src.index(tail) + len(tail) - 1]   # include the final args before the closing ')'
fmt = call[:call.index('r.seq')]
specs = len(re.findall(r'%" PRIu64 "|"%" PRId64 "||%lld|%d|%s', fmt))
args_end = call[call.index('r.seq'):]
depth = 0; n = 1
for ch in args_end:
    if ch in '([': depth += 1
    elif ch in ')]': depth -= 1
    elif ch == ',' and depth == 0: n += 1
print("header columns =", cols, "(expect 53)")
print("fprintf value args =", n, "(expect 53; spec/arg parity is compiler-enforced at build)")
sys.exit(0 if cols == 53 and n == 53 else 1)
PY
[ $? -eq 0 ] && ok "53-column header + 53 fprintf args" || no "schema count"

echo "== classifier totality (structural: every case returns; default = residual) =="
H=ggml/src/ggml-sycl/p007_census2_classify.hpp
[ -f "$H" ] && ok "classifier is a NEW file (pure addition)" || no "classifier missing"
grep -q 'CLS_OTHER' "$H" && grep -q 'default:' "$H" \
  && ok "residual bucket + default arm (total partition; disclosed in README)" || no "partition arms"

echo
[ $fail = 0 ] && echo "WORKSPACE STATIC GATES: ALL PASS" || { echo "WORKSPACE STATIC GATES: FAILURES"; exit 1; }
