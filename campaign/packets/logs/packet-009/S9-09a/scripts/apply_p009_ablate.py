#!/usr/bin/env python3
# [TAG_P009_ABLATE] packet-009 S9-09a: apply the pure-additive ablation-instrument hunks
# to ggml/src/ggml-sycl/ggml-sycl.cpp in the p009-ablate worktree (branch tip is
# p009-probe@2449a2a23, i.e. the p008-fa-meas file WITH the 5 TAG_P009 hooks already
# committed - this patcher is applied ON TOP and anchors on that exact state; base
# identity was re-derived locally 2026-12-20: git show d29ab46d5:... + apply_p009.py
# reproduces the Arc wt-p009probe file byte-for-byte, sha256 2fe94744...).
#
# Fails CLOSED: any anchor that is missing or non-unique aborts with rc!=0 BEFORE any
# write (the file is only written if every hunk matched exactly once). Refuses to
# double-apply. Pure addition: the deletion budget is ZERO lines (the p008 probe tail
# already sits in a branch, so the 6 ablation columns insert ahead of it additively -
# no header-literal/format/args tail rewrite is needed, unlike p007-ablate's -3).
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "ggml/src/ggml-sycl/ggml-sycl.cpp"

src = open(PATH, encoding="utf-8").read()
if "TAG_P009_ABLATE" in src:
    sys.exit("already patched (TAG_P009_ABLATE present) - refusing to double-apply")
if "TAG_P009" not in src:
    sys.exit("p009-probe hooks (TAG_P009) absent - apply on p009-probe@2449a2a23, not its parent")

HUNKS = [
    # A1: include (after the p009 probe include)
    (
        '#include "ggml-sycl/p009_probe.hpp"            // [TAG_P009] packet-009 S9-04 sub-label stream + single skip gate (header-only) [MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY]\n',
        '#include "ggml-sycl/p009_probe.hpp"            // [TAG_P009] packet-009 S9-04 sub-label stream + single skip gate (header-only) [MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY]\n'
        '#include "ggml-sycl/p009_ablate.hpp"           // [TAG_P009_ABLATE] packet-009 S9-09a class ablation mask (header-only) [MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY]\n',
    ),
    # A2: fail-CLOSED env validation right after the p009 one (tripwire order: p007_*
    #     tripwire inside p009_probe::startup_check fires FIRST, inherited unchanged)
    (
        "        p009_probe::startup_check();\n",
        "        p009_probe::startup_check();\n"
        "        // [TAG_P009_ABLATE] validate P009_ABLATE here too, once per process, before\n"
        "        // any graph runs: invalid value / missing census / P009_SKIP co-mount ->\n"
        "        // CONFIG ERROR banner + abort (fail-CLOSED, rc=134). Unset/empty = silent OFF.\n"
        "        p009_ablate::startup_check();\n",
    ),
    # A3: census run struct: dispatch-level skip counters (mirrors p007-ablate S7-05)
    (
        "        uint64_t n_rope = 0;                            // informational: ROPE count (a member of CLS_OTHER), for the residual disclosure\n",
        "        uint64_t n_rope = 0;                            // informational: ROPE count (a member of CLS_OTHER), for the residual disclosure\n"
        "\n"
        "        // ---- [TAG_P009_ABLATE] MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY ----\n"
        "        // Dispatch-level skip counters: one increment per node whose dispatch iteration\n"
        "        // was skipped because its class is in the P009_ABLATE mask AND the B1 request\n"
        "        // boundary has passed. All zero unless the ablation is active AND skipped.\n"
        "        // n_cls stays the as-built prepass count (firing signature: abl_skip_<cls> > 0\n"
        "        // with the n_* columns unchanged - identical semantics to p007-ablate S7-06).\n"
        "        uint64_t abl_skip[p007_census2::CLS_COUNT] = {};\n",
    ),
    # A4: skip recorder, right before census end()
    (
        "    inline void end(run & r, ggml_backend_sycl_context * sycl_ctx) try {\n",
        "    // [TAG_P009_ABLATE] record one dispatch-iteration skip (observational: counts while\n"
        "    // the census writes rows; no-op when the census is off - same guard pattern as the\n"
        "    // S7-05 abl_skipped on p007-ablate).\n"
        "    inline void abl_skipped(run & r, int c) {\n"
        "        if (r.st != nullptr && c >= 0 && c < p007_census2::CLS_COUNT) {\n"
        "            r.abl_skip[c]++;\n"
        "        }\n"
        "    }\n"
        "\n"
        "    inline void end(run & r, ggml_backend_sycl_context * sycl_ctx) try {\n",
    ),
    # A5: census end hook - arm the ablation on the SAME B1 boundary signal as the
    #     p009 skip gate (request boundary, NOT rows_opened)
    (
        "        p009_probe::note_boundary(r.n_cls[p007_census2::CLS_IDX_TOPK]);\n",
        "        p009_probe::note_boundary(r.n_cls[p007_census2::CLS_IDX_TOPK]);\n"
        "        // [TAG_P009_ABLATE] same B1 request-boundary signal arms the ablation mask:\n"
        "        // nothing is skipped until the census has closed one row carrying a\n"
        "        // {LIGHTNING_INDEXER, TOP_K, TOP_K_MASK} node (load / warmup / replay /\n"
        "        // first-token graphs are structurally unskippable - R3 lesson).\n"
        "        p009_ablate::note_boundary(r.n_cls[p007_census2::CLS_IDX_TOPK]);\n",
    ),
    # A6: census header - 6 ablation columns BETWEEN row_kind and the p008 probe columns
    #     (anchor: the p008 base-header line; insertion is a pure block before the
    #     existing `if (p008_probe::armed())` branch, which already owns the newline)
    (
        '                       "cov_gap\\tn_rope\\trow_kind", s.out); // [TAG_P008_PROBE] trailing \\n moved to the probe branch (declared tail edit; probe OFF output bytes unchanged)\n',
        '                       "cov_gap\\tn_rope\\trow_kind", s.out); // [TAG_P008_PROBE] trailing \\n moved to the probe branch (declared tail edit; probe OFF output bytes unchanged)\n'
        "            // [TAG_P009_ABLATE] header: append the 6 ablation columns (mask bits +\n"
        "            // per-class skip counters) ONLY while the ablation is active. They sit\n"
        "            // between row_kind and the p008 probe columns, so with P009_ABLATE OFF the\n"
        "            // census header is byte-identical to p009-probe (53/64 cols); with ON +\n"
        "            // probe OFF the layout equals p007-ablate cols 54-59 (same names/bits).\n"
        "            if (p009_ablate::active()) {\n"
        '                std::fputs("\\tabl_mask\\tabl_skip_fa\\tabl_skip_idx_topk\\t"\n'
        '                           "abl_skip_gdn_conv\\tabl_skip_copy\\tabl_skip_small", s.out);\n'
        "            }\n",
    ),
    # A7: census row - the 6 ablation fields at the same position (anchor: the end of the
    #     base row fprintf; the p008 append/else-newline branch that follows is untouched)
    (
        "                     p007_cov_gap, r.n_rope, row_kind);\n",
        "                     p007_cov_gap, r.n_rope, row_kind);\n"
        "        // [TAG_P009_ABLATE] row: append the 6 ablation fields while active (order =\n"
        "        // the header block above). OFF -> rows byte-identical to p009-probe.\n"
        "        if (p009_ablate::active()) {\n"
        "            std::fprintf(s.out,\n"
        '                         "\\t%" PRId32 "\\t%" PRIu64 "\\t%" PRIu64 "\\t%" PRIu64 "\\t%" PRIu64 "\\t%" PRIu64,\n'
        "                         (int32_t) p009_ablate::bits(),\n"
        "                         r.abl_skip[p007_census2::CLS_FA],       r.abl_skip[p007_census2::CLS_IDX_TOPK],\n"
        "                         r.abl_skip[p007_census2::CLS_GDN_CONV],\n"
        "                         r.abl_skip[p007_census2::CLS_COPY],     r.abl_skip[p007_census2::CLS_SMALL]);\n"
        "        }\n",
    ),
    # A8: THE skip site - loop head, before the launch timer and ALL fusion matchers:
    #     identical position/semantics to p007-ablate (skip = kernel launch + fusion
    #     matcher probes), narrowed by the fa-only mask and the B1 gate.
    (
        "        // [TAG_P007_CENSUS2] per-iteration host launch timing, attributed to this head node's\n"
        "        // class; no-op unless the census is enabled (p006_census::launch_timer).\n"
        "        p006_census::launch_timer p007lt(p006c, node);\n",
        "        // [TAG_P009_ABLATE] MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY: the class\n"
        "        // ablation mask for the p009 lineage (W4/W5 ceilings, plan-007 §D4 semantics:\n"
        "        // \"what would this component cost if it were gone entirely\"). Skips the ENTIRE\n"
        "        // dispatch iteration (kernel launch + fusion matcher probes below) of nodes of\n"
        "        // an ablated census class - same site as p007-ablate, two extra gates: only fa\n"
        "        // can be in the mask (S9-09a ruling), and NOTHING fires before the B1 request\n"
        "        // boundary closes (load / warmup / replay protection; R3 lesson). FLASH_ATTN_EXT\n"
        "        // is neither head nor member of any fusion matcher in this tree, so the loop-head\n"
        "        // position cannot desync a partially matched pattern. OFF: two predictable loads\n"
        "        // per node, nothing skipped, nothing printed.\n"
        "        const int p009ab_cls = p009_ablate::skip_class(node);\n"
        "        if (p009ab_cls >= 0) {\n"
        "            p006_census::abl_skipped(p006c, p009ab_cls);\n"
        "            continue;\n"
        "        }\n"
        "\n"
        "        // [TAG_P007_CENSUS2] per-iteration host launch timing, attributed to this head node's\n"
        "        // class; no-op unless the census is enabled (p006_census::launch_timer).\n"
        "        p006_census::launch_timer p007lt(p006c, node);\n",
    ),
]

for i, (old, new) in enumerate(HUNKS, 1):
    n = src.count(old)
    if n != 1:
        sys.exit(f"HUNK A{i}: anchor found {n} times (need exactly 1) - aborting, file untouched")
    src = src.replace(old, new)

open(PATH, "w", encoding="utf-8").write(src)
print(f"applied {len(HUNKS)}/{len(HUNKS)} hunks to {PATH}")
