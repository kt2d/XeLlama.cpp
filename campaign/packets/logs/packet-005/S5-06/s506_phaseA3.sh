#!/bin/bash
# S5-06 Phase A3: the link failure of p005s2 attempt 1 showed the 12 dropped INSTANCE types are
# still *referenced* from fused-gemm.cpp:1173 through the compile-time existence trait
# ggml_sycl_grouped_gemm_esimd_has<> (fused-gemm-esimd.hpp hunk adds exactly the same 15 types
# as the INSTANCE lines). Fix per deletion-side priority: drop the same 12 entries from the
# trait (keep adopted q4_0 + half + bfloat16). `if constexpr` then elides the esimd calls and
# fused-gemm.cpp:1293 `covered = ...has<type>` correctly reports them uncovered (joint_matrix
# fallback). Amend into the cherry-pick commit (message + -x trailer unchanged).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s506
SHA=6e782a1e679bc9dcc1d9ea65b0f97baa97666008
TIP=d54627ec77cd28559501e154f2e8a97f0add906c
BADCP=980f9bbeae85726c9c8dd2f39ae5674e28c4fe6c
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
[ "$(git branch --show-current)" = p005-xmx ] || { say "FATAL: branch"; exit 44; }
[ "$(git rev-parse HEAD)" = "$BADCP" ] || { say "FATAL: HEAD not the commit to amend"; exit 44; }

say "=== 1. record + preserve failed build artifacts (attempt 1, link fail) ==="
{
  echo "# p005s2 attempt 1 (pre-trait-fix): FULL build reached 79% then LINK failure"
  echo "# undefined references: ggml_sycl_grouped_gemm_esimd<{12 dropped types}, T, NW>"
  echo "# failing consumers: fused-gemm.cpp:1170-1173 (if constexpr has<> gate) + :1293 covered query"
  echo "undefined ref count: $(grep -c 'undefined reference to' p005s2-build.log)"
  echo "undefined types touched:"
  grep -o "undefined reference to \`bool ggml_sycl_grouped_gemm_esimd<[a-z_0-9:]*" p005s2-build.log | sed 's/.*esimd<//' | sort | uniq -c
  sha256sum p005s2-configure.log p005s2-build.log
} > "$S/linkfail_attempt1.txt" 2>&1
cat "$S/linkfail_attempt1.txt"
mv p005s2-configure.log p005s2-configure-attempt1.log
mv p005s2-build.log p005s2-build-attempt1-linkfail.log
rm -rf p005s2
say "failed build dir p005s2 removed (logs preserved with -attempt1 suffix)"

say "=== 2. trait fix in fused-gemm-esimd.hpp (drop the same 12; keep q4_0/half/bfloat16) ==="
python3 - <<'PY'
p = "ggml/src/ggml-sycl/fused-gemm-esimd.hpp"
drop = ["block_q4_1","block_q5_0","block_q5_1","block_q1_0","block_q2_0",
        "block_mxfp4","block_nvfp4","block_iq2_xxs","block_iq2_xs","block_iq2_s",
        "block_iq1_s","block_iq1_m"]
lines = open(p).read().split('\n')
keep, removed = [], 0
for ln in lines:
    t = ln.strip()
    hit = any(t == f"std::is_same_v<block_q_t, {b}> ||" for b in drop)
    if hit:
        removed += 1
        continue
    keep.append(ln)
assert removed == 12, f"removed {removed} != 12"
open(p, 'w').write('\n'.join(keep))
print(f"trait: dropped {removed} entries")
PY
gre=$?
[ $gre -eq 0 ] || { say "FATAL trait fix"; exit 47; }
sed -n '13,25p' ggml/src/ggml-sycl/fused-gemm-esimd.hpp | tee "$S/trait_after_fix.txt"
grep -c 'block_q4_1\|block_q1_0\|block_q2_0\|block_q5_0\|block_q5_1\|block_mxfp4\|block_nvfp4\|block_iq2_xxs\|block_iq2_xs\|block_iq2_s\|block_iq1_s\|block_iq1_m' ggml/src/ggml-sycl/fused-gemm-esimd.hpp | xargs -I{} echo "dropped-type mentions left in trait hpp (expect 0): {}"
git add ggml/src/ggml-sycl/fused-gemm-esimd.hpp

say "=== 3. amend cherry-pick commit (message + -x trailer preserved) ==="
git commit -q --amend --no-edit
CP=$(git rev-parse HEAD)
say "AMENDED CHERRY-PICK COMMIT: $CP (was $BADCP)"
git log -1 --format='%H%n%s%n%b' HEAD > "$S/cherry_pick_commit_msg.txt"
grep 'cherry picked from commit' "$S/cherry_pick_commit_msg.txt" || { say "FATAL: -x trailer lost"; exit 49; }
NF=$(git show --name-only --format= HEAD | grep -c .)
say "files in commit: $NF (expect 15)"
[ "$NF" = "15" ] || exit 49
say "rev-list HEAD: $(git rev-list --count HEAD) (expect 12979)"

say "=== 4. re-run post-checks on the final commit (regenerates postpick_checks.txt) ==="
{
  echo "# regenerated at Phase A3 (trait fix amended into $CP); supersedes the A2 snapshot"
  echo "## upstream 32730 added GROUPED_GEMM_ESIMD_INSTANCE lines (15):"
  git show "$SHA" -- ggml/src/ggml-sycl/fused-gemm-esimd.cpp | grep -E '^\+GROUPED_GEMM_ESIMD_INSTANCE\(' | sed 's/^+//' | nl
  echo "## DROPPED 12 (present_after must be 0 in BOTH INSTANCE list and has<> trait):"
  for t in block_q4_1 block_q5_0 block_q5_1 block_q1_0 block_q2_0 block_mxfp4 block_nvfp4 block_iq2_xxs block_iq2_xs block_iq2_s block_iq1_s block_iq1_m; do
    hit=$(grep -c "GROUPED_GEMM_ESIMD_INSTANCE($t)\|is_same_v<block_q_t, $t>" ggml/src/ggml-sycl/fused-gemm-esimd.cpp ggml/src/ggml-sycl/fused-gemm-esimd.hpp | awk -F: '{s+=$2} END {print s}')
    printf '  %-16s present_after=%s (expect 0)\n' "$t" "$hit"
  done
  echo "## ADOPTED 3 (q4_0 + half + bfloat16, INSTANCE and trait):"
  grep -n 'GROUPED_GEMM_ESIMD_INSTANCE(block_q4_0)\|GROUPED_GEMM_ESIMD_INSTANCE(sycl::half)\|GROUPED_GEMM_ESIMD_INSTANCE(sycl::ext::oneapi::bfloat16)' ggml/src/ggml-sycl/fused-gemm-esimd.cpp
  grep -n 'is_same_v<block_q_t, block_q4_0>\|is_same_v<block_q_t, sycl::half>\|is_same_v<block_q_t, sycl::ext::oneapi::bfloat16>' ggml/src/ggml-sycl/fused-gemm-esimd.hpp
  echo "## EXISTING 10 formats still instantiated (F-09 survival side incl. iq3_xxs/q2_K):"
  grep -n 'GROUPED_GEMM_ESIMD_INSTANCE(block_' ggml/src/ggml-sycl/fused-gemm-esimd.cpp
  echo "## revival greps on ADDED lines (all expect 0 hits):"
  git diff "$TIP..HEAD" | grep -E '^\+GROUPED_GEMM_ESIMD_INSTANCE\((block_q4_1|block_q5_0|block_q5_1|block_q1_0|block_q2_0|block_mxfp4|block_nvfp4|block_iq2_xxs|block_iq2_xs|block_iq2_s|block_iq1_s|block_iq1_m)\)' || echo "  dropped-12 INSTANCE revival: 0 hits"
  git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/fused-gemm-esimd.hpp | grep -E '^\+.*is_same_v<block_q_t, (block_q4_1|block_q5_0|block_q5_1|block_q1_0|block_q2_0|block_mxfp4|block_nvfp4|block_iq2_xxs|block_iq2_xs|block_iq2_s|block_iq1_s|block_iq1_m)>' || echo "  dropped-12 trait-entry revival: 0 hits"
  git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/convert.cpp | grep -E '^\+.*case GGML_TYPE_(IQ1_|IQ2_)' || echo "  convert.cpp dequant-table IQ1/IQ2 case additions: 0 hits"
  awk '/^void ggml_sycl_op_mul_mat_vec_q\(/,/^}$/' ggml/src/ggml-sycl/mmvq.cpp | grep -E 'case GGML_TYPE_(IQ1_|IQ2_)' || echo "  mmvq.cpp main op switch IQ1/IQ2 cases: 0 hits"
  echo "## tests file vs stage1 (expect 0 diff lines):"
  git diff "$TIP..HEAD" -- tests/test-backend-ops.cpp | wc -l
  echo "## deleted-OP revival grep inherited from stage1 (expect 0 hits):"
  git diff "$TIP..HEAD" | grep -E '^\+.*(TIMESTEP_EMBEDDING|RWKV_WKV|GATED_LINEAR_ATTN|POOL_2D|POOL_1D|CROSS_ENTROPY|pool\.hpp|cross_entropy_loss\.hpp)' || echo "  0 hits"
  echo "## fattn added lines (continuity F-11(a), expect 0):"
  git diff "$TIP..HEAD" | grep -cE '^\+.*fattn' || echo "  0 hits"
  echo "## per-file added-line mentions of dropped type names (S5-07 transparency):"
  for f in $(git diff --name-only "$TIP..HEAD"); do
    n=$(git diff "$TIP..HEAD" -- "$f" | grep -E '^\+' | grep -icE 'iq1_s|iq1_m|iq2_xxs|iq2_xs|iq2_s|mxfp4|nvfp4|q1_0|q2_0|q4_1|q5_0|q5_1' || true)
    echo "  $n  $f"
  done
  echo "## xmx-compat.hpp sha (expect 3a8342f731d6dd103d44d48df5870b9518fffc827224b2edfb0f3a6d807211c9):"
  sha256sum ggml/src/ggml-sycl/xmx-compat.hpp
  echo "## LOCAL-ONLY 5 externs survival:"
  grep -n 'g_ggml_sycl_fa_dpas_sg8\|g_ggml_sycl_dpas_gemm\|g_ggml_sycl_xmx_sg8\b\|g_ggml_sycl_xmx_sg8_grf\|g_ggml_sycl_fa_sg8_probe' ggml/src/ggml-sycl/common.hpp | grep extern
  echo "## D9 non-inclusion (expect 0 / absent):"
  grep -rc 'GROUPED_GEMM_ESIMD_NW' ggml/src/ggml-sycl/ | grep -v ':0' || echo "  _ESIMD_NW: 0 tree-wide"
  ls ggml/src/ggml-sycl/fused-gemm-esimd-xe2.cpp 2>&1 | grep -q 'No such' && echo "  fused-gemm-esimd-xe2.cpp absent"
  echo "## conflict marker residue tree-wide:"
  git grep -n '^<<<<<<< ' || echo "  0 hits"
} 2>&1 | tee "$S/postpick_checks.txt"

say "=== 5. regenerate applied diffs + numstat ==="
{ echo "--- numstat $TIP..HEAD ---"; git diff --numstat "$TIP..HEAD"; echo "--- stat ---"; git diff --stat "$TIP..HEAD" | tail -1; } | tee "$S/cherry_pick_apply_numstat.txt"
git diff "$TIP..HEAD" > "$S/applied_full.diff"; wc -l "$S/applied_full.diff"
git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/fused-gemm-esimd.cpp > "$S/applied_fused-gemm-esimd.diff"
git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/fused-gemm-esimd.hpp > "$S/applied_fused-gemm-esimd.hpp.diff"
git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/ggml-sycl.cpp > "$S/applied_ggml-sycl.cpp.diff"
say "=== PHASE A3 DONE (amended commit $CP) ==="
