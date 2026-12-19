#!/bin/bash
# S5-06 Phase A2: scripted cherry-pick resolution of #32730 on the stage1 tip (d54627ec7).
# Policy (design-memo 5/8 + review S5-05 4.2/4.3 + F-09):
#   - conflicts in convert.cpp / mmvq.cpp / tests / ggml-sycl.cpp: deletion side (ours) wins
#     (IQ dispatch cases NOT revived; in ggml-sycl.cpp the surviving IQ4_XS case is kept, added
#     IQ2/MXFP4 labels dropped next to it = same policy as stage1 include hunk);
#   - fused-gemm-esimd.cpp auto-merged upstream wholesale: drop the 12 deleted-type
#     GROUPED_GEMM_ESIMD_INSTANCE lines added by 32730, adopt the surviving-type lines
#     (q4_0 + sycl::half + sycl::ext::oneapi::bfloat16; re-measured 15 added lines vs the
#     14-line F-09 window at :1765-1778, bf16 at :1779 - F-08-style re-measurement);
#   - tests IQ2_XXS auto-merged list token reverted to ours (deleted-type test case dropped).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s506
SHA=6e782a1e679bc9dcc1d9ea65b0f97baa97666008
TIP=d54627ec77cd28559501e154f2e8a97f0add906c
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
[ "$(git rev-parse HEAD)" = "$TIP" ] && [ "$(git branch --show-current)" = p005-xmx ] || { say "FATAL: not on p005-xmx@$TIP"; exit 44; }
[ -z "$(git status --porcelain | grep -v '^??')" ] || { say "FATAL: tracked dirty"; exit 44; }
[ -f .git/CHERRY_PICK_HEAD ] && { say "FATAL: cherry-pick already in progress"; exit 44; }

say "=== 1. cherry-pick -x (conflicts as captured in Phase A) ==="
git cherry-pick -x "$SHA" > "$S/cherry_pick_apply.txt" 2>&1
ce=$?
say "cherry-pick exit=$ce (1 = conflicts expected)"
git diff --name-only --diff-filter=U | tee "$S/unmerged_files_apply.txt"

say "=== 2. resolve conflicts: deletion side (ours) per conflict block ==="
python3 - <<'PY'
import re
FILES = ["ggml/src/ggml-sycl/convert.cpp",
         "ggml/src/ggml-sycl/mmvq.cpp",
         "tests/test-backend-ops.cpp",
         "ggml/src/ggml-sycl/ggml-sycl.cpp"]
EXPECT_BLOCKS = {"ggml/src/ggml-sycl/convert.cpp": 1,
                 "ggml/src/ggml-sycl/mmvq.cpp": 1,
                 "tests/test-backend-ops.cpp": 2,
                 "ggml/src/ggml-sycl/ggml-sycl.cpp": 1}
for p in FILES:
    lines = open(p).read().split('\n')
    out, side, blocks = [], None, 0
    for ln in lines:
        if ln.startswith('<<<<<<<'): side = 'ours'; blocks += 1; continue
        if ln.startswith('=======') and side == 'ours': side = 'theirs'; continue
        if ln.startswith('>>>>>>>') and side == 'theirs': side = None; continue
        if side == 'theirs': continue
        out.append(ln)          # outside block, or HEAD (ours) side
    assert blocks == EXPECT_BLOCKS[p], f"{p}: {blocks} blocks != {EXPECT_BLOCKS[p]}"
    open(p, 'w').write('\n'.join(out))
    print(f"resolved {p}: {blocks} block(s) -> ours")

# fused-gemm-esimd.cpp: drop the 12 deleted-type INSTANCE lines (keep q4_0 + half + bfloat16)
p = "ggml/src/ggml-sycl/fused-gemm-esimd.cpp"
drop = {"block_q4_1","block_q5_0","block_q5_1","block_q1_0","block_q2_0",
        "block_mxfp4","block_nvfp4","block_iq2_xxs","block_iq2_xs","block_iq2_s",
        "block_iq1_s","block_iq1_m"}
lines = open(p).read().split('\n'); keep = []; removed = []
for ln in lines:
    m = re.fullmatch(r'GROUPED_GEMM_ESIMD_INSTANCE\((\w+)\)', ln.strip())
    if m and m.group(1) in drop:
        removed.append(m.group(1)); continue
    keep.append(ln)
assert len(removed) == 12, removed
open(p, 'w').write('\n'.join(keep))
print(f"fused-gemm-esimd.cpp: dropped {len(removed)} INSTANCE lines: {','.join(removed)}")

# tests: revert the auto-merged IQ2_XXS token in the ragged-expert-slices loop (deleted-type case)
p = "tests/test-backend-ops.cpp"
old = "    for (ggml_type type : {GGML_TYPE_Q8_0, GGML_TYPE_IQ4_NL, GGML_TYPE_IQ3_S, GGML_TYPE_Q2_K, GGML_TYPE_Q3_K, GGML_TYPE_IQ2_XXS}) {"
new = "    for (ggml_type type : {GGML_TYPE_Q8_0, GGML_TYPE_IQ4_NL, GGML_TYPE_IQ3_S, GGML_TYPE_Q2_K, GGML_TYPE_Q3_K}) {"
txt = open(p).read()
assert txt.count(old) == 1
open(p, 'w').write(txt.replace(old, new))
print("tests: IQ2_XXS ragged-expert test loop reverted to ours")
PY
gre=$?
[ $gre -eq 0 ] || { say "FATAL resolve"; exit 47; }
MK=$(grep -rc '^<<<<<<<\|^>>>>>>>' ggml/src/ggml-sycl/convert.cpp ggml/src/ggml-sycl/mmvq.cpp tests/test-backend-ops.cpp ggml/src/ggml-sycl/ggml-sycl.cpp | grep -v ':0' | wc -l)
say "files with residual conflict markers: $MK (expect 0)"
[ "$MK" = "0" ] || exit 47
# NEVER `git add -A` here: this working tree carries untracked build dirs (p005s1 etc.).
# Attempt 1 with -A produced tainted commit 44b996995 (recovered by reset --mixed; see report.md).
git add ggml/src/ggml-sycl/convert.cpp ggml/src/ggml-sycl/mmvq.cpp tests/test-backend-ops.cpp ggml/src/ggml-sycl/ggml-sycl.cpp ggml/src/ggml-sycl/fused-gemm-esimd.cpp
git diff --name-only --diff-filter=U | wc -l | xargs -I{} say "unmerged remaining: {} (expect 0)"

say "=== 3. continue cherry-pick (keeps original msg + -x trailer) ==="
GIT_EDITOR=true git cherry-pick --continue >> "$S/cherry_pick_apply.txt" 2>&1
cc=$?
say "continue exit=$cc"
[ $cc -eq 0 ] || { say "FATAL continue"; tail -20 "$S/cherry_pick_apply.txt"; exit 48; }
CP=$(git rev-parse HEAD)
say "CHERRY-PICK COMMIT: $CP"
git log -1 --format='%H%n%s%n%b' HEAD > "$S/cherry_pick_commit_msg.txt"
grep 'cherry picked from commit' "$S/cherry_pick_commit_msg.txt" || { say "FATAL: -x trailer missing"; exit 49; }
NF=$(git show --name-only --format= HEAD | grep -c .)
say "files in commit: $NF (expect 15 = 32730's 16 minus byte-identical tests/test-backend-ops.cpp)"
[ "$NF" = "15" ] || { say "FATAL: commit file count wrong"; git show --stat HEAD | head -60; exit 49; }
say "rev-list HEAD: $(git rev-list --count HEAD) (expect 12979 = 12978 + 1 stage2 commit)"

say "=== 4. match table: 32730 added INSTANCE lines -> dropped / adopted (review 4.2 / F-09) ==="
{
  echo "# stage2 deletion match table (F-09 grounded on the REAL diff, not the point-D name list)"
  echo "## upstream 32730 added GROUPED_GEMM_ESIMD_INSTANCE lines (git show ${SHA:0:9} -- fused-gemm-esimd.cpp | grep '^+GROUPED'):"
  git show "$SHA" -- ggml/src/ggml-sycl/fused-gemm-esimd.cpp | grep -E '^\+GROUPED_GEMM_ESIMD_INSTANCE\(' | sed 's/^+//' | nl
  echo "## DROPPED 12 (point-D deleted types among the added lines):"
  for t in block_q4_1 block_q5_0 block_q5_1 block_q1_0 block_q2_0 block_mxfp4 block_nvfp4 block_iq2_xxs block_iq2_xs block_iq2_s block_iq1_s block_iq1_m; do
    hit=$(grep -c "GROUPED_GEMM_ESIMD_INSTANCE($t)" ggml/src/ggml-sycl/fused-gemm-esimd.cpp || true)
    printf '  %-16s present_after=%s (expect 0)\n' "$t" "$hit"
  done
  echo "## ADOPTED (surviving types; q4_0=KV, half, bfloat16 re-measured at :1779 - F-09 window was :1765-1778):"
  grep -n 'GROUPED_GEMM_ESIMD_INSTANCE(block_q4_0)\|GROUPED_GEMM_ESIMD_INSTANCE(sycl::half)\|GROUPED_GEMM_ESIMD_INSTANCE(sycl::ext::oneapi::bfloat16)' ggml/src/ggml-sycl/fused-gemm-esimd.cpp
  echo "## EXISTING 10 formats still instantiated (survival side of the checklist, F-09 incl. iq3_xxs/q2_K):"
  grep -n 'GROUPED_GEMM_ESIMD_INSTANCE(block_' ggml/src/ggml-sycl/fused-gemm-esimd.cpp
  echo "## revival greps on ADDED lines of the stage2 diff (all expect 0 hits):"
  git diff "$TIP..HEAD" | grep -E '^\+GROUPED_GEMM_ESIMD_INSTANCE\((block_q4_1|block_q5_0|block_q5_1|block_q1_0|block_q2_0|block_mxfp4|block_nvfp4|block_iq2_xxs|block_iq2_xs|block_iq2_s|block_iq1_s|block_iq1_m)\)' || echo "  dropped-12 INSTANCE revival: 0 hits"
  git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/convert.cpp | grep -E '^\+.*case GGML_TYPE_(IQ1_|IQ2_)' || echo "  convert.cpp dequant-table IQ1/IQ2 case additions: 0 hits"
  awk '/^void ggml_sycl_op_mul_mat_vec_q\(/,/^}$/' ggml/src/ggml-sycl/mmvq.cpp | grep -E 'case GGML_TYPE_(IQ1_|IQ2_)' || echo "  mmvq.cpp main op switch IQ1/IQ2 cases: 0 hits"
  echo "## tests file vs stage1 (expect byte-identical, 0 diff lines):"
  git diff "$TIP..HEAD" -- tests/test-backend-ops.cpp | wc -l
  echo "## deleted-OP revival grep inherited from stage1 (expect 0 hits):"
  git diff "$TIP..HEAD" | grep -E '^\+.*(TIMESTEP_EMBEDDING|RWKV_WKV|GATED_LINEAR_ATTN|POOL_2D|POOL_1D|CROSS_ENTROPY|pool\.hpp|cross_entropy_loss\.hpp)' || echo "  0 hits"
  echo "## fattn added lines (continuity of F-11(a), expect 0):"
  git diff "$TIP..HEAD" | grep -cE '^\+.*fattn' || echo "  0 hits"
  echo "## per-file added-line mentions of dropped type names (for S5-07 transparency; NOT dispatch tables):"
  for f in $(git diff --name-only "$TIP..HEAD"); do
    n=$(git diff "$TIP..HEAD" -- "$f" | grep -E '^\+' | grep -icE 'iq1_s|iq1_m|iq2_xxs|iq2_xs|iq2_s|mxfp4|nvfp4|q1_0|q2_0|q4_1|q5_0|q5_1' || true)
    echo "  $n  $f"
  done
  echo "## stage1 files NOT touched by 32730 (expect: xmx-compat/esimd absent from changed list):"
  git diff --name-only "$TIP..HEAD" | grep -E 'xmx-compat|esimd\.hpp' || echo "  absent"
  echo "## xmx-compat.hpp byte identity vs S5-04 handoff (expect 3a8342f731d6dd103d44d48df5870b9518fffc827224b2edfb0f3a6d807211c9):"
  sha256sum ggml/src/ggml-sycl/xmx-compat.hpp
  echo "## LOCAL-ONLY 5 externs survival in common.hpp:"
  grep -n 'g_ggml_sycl_fa_dpas_sg8\|g_ggml_sycl_dpas_gemm\|g_ggml_sycl_xmx_sg8\b\|g_ggml_sycl_xmx_sg8_grf\|g_ggml_sycl_fa_sg8_probe' ggml/src/ggml-sycl/common.hpp | grep extern
  echo "## D9 non-inclusion greps (all expect 0 / absent):"
  grep -rc 'GROUPED_GEMM_ESIMD_NW' ggml/src/ggml-sycl/ | grep -v ':0' || echo "  _ESIMD_NW: 0 tree-wide"
  ls ggml/src/ggml-sycl/fused-gemm-esimd-xe2.cpp 2>&1 | grep -q 'No such' && echo "  fused-gemm-esimd-xe2.cpp absent"
  echo "## conflict marker residue tree-wide (git grep, expect no output):"
  git grep -n '^<<<<<<< ' || echo "  0 hits"
} 2>&1 | tee "$S/postpick_checks.txt"

say "=== 5. numstat + applied diffs ==="
{ echo "--- numstat $TIP..HEAD ---"; git diff --numstat "$TIP..HEAD"; echo "--- stat ---"; git diff --stat "$TIP..HEAD" | tail -1; } | tee "$S/cherry_pick_apply_numstat.txt"
git diff "$TIP..HEAD" > "$S/applied_full.diff"; wc -l "$S/applied_full.diff"
git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/fused-gemm-esimd.cpp > "$S/applied_fused-gemm-esimd.diff"
git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/ggml-sycl.cpp > "$S/applied_ggml-sycl.cpp.diff"
say "=== PHASE A2 DONE (commit $CP) ==="
