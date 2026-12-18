// [TAG_P007_ABLATE] packet-007 S7-05: env-gated op-class ablation mask for the SYCL dispatch loop.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// Purpose (10_plan.md v1 §D5, applied to the S7-04 selection + owner ruling 2026-12-18): skip
// the ENTIRE dispatch iteration of graph nodes whose op class is selected by the environment
// variable P007_ABLATE=<class csv>. Skipping a dispatch iteration means skipping the node's
// kernel launch: dst stays stale and the model output is invalid BY DESIGN (measured semantics:
// "what would this component cost if it were gone entirely" — the optimistic-ceiling operational
// definition of plan §D4). Runs are measurement-only (S7-06/S7-07 windows), never production.
//
// Scope (owner ruling 2026-12-18, map S7-05 row: "ablation targets are the S7-04 desk-band
// candidates that can reach 5% + top candidates — do NOT blind-measure K1..K6"):
//   K2 fa        CLS_FA        = FLASH_ATTN_EXT
//   K3 idx_topk  CLS_IDX_TOPK  = LIGHTNING_INDEXER, TOP_K, TOP_K_MASK
//   K4 gdn_conv  CLS_GDN_CONV  = GATED_DELTA_NET, SSM_CONV
//   K5 copy      CLS_COPY      = CPY, GET_ROWS, CONT, CONCAT
//   K6 small     CLS_SMALL     = the norm/elementwise small-kernel list (identical membership
//                               to the census n_small column)
// K1 lm_head is EXCLUDED (S7-04 desk band U_prod_max = 2.8% vs the 5% gate; the drafter-side
// output projection stays on the non-ablation drafter dish): there is deliberately NO mask for
// it, and the token `lm_head` is a hard configuration error.
//
// Class membership has exactly ONE source of truth: p007_census2::class_of() in
// p007_census2_classify.hpp (the census classifier). The mask cannot drift from the census
// classes because it indexes them.
//
// Activation semantics (mirrors the census state, [TAG_P006_CENSUS]):
//   * parsed ONCE from the environment (magic static, constructed on first use);
//   * unset / empty P007_ABLATE  -> active=false. skip_class() then returns -1 after a single
//     bool load: the instrument is inert (no file, no banner, no column movement, no skip);
//   * parse error                 -> fail-CLOSED: ablation stays disabled, an ERROR banner is
//     printed (never half-skip on an ambiguous configuration);
//   * valid csv                   -> active=true, banner printed once (startup proof for the
//     S7-06 run logs), columns abl_mask/abl_skip_* in the census TSV report the effect per row.
//
// Offline verification: p007_ablate/test_ablate.cpp (CPU-only, no ggml link) exercises
// parse_mask() and the child-process state construction.
#ifndef GGML_SYCL_P007_ABLATE_HPP
#define GGML_SYCL_P007_ABLATE_HPP

// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY (per-token marker; grep target)
#include "ggml-sycl/p007_census2_classify.hpp"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>

namespace p007_ablate {

    // maskable classes == the ablation keeps from the S7-04 selection (K2..K6). The entry order
    // is canonical (banner order; TSV columns follow the same class indices).
    struct entry {
        const char * name; // accepted P007_ABLATE token (case-insensitive), == census class name
        const char * kid;  // plan §D4 K-id
        int          cls;  // p007_census2 class index (mask bit position)
    };

    inline const entry * entries(int * n) {
        static const entry e[] = {
            { "fa",       "K2", p007_census2::CLS_FA },
            { "idx_topk", "K3", p007_census2::CLS_IDX_TOPK },
            { "gdn_conv", "K4", p007_census2::CLS_GDN_CONV },
            { "copy",     "K5", p007_census2::CLS_COPY },
            { "small",    "K6", p007_census2::CLS_SMALL },
        };
        *n = (int) (sizeof(e) / sizeof(e[0]));
        return e;
    }

    inline std::string trim(const std::string & s) {
        size_t b = 0;
        size_t e = s.size();
        while (b < e && (s[b] == ' ' || s[b] == '\t' || s[b] == '\r' || s[b] == '\n')) {
            ++b;
        }
        while (e > b && (s[e - 1] == ' ' || s[e - 1] == '\t' || s[e - 1] == '\r' || s[e - 1] == '\n')) {
            --e;
        }
        return s.substr(b, e - b);
    }

    // ASCII case-insensitive compare of a trimmed token against a literal
    inline bool ieq(const std::string & a, const char * b) {
        size_t i = 0;
        for (; i < a.size(); ++i) {
            char c = a[i];
            if (c >= 'A' && c <= 'Z') {
                c = (char) (c - 'A' + 'a');
            }
            if (b[i] == '\0' || b[i] != c) {
                return false;
            }
        }
        return b[i] == '\0';
    }

    // Parse P007_ABLATE values. Returns:
    //    0  inactive  (v == nullptr || empty; mask cleared, canonical cleared, err cleared)
    //    1  active    (mask set; canonical = accepted tokens in encounter order, canonical case)
    //   -1  config error (err set; caller must stay DISABLED — fail-closed)
    // Rules: comma-separated tokens; ASCII blanks around tokens are ignored; empty fields are
    // tolerated ("fa,,copy"); duplicate tokens collapse. `lm_head` is rejected with an explicit
    // exclusion message (owner ruling). Any other unknown token is an error (fail-closed).
    inline int parse_mask(const char * v, bool mask[p007_census2::CLS_COUNT], std::string & canonical,
                          std::string & err) {
        for (int i = 0; i < p007_census2::CLS_COUNT; ++i) {
            mask[i] = false;
        }
        canonical.clear();
        err.clear();
        if (v == nullptr || v[0] == '\0') {
            return 0;
        }
        int                       n    = 0;
        const entry * const       e    = entries(&n);
        const std::string         in(v);
        size_t                    pos  = 0;
        int                       hits = 0;
        while (true) {
            const size_t comma = in.find(',', pos);
            const size_t end   = (comma == std::string::npos) ? in.size() : comma;
            const std::string tok = trim(in.substr(pos, end - pos));
            if (!tok.empty()) {
                if (ieq(tok, "lm_head")) {
                    err = "'lm_head' is EXCLUDED by the S7-04 desk selection + owner ruling "
                          "2026-12-18 (K1 has no mask; U_prod_max 2.8% vs the 5% gate)";
                    return -1;
                }
                bool found = false;
                for (int i = 0; i < n; ++i) {
                    if (ieq(tok, e[i].name)) {
                        if (!mask[e[i].cls]) {
                            if (!canonical.empty()) {
                                canonical += ",";
                            }
                            canonical += e[i].name;
                        }
                        mask[e[i].cls] = true;
                        found = true;
                        ++hits;
                        break;
                    }
                }
                if (!found) {
                    err = "unknown class token '" + tok + "' (valid: fa, idx_topk, gdn_conv, copy, small)";
                    return -1;
                }
            }
            if (comma == std::string::npos) {
                break;
            }
            pos = comma + 1;
        }
        if (hits == 0) {
            err = "P007_ABLATE is set but has no valid class token (valid: fa, idx_topk, gdn_conv, copy, small)";
            return -1;
        }
        return 1;
    }

    struct state {
        bool        active    = false;
        bool        mask[p007_census2::CLS_COUNT] = {};
        std::string canonical; // e.g. "fa,copy" when active; empty otherwise
        int         bits       = 0; // TSV column abl_mask: bit i == class i of the census enum

        // runs once, from the first skip_class()/get() call (magic static).
        // Unset/empty env returns with active=false and prints NOTHING.
        state() {
            std::string err;
            const int r = parse_mask(std::getenv("P007_ABLATE"), mask, canonical, err);
            if (r == 0) {
                return; // default OFF: fully inactive, silent
            }
            if (r < 0) {
                std::fprintf(stderr,
                             "[P007_ABLATE] MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY: "
                             "CONFIG ERROR: %s -- ablation DISABLED (fail-closed)\n",
                             err.c_str());
                std::fflush(stderr);
                return; // fail-closed: never skip on an ambiguous configuration
            }
            for (int i = 0; i < p007_census2::CLS_COUNT; ++i) {
                if (mask[i]) {
                    bits |= (1 << i);
                }
            }
            active = true;
            std::fprintf(stderr,
                         "[P007_ABLATE] MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY: ablation ON "
                         "mask=%s (kernel launches of these op-classes are SKIPPED; dst stale; model "
                         "output invalid by design)\n",
                         canonical.c_str());
            std::fflush(stderr);
        }
    };

    inline state & get() {
        static state s;
        return s;
    }

    // hot path: returns the class index when this node's dispatch iteration must be skipped,
    // -1 otherwise. With P007_ABLATE unset/empty/invalid this is a single bool load per node.
    inline int skip_class(const ggml_tensor * node) {
        const state & s = get();
        if (!s.active) {
            return -1;
        }
        const int c = p007_census2::class_of(node);
        return s.mask[c] ? c : -1;
    }

} // namespace p007_ablate

#endif // GGML_SYCL_P007_ABLATE_HPP
