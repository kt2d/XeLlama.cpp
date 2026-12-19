#!/bin/bash
# S5-08 Phase A2.5: opt-in invariance machine checks (acceptance 3; GPU not started, per step
# definition "GPU は起動しない"). Source 突合 + arithmetic + structure greps only; the runtime
# counterpart of this battery is S5-10 窓A A4-vs-A1 (design-memo 7 腕表: same-sha content =
# env 未設定で baseline 同経路).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s508
SHA=d6affb538d63b02a8d7166b8a0ff3a1add18d522
TIP=e2a32859139e80a43042838fe6f9cc8f7fdb6062
cd "$R"
{
echo "# S5-08 opt-in invariance battery (stage3 tip $(git rev-parse HEAD), parent $TIP)"
echo "## 1. env gate defaults measured in the stage3 tree:"
grep -n 'ggml_sycl_get_env("GGML_SYCL_LIGHTNING_INDEXER", 0);' ggml/src/ggml-sycl/ggml-sycl.cpp | sed 's/^/  /'
grep -n 'GGML_SYCL_LIGHTNING_INDEXER_XMX_TYPES_DEFAULT = 7' ggml/src/ggml-sycl/common.hpp | sed 's/^/  /'
grep -n 'ggml_sycl_get_env("GGML_SYCL_LIGHTNING_INDEXER_XMX_TYPES", GGML_SYCL_LIGHTNING_INDEXER_XMX_TYPES_DEFAULT);' ggml/src/ggml-sycl/ggml-sycl.cpp | sed 's/^/  /'
grep -n 'ggml_sycl_get_env("GGML_SYCL_LIGHTNING_INDEXER_XMX_SHAPES", GGML_SYCL_XMX_GATHER_SHAPES_DEFAULT);' ggml/src/ggml-sycl/ggml-sycl.cpp | sed 's/^/  /'
grep -n 'GGML_SYCL_XMX_GATHER_SHAPES_DEFAULT = 0xff' ggml/src/ggml-sycl/common.hpp | sed 's/^/  /'
echo "## 2. entry gate is the single door: g_ggml_sycl_lightning_indexer use sites (stage3):"
grep -n 'g_ggml_sycl_lightning_indexer' ggml/src/ggml-sycl/lightning-indexer.cpp | sed 's/^/  /'
echo "##    (stage2 had NO gate at all: variable absent; op ran the f32 kernel unconditionally:)"
git show "$TIP:ggml/src/ggml-sycl/lightning-indexer.cpp" | grep -c 'g_ggml_sycl_lightning_indexer' | sed 's/^/  stage2 use-site count: /'
echo "## 3. fast/XMX call sites are INSIDE the gated block (gate line + context):"
G=$(grep -n 'if (g_ggml_sycl_lightning_indexer && aligned && small_shape)' ggml/src/ggml-sycl/lightning-indexer.cpp | cut -d: -f1)
awk -v g="$G" 'NR>=g && NR<=g+20 {printf "  %d: %s\n", NR, $0}' ggml/src/ggml-sycl/lightning-indexer.cpp
echo "## 4. fallback path identity vs stage2 (the only non-gated code #31313 touched):"
echo "##    launcher body diff (stage2 -> stage3) is chunking ONLY (row0/n_launch/static_assert/const):"
diff <(git show "$TIP:ggml/src/ggml-sycl/lightning-indexer.cpp" | sed -n '/^static void lightning_indexer_f32_sycl(/,/^}/p') \
     <(sed -n '/^static void lightning_indexer_f32_sycl(/,/^}/p' ggml/src/ggml-sycl/lightning-indexer.cpp) \
  | grep -E '^[-<>]' || echo "  (no diff)"
echo "##    arithmetic: stage2 could only launch nd_range with global_size <= INT32_MAX;"
echo "##    BLOCK_SIZE=4*WARP_SIZE=128 => stage2-runnable n_rows <= 2147483647/128 = 16777215."
echo "##    LI_F32_MAX_ROWS = INT32_MAX/128*4 = $(python3 -c 'print(2147483647//128*4)') >= that bound"
echo "##    => every shape stage2 executed ran (and runs) in ONE chunk with row0=0: row = 0 + ir/LANES"
echo "##       is the stage2 expression; kernel predicate unchanged. Fallback is launch-identical."
echo "## 5. production env set contains no indexer opt-in (premise-sheet §現在の本番前提 / design-memo 7 env 8 変数):"
echo "  GGML_SYCL_SPARSE_FA / FA_DPAS_SG8 / SPARSE_FA_PREFILL / FA_ONEDNN / DPAS_GEMM / SLOTS_DEBUG / DFLASH_DEV / ZES_ENABLE_SYSMAN - LIGHTNING_INDEXER not present"
echo "## 6. INFO dump will print the three gate values at backend init (readable evidence in S5-10 logs):"
grep -n 'GGML_LOG_INFO("  GGML_SYCL_LIGHTNING_INDEXER' ggml/src/ggml-sycl/ggml-sycl.cpp | sed 's/^/  /'
echo "## 7. docs default line (upstream's own statement of opt-in):"
grep -n 'GGML_SYCL_LIGHTNING_INDEXER | 0 (default) or 1' docs/backend/SYCL.md | sed 's/^/  /'
echo "## 8. GPU probe deferred on purpose: the env dump lives in SYCL device init; the step forbids"
echo "##    GPU use. Machine-readable substitute = sections 1-6 above + S5-10 A4 (p005s3, env 未設定)"
echo "##    greedy/needle 一致 vs A1 per design-memo 7 (the behavior-level 裏付け the memo promises)."
} > "$S/opt_in_invariance.txt" 2>&1
cat "$S/opt_in_invariance.txt"
