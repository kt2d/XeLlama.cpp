#!/bin/bash
# S5-08 Phase A4: postpick checks + applied diffs, run standalone after A2.
# (A2 sections 4/9 hit a bash quoting bug (missing closing quote in awk program,
# s2= line) AFTER the commit was created; A2 fixed, checks executed here - recovery_log.txt)
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s508
SHA=d6affb538d63b02a8d7166b8a0ff3a1add18d522
TIP=e2a32859139e80a43042838fe6f9cc8f7fdb6062
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
CP=$(git rev-parse HEAD)
say "=== 4. postpick checks (externs survival / revival greps / CR-06-01 / D9 / markers / include chain) ==="
{
  echo "# S5-08 postpick checks @ $CP (parent $TIP)"
  echo "## 1. LOCAL-ONLY 5 externs survival in common.hpp after UNION (expect all 5):"
  grep -n 'extern int g_ggml_sycl_\(fa_dpas_sg8\|dpas_gemm\|xmx_sg8\b\|xmx_sg8_grf\|fa_sg8_probe\);' ggml/src/ggml-sycl/common.hpp
  echo "## upstream lightning-indexer block co-existing (entry extern + enum + defaults):"
  grep -n 'g_ggml_sycl_lightning_indexer\|GGML_SYCL_LIGHTNING_INDEXER_XMX_TYPES_DEFAULT' ggml/src/ggml-sycl/common.hpp
  echo "## ggml-sycl.cpp: 5 LOCAL-ONLY definitions + 3 indexer definitions co-existing (union x3 sites):"
  grep -cn 'int g_ggml_sycl_fa_dpas_sg8 = 0;\|int g_ggml_sycl_dpas_gemm = 1;\|int g_ggml_sycl_xmx_sg8 = 0;\|int g_ggml_sycl_xmx_sg8_grf = 128;\|int g_ggml_sycl_fa_sg8_probe = 0;' ggml/src/ggml-sycl/ggml-sycl.cpp
  grep -n 'int g_ggml_sycl_lightning_indexer = 0;' ggml/src/ggml-sycl/ggml-sycl.cpp
  echo "## deleted-type names in added lines OUTSIDE common.hpp comments: per-file counts (transparency, not revival):"
  for f in $(git diff --name-only "$TIP..HEAD"); do
    n=$(git diff "$TIP..HEAD" -- "$f" | grep -E '^\+' | grep -icE 'iq1_s|iq1_m|iq2_xxs|iq2_xs|iq2_s|mxfp4|nvfp4|q1_0|q2_0|q4_1|q5_0|q5_1' || true)
    echo "  $n  $f"
  done
  echo "## 2. revival greps on ADDED lines (5 defined axes + inherited; all expect 0 hits):"
  git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/convert.cpp | grep -E '^\+.*case GGML_TYPE_(IQ1_|IQ2_)' || echo "  convert dequant-table IQ1/IQ2 case additions: 0 (file untouched by 31313)"
  awk '/^void ggml_sycl_op_mul_mat_vec_q\(/,/^}$/' ggml/src/ggml-sycl/mmvq.cpp | grep -E 'case GGML_TYPE_(IQ1_|IQ2_)' || echo "  mmvq main op switch IQ1/IQ2 cases: 0 (file untouched)"
  git diff "$TIP..HEAD" -- tests/test-backend-ops.cpp | grep -E '^\+' | grep -iE 'iq1_|iq2_|mxfp4|nvfp4|GGML_TYPE_Q1_0|GGML_TYPE_Q2_0\b|GGML_TYPE_Q4_1|GGML_TYPE_Q5_0|GGML_TYPE_Q5_1' || echo "  tests added-line deleted-type tokens: 0"
  git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/fused-gemm-esimd.cpp ggml/src/ggml-sycl/fused-gemm-esimd.hpp | grep -cE '^\+' | sed 's/^/  fused-gemm-esimd.* added lines (expect 0): /'
  git diff "$TIP..HEAD" | grep -E '^\+.*(TIMESTEP_EMBEDDING|RWKV_WKV|GATED_LINEAR_ATTN|POOL_2D|POOL_1D|CROSS_ENTROPY|pool\.hpp|cross_entropy_loss\.hpp)' || echo "  deleted-OP revival: 0 hits"
  git diff "$TIP..HEAD" | grep -cE '^\+.*fattn' | sed 's/^/  fattn added lines (F-11(a) continuity, expect 0): /'
  echo "## conflict marker residue tree-wide (anchored; expect none):"
  git grep -n '^<<<<<<< \|^>>>>>>> ' || echo "  none"
  echo "## 3. CR-06-01 progression check (review 4.2, 1-line depth):"
  s2=$(git show "$TIP:ggml/src/ggml-sycl/fused-gemm.cpp" | awk '/^template <typename F> static bool fg_visit_type/,/^}$/' | grep -c 'case GGML_TYPE_')
  s3=$(awk '/^template <typename F> static bool fg_visit_type/,/^}$/' ggml/src/ggml-sycl/fused-gemm.cpp | grep -c 'case GGML_TYPE_')
  echo "  fg_visit_type case count: stage2=$s2 stage3=$s3 (expect equal; case SET identical if equal - body diff below must be empty)"
  diff <(git show "$TIP:ggml/src/ggml-sycl/fused-gemm.cpp" | awk '/^template <typename F> static bool fg_visit_type/,/^}$/') <(awk '/^template <typename F> static bool fg_visit_type/,/^}$/' ggml/src/ggml-sycl/fused-gemm.cpp) && echo "  fg_visit_type body: IDENTICAL (no CR-06-01 progression)"
  echo "  xmx_gather_type_enabled: common.hpp bit defs & inline fn changed by 31313? (context below must show only the 'see xmx.hpp' comment line + indexer externs):"
  git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/common.hpp | grep -E '^[-+]' | grep -v '^[-+][-+]'
  echo "## 4. xmx.hpp new-file byte identity (expect 3914bab2e55114438f813ff669169f8a9df7f3c9ac22fd619419ede93e5b604a = upstream object):"
  sha256sum ggml/src/ggml-sycl/xmx.hpp
  echo "  upstream object: $(git show d6affb538:ggml/src/ggml-sycl/xmx.hpp | sha256sum | cut -d' ' -f1)"
  echo "## 5. include chain survival (acceptance: xmx.hpp -> xmx-compat.hpp; layout.hpp edge):"
  grep -n '#include "xmx-compat.hpp"' ggml/src/ggml-sycl/xmx.hpp
  grep -n '#include "layout.hpp"' ggml/src/ggml-sycl/fused-gemm.hpp
  grep -rn '#include "xmx.hpp"' ggml/src/ggml-sycl/ | grep -v xmx-compat
  echo "## 6. combo machinery relocated not deleted (design-memo 4):"
  grep -n 'FG_AOT_SG\|XMX_AOT_SG' ggml/src/ggml-sycl/fused-gemm.hpp
  grep -c 'XMX_N_COMBOS' ggml/src/ggml-sycl/xmx.hpp | sed 's/^/  xmx.hpp XMX_N_COMBOS mentions: /'
  grep -n 'xmx_pick_combo\|xmx_visit_combo\|xmx_built' ggml/src/ggml-sycl/fused-gemm.cpp | head -5
  echo "## 7. D9 non-inclusion greps (all expect 0 / absent):"
  grep -rc 'GROUPED_GEMM_ESIMD_NW' ggml/src/ggml-sycl/ | grep -v ':0' || echo "  _ESIMD_NW: 0 tree-wide"
  ls ggml/src/ggml-sycl/fused-gemm-esimd-xe2.cpp 2>&1 | grep -q 'No such' && echo "  fused-gemm-esimd-xe2.cpp absent (xe2 split TU not imported)"
  echo "  W8 word hits in ggml/src/ggml-sycl/: $(grep -rnw 'W8' ggml/src/ggml-sycl/ | wc -l)"
  echo "## 8. opt-in gate defaults (source 突合; full battery in opt_in_invariance.txt):"
  grep -n 'ggml_sycl_get_env("GGML_SYCL_LIGHTNING_INDEXER", 0)' ggml/src/ggml-sycl/ggml-sycl.cpp
  grep -n 'XMX_TYPES_DEFAULT = 7' ggml/src/ggml-sycl/common.hpp
  grep -n 'if (g_ggml_sycl_lightning_indexer && aligned && small_shape)' ggml/src/ggml-sycl/lightning-indexer.cpp
} 2>&1 | tee "$S/postpick_checks.txt"

say "=== 9. numstat + applied diffs + sha for dry-run cross-check ==="
{
  echo "--- upstream d6affb538 numstat ---"; git diff --numstat d6affb538^..d6affb538
  echo "--- applied $TIP..HEAD numstat ---"; git diff --numstat "$TIP..HEAD"
  echo "--- stat tail ---"; git diff --stat "$TIP..HEAD" | tail -1
} | tee "$S/cherry_pick_apply_numstat.txt"
git diff "$TIP..HEAD" > "$S/applied_full.diff"
wc -l "$S/applied_full.diff"
say "applied diff sha256: $(sha256sum "$S/applied_full.diff" | cut -d' ' -f1) (workspace dry-run prediction: 2ae98e1b513a7100dc6be6deebbd49aeaf19c15a62c635081facf4b9a481c033)"
git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/ggml-sycl.cpp > "$S/applied_ggml-sycl.cpp.diff"
git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/common.hpp > "$S/applied_common.hpp.diff"
git diff "$TIP..HEAD" -- ggml/src/ggml-sycl/fused-gemm.cpp > "$S/applied_fused-gemm.cpp.diff"
say "=== PHASE A2 DONE (commit $CP) ==="
