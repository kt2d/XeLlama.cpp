// [TAG_P009] packet-009 S9-04 measurement probe: copy sub-label stream + the single
// skip gate (K3/K5 instrumentation preconditions). Header-only, host-side only.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// Spec canon: campaign/packets/logs/packet-009/S9-03/analysis/probe_design.md (design)
//             + .workflow_doc/20_challenge.md SS.S9-03C (F-03 gate redesign, this file).
//
// What this is:
//   * P009_CPY_SPLIT=<path>  -> copy-sub-label stream: one prefixed line per copy-class
//     node (CPY / CONT / GET_ROWS) of every censused graph, written to <path>.
//     JOIN KEY: the line's seq == the census TSV column seq (column 1). Lines for a
//     row are flushed to <path> BEFORE the census row they belong to is written
//     (order guarantee: census close is fprintf row -> fflush -> rows++; the sub lines
//     are emitted earlier in the same end(), same thread, same seq, then fflushed).
//   * P009_SKIP=1|2          -> the single skip gate (skip_node()), legal only together
//     with P009_CPY_SPLIT (startup_check aborts otherwise). 1 = proven-safe level: only
//     pattern P1 fires. 2 = aggressive level: P1 + P2 + P3 fire (survival NOT proven at
//     source level - trial-budgeted per S9-03C Q3). OFF everywhere else: every entry
//     point below is one predictable load and return - dispatch behavior
//     byte-identical to p008-fa-meas.
//
// Skip gate (S9-03C F-03 redesign - request-boundary marker, NOT rows_opened):
//   Precondition B1 (skip-armed): the census has already closed a row with
//   n_cls[CLS_IDX_TOPK] > 0. That op set {LIGHTNING_INDEXER, TOP_K, TOP_K_MASK} is
//   drafter-bearing: production warmup graphs (GDN islands, eval) and weight-load
//   dispatches never contain it, while the first real request's first token does
//   (census evidence: short_verify / short_decode / k40 census TSVs - first-request
//   rows carry n_idx_topk in {1,3}; p007-ablate died on exactly a first-prefill skip).
//   Before B1 arms, skip_node() returns false for every pattern: the whole first
//   token and everything before it is unskippable. The old rows_opened>0 gate is NOT
//   used: census rows exist already at load completion (warmup), so it could open the
//   gate while the first request prefill is still in flight (R3 load-death).
//   Patterns (per single-source-of-truth analysis; NO GDN-state generic skip exists -
//   gdn_state here means only the named rollback-snapshot COPY, pattern 1):
//     P1 CPY whose src or dst tensor name is a GDN cache (cache_r_l/cache_s*/
//        cache_ple_r*): the rollback snapshot copy - the same copy the production
//        gdn_cache fusion already removes when its pattern matches; skipping it on
//        unmatched shapes leaves the cache slot stale (garbage values, valid buffers);
//     P2 CPY whose src has exactly one row (src[1]->ne[0] == 1 && nelements <= 1, a
//        single-token row upload - K5-A, the only copy class that survived on
//        p007-ablate). The design memo's "<= 4 KiB" widening is deliberately NOT
//        implemented: graph copies under 4 KiB include index feeding where no source
//        proof of skip safety exists (S6-05/S7-05 lesson), and the launch-floor
//        arithmetic comes from the microbench, not from a risky skip.
//     P3 CONT materializing a single-row source (nelements(src[0]) <= 1); downstream
//        reads the stale buffer - garbage values, valid buffers, no OOB path.
//   NEVER skipped: GET_ROWS and GGML_OP_SET_ROWS (K5-B get_rows skip has NO source
//   proof: set_rows idx consumers - llama-graph.cpp:2896/3651/4671 - read the gather
//   every request including the first, and a stale/uninitialized idx is an OOB abort
//   path, so pattern analysis stayed inconclusive -> not implemented; GET_ROWS stays
//   sub-labeled for the desk analysis), every node of the first token (B1), any node
//   whose op is not in {CPY, CONT}, and anything outside this file (single skip
//   function - the only skip site on this branch is the one marked [TAG_P009] in the
//   dispatch loop; gdn_state skipping beyond P1 is forbidden).
//
// Slot-membership note (S9-03C Q2): fusion never fuses a node whose op is in
// {LIGHTNING_INDEXER, TOP_K, TOP_K_MASK} - every can_fuse pattern head is
// MUL_MAT/GLU, ADD/RMS_NORM/MUL, RMS_NORM*, ADD/ADD, UNARY/MUL, SSM_CONV/ADD/UNARY,
// CONT or CPY (the conv_window matcher); GET_ROWS / INDEXER / TOP_K / TOP_K_MASK are
// never-matched ops in all matchers. The skip gate therefore never conflicts with the
// is_fused branch of the dispatch loop: it sits inside the else of `if (is_fused)`
// and only touches {CPY, CONT, GET_ROWS}.
//
// env discipline (lesson CR-S807-07): any invalid value of P009_CPY_SPLIT / P009_SKIP,
// P009_SKIP without P009_CPY_SPLIT, P009_* set while GGML_SYCL_GRAPH_CENSUS is
// unset/empty, or a P007_* ablation env set on this branch (S9-02 lesson: p007 envs
// are silently inert here -> a W4 arm exporting them would be silently un-ablated)
// makes startup_check() print a CONFIG ERROR banner and abort with rc=134
// (fail-CLOSED), before any model load, before any device dispatch. The sub stream
// file is created only after full validation.
//
// Census schema: NO census columns change. Census rows stay byte-identical to
// p008-fa-meas (64 columns armed / 53 off); the 64-column byte-prefix identity with
// p008-probe armed rows is therefore structural, and the sub stream lives in its own
// file (never inside the census TSV, which would break existing analyzers).

#ifndef GGML_SYCL_P009_PROBE_HPP
#define GGML_SYCL_P009_PROBE_HPP

#include <atomic>
#include <cinttypes>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

// ---------------------------------------------------------------------------
// pure helpers (host-testable, no ggml/device dependency)
// ---------------------------------------------------------------------------
namespace p009_probe {

    enum bucket : int {
        B_GDN_STATE = 0,  // cache_r_l*, cache_s*, cache_ple_r*  (recurrent/GDN state)
        B_KVS       = 1,  // cache_k*, cache_v*, cache_rk*, cache_rv* (KV cache + rope views)
        B_NAMED     = 2,  // named, not a cache
        B_UNNAMED   = 3,  // no name (most intermediate copies)
        B_COUNT     = 4
    };

    inline const char * bucket_name(int b) {
        switch (b) {
            case B_GDN_STATE: return "gdn_state";
            case B_KVS:       return "kvs";
            case B_NAMED:     return "named";
            default:          return "unnamed";
        }
    }

    // name-prefix classification of cache tensors. Prefixes verified against the
    // naming sites: llama-memory-recurrent.cpp:116-146 (cache_r_l/cache_s_l/cache_spk_l/
    // cache_spv_l/cache_spgb_l/cache_ple_r_l) and llama-kv-cache.cpp:236-237/401
    // (cache_k_l/cache_v_l/cache_rk_l/cache_rv_l + *_rot variants). cache_r_l must be
    // compared before cache_rk (the strings diverge at the second segment).
    inline int bucket_of(const char * name) {
        if (name == nullptr || name[0] == '\0') {
            return B_UNNAMED;
        }
        if (strncmp(name, "cache_r_l",  9) == 0 ||
            strncmp(name, "cache_s",     7) == 0 ||
            strncmp(name, "cache_ple_r", 11) == 0) {
            return B_GDN_STATE;
        }
        if (strncmp(name, "cache_k",  7) == 0 || strncmp(name, "cache_v",  7) == 0 ||
            strncmp(name, "cache_rk", 8) == 0 || strncmp(name, "cache_rv", 8) == 0) {
            return B_KVS;
        }
        return B_NAMED;
    }

} // namespace p009_probe (pure part)

#include "ggml.h"

namespace p009_probe {

    // -----------------------------------------------------------------------
    // mode / env state (parsed once; validation is fail-CLOSED in startup_check)
    // -----------------------------------------------------------------------
    enum mode : int { M_OFF = 0, M_SUB = 1, M_SUBSKIP = 3, M_INVALID = -1 };

    // skip level: 1 = proven-safe patterns only (P1); 2 = + unproven-but-narrow (P2/P3).
    inline int skip_level() {
        static const int lvl = []() {
            const char * skip = getenv("P009_SKIP");
            if (skip == nullptr || skip[0] == '\0') {
                return 0;
            }
            if (strcmp(skip, "1") == 0) return 1;
            if (strcmp(skip, "2") == 0) return 2;
            return -1;  // invalid
        }();
        return lvl;
    }

    inline mode cfg_mode() {
        static const mode m = []() {
            const char * split = getenv("P009_CPY_SPLIT");
            const bool   have  = split != nullptr && split[0] != '\0';
            const int    lvl   = skip_level();
            if (lvl < 0) {
                return M_INVALID;
            }
            if (lvl > 0 && !have) {
                return M_INVALID;  // skip requires the sub-label stream (design S9-03)
            }
            if (!have) {
                return M_OFF;
            }
            return lvl > 0 ? M_SUBSKIP : M_SUB;
        }();
        return m;
    }

    inline std::atomic<bool> & sub_skip_armed() {  // B1: request-boundary marker
        static std::atomic<bool> v{ false };
        return v;
    }

    inline FILE * sub_file() {
        static FILE * f = []() -> FILE * {
            const char * p = getenv("P009_CPY_SPLIT");
            if (cfg_mode() == M_OFF || p == nullptr) {
                return nullptr;
            }
            FILE * g = std::fopen(p, "w");
            if (g == nullptr) {
                return nullptr;
            }
            std::fputs("# [P009_PROBE][TAG_P009] MEASUREMENT ONLY - NEVER MERGE. sub-label stream"
                       " (design: packet-009 S9-03 probe_design.md + S9-03C F-03)\n"
                       "# join-key: field 2 == census TSV column seq (the census row for the same"
                       " seq is written AFTER all lines of this seq)\n"
                       "# format: P009_SUB<TAB>seq<TAB>dev<TAB>op<TAB>bucket<TAB>bytes<TAB>src_name\n"
                       "#         P009_SKIP<TAB>seq<TAB>dev<TAB>op<TAB>bucket<TAB>bytes<TAB>pattern\n"
                       "#         P009_CHK<TAB>seq<TAB>nsub_cpy<TAB>census_n_cpy<TAB>nsub_get"
                       "<TAB>census_n_get<TAB>nsub_cont<TAB>census_n_cont<TAB>n_skip"
                       "<TAB>skip_unnamed<TAB>spill\n"
                       "# op: C=CPY T=CONT G=GET_ROWS | pattern: 1=gdn-cpy 2=single-row-cpy"
                       " 3=cont-1row\n",
                       g);
            return g;
        }();
        return f;
    }

    // -----------------------------------------------------------------------
    // fail-CLOSED startup validation - called from ggml_check_sycl()
    // -----------------------------------------------------------------------
    inline void startup_check() {
        const mode m = cfg_mode();
        const char * split  = getenv("P009_CPY_SPLIT");
        const char * skip   = getenv("P009_SKIP");
        const char * census = getenv("GGML_SYCL_GRAPH_CENSUS");
        const bool   census_on = census != nullptr && census[0] != '\0';

        // S9-02 lesson tripwire: p007 ablation envs are inert on this branch; a W4
        // arm that exported them here would be silently un-ablated -> abort instead.
        static const char * p007_envs[] = { "P007_ABLATE", "P007_MEAS_MODE" };
        for (const char * e : p007_envs) {
            const char * v = getenv(e);
            if (v != nullptr && v[0] != '\0') {
                std::fprintf(stderr,
                    "\n[P009_PROBE] CONFIG ERROR: %s=\"%s\" is set on the p009-probe build,\n"
                    "where it has NO effect (p007 ablation lives on p007-ablate). Aborting\n"
                    "fail-CLOSED instead of running a silently un-ablated arm.\n\n", e, v);
                std::fflush(stderr);
                std::abort();
            }
        }
        if (m == M_INVALID || (m != M_OFF && !census_on)) {
            std::fprintf(stderr,
                "\n[P009_PROBE] CONFIG ERROR: invalid P009_* environment.\n"
                "  P009_CPY_SPLIT=<path> enables the copy sub-label stream (requires\n"
                "  GGML_SYCL_GRAPH_CENSUS=<path> to be set; rows join on census seq).\n"
                "  P009_SKIP=1|2 enables the skip gate (1 = proven-safe P1 only,\n"
                "  2 = + P2/P3 aggressive) and requires P009_CPY_SPLIT.\n"
                "  Any other value aborts by design (fail-CLOSED).\n"
                "  P009_CPY_SPLIT=\"%s\" P009_SKIP=\"%s\" GGML_SYCL_GRAPH_CENSUS=\"%s\"\n\n",
                split ? split : "(unset)", skip ? skip : "(unset)", census ? census : "(unset)");
            std::fflush(stderr);
            std::abort();
        }
        if (m == M_OFF) {
            return;
        }
        if (sub_file() == nullptr) {
            std::fprintf(stderr,
                "\n[P009_PROBE] CONFIG ERROR: cannot create sub-label stream file \"%s\".\n\n",
                split ? split : "(unset)");
            std::fflush(stderr);
            std::abort();
        }
        std::fprintf(stderr,
            "[P009_PROBE][TAG_P009][MEASUREMENT ONLY - NEVER MERGE] armed: mode=%s sub=%s\n",
            m == M_SUBSKIP ? "SUB+SKIP" : "SUB", split ? split : "?");
        std::fflush(stderr);
    }

    inline const char * op_char(const ggml_tensor * node) {
        switch (node->op) {
            case GGML_OP_CPY:      return "C";
            case GGML_OP_CONT:     return "T";
            case GGML_OP_GET_ROWS: return "G";
            default:               return "?";
        }
    }

    inline void sanitize_copy(const char * src, char * dst, size_t cap) {
        size_t j = 0;
        if (src != nullptr) {
            for (size_t i = 0; src[i] != '\0' && j + 1 < cap; ++i) {
                const char c = src[i] == '\t' || src[i] == '\n' || src[i] == '\r' ? ' ' : src[i];
                dst[j++] = c;
            }
        }
        dst[j] = '\0';
    }

    // -----------------------------------------------------------------------
    // per-row buffer: sub lines and skip audits are appended between census begin
    // and census end (same thread), flushed in census end BEFORE the census row.
    // -----------------------------------------------------------------------
    struct row_buf {
        uint64_t seq   = 0;
        int      dev   = -1;
        bool     open  = false;
        bool     spill = false;
        std::string lines;
        // sub-stream tallies for P009_CHK
        uint64_t n_cpy = 0, n_cont = 0, n_get = 0;
        // skip tallies
        uint64_t n_skip = 0, skip_unnamed = 0;
        void add(const char * s, size_t n) {
            if (lines.size() + n > (4u << 20)) {  // 4 MiB cap; effectively unreachable
                spill = true;
                return;
            }
            lines.append(s, n);
        }
    };

    inline row_buf & buf() {
        static thread_local row_buf b;
        return b;
    }

    // census begin hook: scan the graph once (only when armed).
    inline void scan_graph(uint64_t seq, int dev, const ggml_cgraph * cgraph) {
        if (cfg_mode() == M_OFF) {
            return;
        }
        row_buf & b = buf();
        b.seq   = seq;
        b.dev   = dev;
        b.open  = true;
        b.spill = false;
        b.n_cpy = b.n_cont = b.n_get = 0;
        b.n_skip = b.skip_unnamed = 0;
        b.lines.clear();
        char line[256];
        // public accessors (fork ggml.h keeps ggml_cgraph opaque; ggml_graph_node /
        // ggml_graph_n_nodes resolve inside libggml for both TUs: backend and test).
        // Read-only use; the accessors are simply declared non-const.
        ggml_cgraph * g = const_cast<ggml_cgraph *>(cgraph);
        const int nn = ggml_graph_n_nodes(g);
        for (int i = 0; i < nn; i++) {
            const ggml_tensor * node = ggml_graph_node(g, i);
            const ggml_op op = node->op;
            if (op != GGML_OP_CPY && op != GGML_OP_CONT && op != GGML_OP_GET_ROWS) {
                continue;
            }
            // mirror the census row accounting: it counts nodes that pass
            // !ggml_sycl_is_view_or_noop && COMPUTE; none of these three ops is a
            // view/noop op, only emptiness can differ -> same predicate here so the
            // P009_CHK self-check compares like with like.
            if (ggml_is_empty(node) || (node->flags & GGML_TENSOR_FLAG_COMPUTE) == 0) {
                continue;
            }
            const int bucket = bucket_of(ggml_get_name(node->src[0]));
            // bytes: footprint actually moved. CPY mirrors the census copy_bytes rule
            // (src[1] footprint); CONT/GET_ROWS use the output size.
            const ggml_tensor * sz = (op == GGML_OP_CPY && node->src[1] != nullptr)
                                         ? node->src[1] : node;
            const uint64_t bytes = ggml_nbytes(sz);
            const int n = std::snprintf(line, sizeof(line),
                                        "P009_SUB\t%" PRIu64 "\t%d\t%s\t%s\t%" PRIu64 "\t",
                                        seq, dev, op_char(node), bucket_name(bucket), bytes);
            char nm[96];
            sanitize_copy(ggml_get_name(node->src[0]), nm, sizeof(nm));
            b.add(line, (size_t) n);
            b.add(nm, std::strlen(nm));
            b.add("\n", 1);
            switch (op) {
                case GGML_OP_CPY:  b.n_cpy++;  break;
                case GGML_OP_CONT: b.n_cont++; break;
                default:           b.n_get++;  break;
            }
        }
    }

    // -----------------------------------------------------------------------
    // THE single skip gate. Only [TAG_P009] call site: the dispatch loop's else
    // branch (non-fused nodes). Returns false unless mode==SUBSKIP, B1 is armed,
    // and a pattern fires.
    // -----------------------------------------------------------------------
    inline bool skip_node(ggml_cgraph * cgraph, int node_idx) {
        if (cfg_mode() != M_SUBSKIP) {
            return false;  // OFF / M_SUB: no dispatch change, ever
        }
        if (!sub_skip_armed().load(std::memory_order_relaxed)) {
            return false;  // B1: first token (and all pre-request graphs) unskippable
        }
        const ggml_tensor * node = ggml_graph_node(cgraph, node_idx);
        // GET_ROWS and GGML_OP_SET_ROWS are deliberately NOT skippable (header: no
        // source proof; idx consumers read the gather every request).
        const ggml_op op = node->op;
        int pattern = 0;
        if (op == GGML_OP_CPY) {
            // ggml_cpy(src, dst): src[0] = source, src[1] = destination (there is no
            // ->dst member in this ggml; the census copy_bytes uses the same src[1]).
            const int dbucket = bucket_of(ggml_get_name(node->src[1]));
            const int sbucket = bucket_of(ggml_get_name(node->src[0]));
            if (dbucket == B_GDN_STATE || sbucket == B_GDN_STATE) {
                pattern = 1;  // gdn rollback-snapshot copy
            } else if (node->src[1] != nullptr && node->src[1]->ne[0] == 1 &&
                       ggml_nelements(node->src[1]) <= 1) {
                pattern = 2;  // single-row copy (K5-A)
            }
        } else if (op == GGML_OP_CONT) {
            if (node->src[0] != nullptr && ggml_nelements(node->src[0]) <= 1) {
                pattern = 3;  // single-row materialization
            }
        }
        if (pattern > 1 && skip_level() < 2) {
            return false;  // level 1: only the proven-safe P1 class fires
        }
        if (pattern == 0) {
            return false;
        }
        row_buf & b = buf();
        const int bucket = bucket_of(ggml_get_name(node->src[0]));
        if (bucket == B_UNNAMED) {
            b.skip_unnamed++;
        }
        b.n_skip++;
        char line[256];
        const int n = std::snprintf(line, sizeof(line),
                                    "P009_SKIP\t%" PRIu64 "\t%d\t%s\t%s\t%" PRIu64 "\t%d\n",
                                    b.seq, b.dev, op_char(node), bucket_name(bucket),
                                    ggml_nbytes(node), pattern);
        b.add(line, (size_t) n);
        return true;
    }

    // census end hook: flush this row's sub/skip lines + the per-row self-check,
    // then release the buffer. Called BEFORE the census row fprintf, so every
    // P009_* line of seq S precedes census row S in the joined streams.
    inline void flush_row(uint64_t seq, uint64_t census_n_cpy, uint64_t census_n_get,
                          uint64_t census_n_cont) {
        if (cfg_mode() == M_OFF) {
            return;
        }
        row_buf & b = buf();
        if (!b.open || b.seq != seq) {
            return;
        }
        FILE * f = sub_file();
        if (f != nullptr) {
            if (!b.lines.empty()) {
                std::fwrite(b.lines.data(), 1, b.lines.size(), f);
            }
            char chk[320];
            const int n = std::snprintf(chk, sizeof(chk),
                "P009_CHK\t%" PRIu64 "\t%" PRIu64 "\t%" PRIu64 "\t%" PRIu64 "\t%" PRIu64
                "\t%" PRIu64 "\t%" PRIu64 "\t%" PRIu64 "\t%" PRIu64 "\t%d\n",
                seq, b.n_cpy, census_n_cpy, b.n_get, census_n_get, b.n_cont, census_n_cont,
                b.n_skip, b.skip_unnamed, b.spill ? 1 : 0);
            std::fwrite(chk, 1, (size_t) n, f);
            std::fflush(f);  // sub stream precedes the census row's own fflush
        }
        b.open = false;
        b.lines.clear();
    }

    // B1 arming, called from census end for every row: the first row whose graph
    // contained a {LIGHTNING_INDEXER, TOP_K, TOP_K_MASK} node marks the request
    // boundary; from the NEXT dispatch on, skip patterns may fire (SUBSKIP mode).
    inline void note_boundary(uint64_t n_idx_topk) {
        if (cfg_mode() == M_OFF || n_idx_topk == 0) {
            return;
        }
        bool expect = false;
        sub_skip_armed().compare_exchange_strong(expect, true, std::memory_order_relaxed);
    }

} // namespace p009_probe

#endif // GGML_SYCL_P009_PROBE_HPP
