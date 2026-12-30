#!/usr/bin/env python3
# [TAG_P009] packet-009 S9-04: apply the pure-additive p009 instrumentation hunks to
# ggml/src/ggml-sycl/ggml-sycl.cpp inside the p009-probe worktree.
# Fails CLOSED: any anchor that is missing or non-unique aborts with rc=2 BEFORE any
# write (the file is only written if every hunk matched exactly once).
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "ggml/src/ggml-sycl/ggml-sycl.cpp"

src = open(PATH, encoding="utf-8").read()
if "TAG_P009" in src:
    sys.exit("already patched (TAG_P009 present) - refusing to double-apply")

HUNKS = [
    # H1: include (after the p008 probe include)
    (
        '#include "ggml-sycl/p008_fa_probe.hpp"         // [TAG_P008_PROBE] packet-008 FA probe glue (header-only) [MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY]\n',
        '#include "ggml-sycl/p008_fa_probe.hpp"         // [TAG_P008_PROBE] packet-008 FA probe glue (header-only) [MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY]\n'
        '#include "ggml-sycl/p009_probe.hpp"            // [TAG_P009] packet-009 S9-04 sub-label stream + single skip gate (header-only) [MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY]\n',
    ),
    # H2: fail-CLOSED env validation from ggml_check_sycl, right after the p008 one
    (
        "        p008_probe::startup_check();\n",
        "        p008_probe::startup_check();\n"
        "        // [TAG_P009] validate P009_CPY_SPLIT / P009_SKIP here, once per process,\n"
        "        // before any graph runs: invalid P009_* or a P007_* ablation env on this\n"
        "        // branch -> CONFIG ERROR banner + abort (fail-CLOSED, rc=134).\n"
        "        p009_probe::startup_check();\n",
    ),
    # H3: begin() scan hook (seq/dev already assigned; node loop follows)
    (
        "        sanitize(r.dev_name);\n",
        "        sanitize(r.dev_name);\n"
        "        // [TAG_P009] copy sub-label stream scan (returns immediately unless P009_CPY_SPLIT armed)\n"
        "        p009_probe::scan_graph(r.seq, r.dev, cgraph);\n",
    ),
    # H4: end() hooks right before the row fprintf: B1 boundary arming + flush of all
    #     P009_* lines of THIS seq (they therefore precede the census row in the stream;
    #     the census fflush below flushes the row after them)
    (
        "        std::fprintf(s.out,",
        "        // [TAG_P009] request-boundary marker (B1: first row containing a\n"
        "        // {LIGHTNING_INDEXER,TOP_K,TOP_K_MASK} node arms the skip gate from the\n"
        "        // NEXT dispatch on) + flush this row's sub-label/skip/self-check lines\n"
        "        // before the census row (order guarantee, S9-03C Q5).\n"
        "        p009_probe::note_boundary(r.n_cls[p007_census2::CLS_IDX_TOPK]);\n"
        "        p009_probe::flush_row(r.seq, (uint64_t) r.n_cpy, (uint64_t) r.n_get_rows,\n"
        "                              (uint64_t) r.n_cont);\n"
        "        std::fprintf(s.out,",
    ),
    # H5: THE single skip site: last filter before the compute launch, after every
    #     fusion/matching step, so fusion-consumed nodes are never seen by the gate.
    (
        "        bool ok = ggml_sycl_compute_forward(*sycl_ctx, node);\n",
        "        // [TAG_P009] packet-009 probe: the single skip gate. Returns false unless\n"
        "        // P009_SKIP=1 mode AND the B1 request boundary has passed AND a pattern\n"
        "        // fires (never GET_ROWS/SET_ROWS; see p009_probe.hpp). OFF -> byte-identical\n"
        "        // dispatch to p008-fa-meas.\n"
        "        if (p009_probe::skip_node(cgraph, i)) {\n"
        "            continue;\n"
        "        }\n"
        "\n"
        "        bool ok = ggml_sycl_compute_forward(*sycl_ctx, node);\n",
    ),
]

for i, (old, new) in enumerate(HUNKS, 1):
    n = src.count(old)
    if n != 1:
        sys.exit(f"HUNK H{i}: anchor found {n} times (need exactly 1) - aborting, file untouched")
    src = src.replace(old, new)

open(PATH, "w", encoding="utf-8").write(src)
print(f"applied 5/5 hunks to {PATH}")
