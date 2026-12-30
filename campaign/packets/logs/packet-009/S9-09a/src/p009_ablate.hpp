// [TAG_P009_ABLATE] packet-009 S9-09a: env-gated op-class ABLATION mask for the SYCL
// dispatch loop, on the p009-probe lineage (W4/W5 ceiling measurement).
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// What this is: the S7-05 ablation layer (p007-ablate@7eca679bb) re-mounted onto the
// p009-probe branch (S9-02 finding: P007_ABLATE is NOT in the p008-fa-meas/p009-probe
// genealogy - p007-ablate is census2's sibling, so a W4 arm exporting P007_ABLATE on
// p009-probe would be SILENTLY UN-ABLATED). Env P009_ABLATE=<class csv>: skipping a
// selected node's ENTIRE dispatch iteration (kernel launch + fusion matcher probes) is
// the measured semantics "what would this component cost if it were gone entirely" -
// the optimistic-ceiling operational definition (plan-009 §S9-09 / plan-007 §D4). dst
// stays stale; model output is INVALID BY DESIGN. Measurement windows only (W4/W5),
// never production.
//
// Class scope (DESIGN RULING S9-09a - deliberately NARROWER than p007-ablate):
//   K2 fa        CLS_FA = FLASH_ATTN_EXT      <- the ONLY maskable class
//   K3 idx_topk  REJECTED: S7-06 R3 (LOAD hang, both ctx reproduced, root cause unresolved)
//                and excluded by the F-09 probe precedence per plan D4-3 / S9-08 §2. B1
//                arming removes the load-time hang SHAPE but post-B1 survival has no
//                source proof, and W4 does not need it.
//   K4 gdn_conv  REJECTED: closed at desk by owner with band values (S9-08 §2), no window.
//   K5 copy      REJECTED: S7-06 R3 (request-mid ggml_abort via get_sub_batch garbage
//                token) + F-09 probe precedence; survival_analysis.md §3 M1/M2 remain
//                unresolved for the copy class as a whole.
//   K6 small     REJECTED: closed at desk with band values (S9-08 §2), no window.
//   K1 lm_head   REJECTED: excluded by the S7-04 desk selection + owner ruling 2026-12-18
//                (U_prod_max 2.8% vs the 5% gate) - same as p007-ablate.
// Every rejected token aborts fail-CLOSED (see startup_check). W4/W5 need exactly fa;
// a narrower maskable set is a smaller survival surface, and any extension requires a
// new implement-step ruling (same gate p007 got by owner ruling).
//
// Safety gate (the p007 lesson, survival_analysis.md §4 mounted onto ablation):
//   Ablation fires ONLY after the B1 request-boundary marker: the census has already
//   CLOSED one row whose graph contained n_cls[CLS_IDX_TOPK] > 0. That op set is
//   drafter-bearing: model-load dispatches, production warmup graphs (GDN islands, eval)
//   and checkpoint-replay graphs never contain it, while the first real request's first
//   token does (census evidence: S9-04 desk audit of short_verify/short_decode/k40 TSVs -
//   first-request rows carry n_idx_topk in {1,3}). Before B1 arms, skip_class() returns
//   -1 for every node: load, warmup, replay and the first-token graphs are structurally
//   unskippable. From the NEXT dispatch after the arming row on, the mask may fire.
//   Arming is process-global while census rows interleave devices (S9-04C C5 scope note,
//   inherited): both devices' first-request prefills complete before the first drafter
//   row closes, so the first full request is protected on every device.
//   fa survival argument (design submission, not proof-by-execution):
//     (1) empirical: S7-06 ran fa arms of the SAME skip site with NO B1 gate (mask on
//         from the very first dispatch, load graphs included) on short and 40k: rc=0,
//         completion_tokens normal, C1 PASS-FIRING (2427/1851 skips) -> the always-on
//         fa arm survived; B1-armed fa skips a strict subset of those iterations.
//     (2) structural: FLASH_ATTN_EXT is neither head nor member of any fusion matcher
//         in this tree (pattern heads: MUL_MAT/GLU, ADD, RMS_NORM, UNARY, L2_NORM,
//         SSM_CONV, GATED_DELTA_NET, CONCAT/CPY conv-window; source check 2026-12-20),
//         so a loop-head skip cannot desynchronize a partially matched pattern.
//     (3) dataflow: a skipped FA leaves its output tensor stale - device buffer is
//         allocated by the backend before dispatch (the dispatch loop asserts it); no
//         OOB path, garbage values flow onward only through the value pipeline that
//         S7-06 already exercised end to end.
//   The W4 harness still owes the R3 retreat protocol (per-arm cap, S7-06 precedent):
//   survival above is argued + field-tested for fa, but the window keeps the cap.
//
// Activation semantics (p009 discipline - STRICTER than p007-ablate):
//   * parsed ONCE from the environment (magic static, constructed in startup_check);
//   * unset / empty P009_ABLATE -> active=false: skip_class() costs two predictable
//     loads and returns -1; census columns DO NOT APPEAR (rows byte-identical to
//     p009-probe); no file, no banner, zero dispatch change;
//   * ANY invalid configuration -> CONFIG ERROR banner + std::abort() (rc=134) in
//     startup_check, BEFORE any model load, device dispatch, or file creation. Invalid:
//       - unknown token / value without a valid token (e.g. ","),
//       - a rejected class token (idx_topk/gdn_conv/copy/small/lm_head) with its own
//         exclusion message,
//       - P009_ABLATE set while GGML_SYCL_GRAPH_CENSUS is unset/empty: the skip counters
//         live in census columns; running un-accounted ablation is refused by design,
//       - P009_ABLATE set together with P009_SKIP: one skip mechanism per process
//         (the p009 K5 gate and the class mask must never share a run);
//   * valid -> banner printed once at startup (startup proof for the W4 run logs, the
//     S7-06 role), mask bits visible per row in abl_mask.
//   The p009_probe.hpp tripwire (P007_ABLATE / P007_MEAS_MODE set on this branch ->
//   abort) is INHERITED UNCHANGED: the canonical W4 env name is P009_ABLATE; p007 env
//   names keep failing CLOSED on this branch. Startup order: p009_probe::startup_check()
//   runs first (H2 hook), p009_ablate::startup_check() second.
//   P009_CPY_SPLIT may coexist with P009_ABLATE (orthogonal observation stream, its own
//   file); W4 arms do not use it.
//
// Census schema: 6 columns appended BETWEEN row_kind and the p008 probe columns, present
// ONLY while the ablation is active: abl_mask, abl_skip_fa, abl_skip_idx_topk,
// abl_skip_gdn_conv, abl_skip_copy, abl_skip_small. With the ablation OFF the census is
// byte-identical to p009-probe (53/64-col rows); with ON + p008 probe OFF the layout is
// cols 54-59 exactly as on p007-ablate (same names, same census-class-enum bit
// positions: fa arms report abl_mask=32, the S7-06 firing signature). n_cls/wb/cov_gap
// keep their prepass semantics (firing signature: abl_mask matches the arm,
// abl_skip_<cls> > 0, n_*/wb_*/cov_gap unchanged). Analyzers must read by column NAME
// (s706_ceiling.py is csv.DictReader-based - name-keyed, position-shift tolerant).
//
// Offline verification: p009_ablate/test_p009_ablate.cpp (host unit, parser/state/gate
// scenarios incl. every rc=134 path) and p009_ablate/probe/s909a_smoke.cpp (real SYCL
// dispatch: FA graph -> TOP_K arming row -> second FA graph skipped, columns audited).

#ifndef GGML_SYCL_P009_ABLATE_HPP
#define GGML_SYCL_P009_ABLATE_HPP

// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY (per-token marker; grep target)
#include "ggml-sycl/p007_census2_classify.hpp"

#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

namespace p009_ablate {

    // -----------------------------------------------------------------------
    // parser (pure, host-testable)
    // -----------------------------------------------------------------------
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

    // Parse P009_ABLATE values. Returns:
    //    0  inactive  (v == nullptr || empty; mask cleared, canonical cleared, err cleared)
    //    1  active    (fa bit set; canonical = "fa")
    //   -1  config error (err set; caller must ABORT - fail-CLOSED hard, unlike the
    //       p007 banner-and-continue soft mode: S9 lineage CR-S807-07 discipline)
    // Rules: comma-separated tokens, ASCII blanks trimmed, empty fields tolerated
    // ("fa,,fa"), duplicates collapse, case-insensitive. fa is the ONLY accepted token;
    // every rejected class carries its own exclusion message (see header).
    inline int parse_mask(const char * v, bool mask[p007_census2::CLS_COUNT],
                          std::string & canonical, std::string & err) {
        for (int i = 0; i < p007_census2::CLS_COUNT; ++i) {
            mask[i] = false;
        }
        canonical.clear();
        err.clear();
        if (v == nullptr || v[0] == '\0') {
            return 0;
        }
        const std::string in(v);
        size_t pos  = 0;
        int    hits = 0;
        while (true) {
            const size_t      comma = in.find(',', pos);
            const size_t      end   = (comma == std::string::npos) ? in.size() : comma;
            const std::string tok   = trim(in.substr(pos, end - pos));
            if (!tok.empty()) {
                if (ieq(tok, "fa")) {
                    if (!mask[p007_census2::CLS_FA]) {
                        canonical = "fa";
                    }
                    mask[p007_census2::CLS_FA] = true;
                    ++hits;
                } else if (ieq(tok, "lm_head")) {
                    err = "'lm_head' is EXCLUDED by the S7-04 desk selection + owner ruling "
                          "2026-12-18 (K1 has no mask on ANY branch; U_prod_max 2.8% vs the 5% gate)";
                    return -1;
                } else if (ieq(tok, "idx_topk")) {
                    err = "'idx_topk' is not maskable on p009-ablate (S7-06 R3 LOAD hang both ctx, "
                          "root cause unresolved; excluded by F-09 probe precedence per plan D4-3)";
                    return -1;
                } else if (ieq(tok, "copy")) {
                    err = "'copy' is not maskable on p009-ablate (S7-06 R3 request-mid ggml_abort "
                          "via get_sub_batch garbage token; excluded by F-09 probe precedence)";
                    return -1;
                } else if (ieq(tok, "gdn_conv")) {
                    err = "'gdn_conv' is not maskable on p009-ablate (closed at desk by owner with "
                          "band values per S9-08; no ablation window planned)";
                    return -1;
                } else if (ieq(tok, "small")) {
                    err = "'small' is not maskable on p009-ablate (closed at desk by owner with "
                          "band values per S9-08; no ablation window planned)";
                    return -1;
                } else {
                    err = "unknown class token '" + tok + "' (the only valid value is: fa)";
                    return -1;
                }
            }
            if (comma == std::string::npos) {
                break;
            }
            pos = comma + 1;
        }
        if (hits == 0) {
            err = "P009_ABLATE is set but has no valid class token (the only valid value is: fa)";
            return -1;
        }
        return 1;
    }

    // -----------------------------------------------------------------------
    // state (parsed once; validation aborts in startup_check, NOT here)
    // -----------------------------------------------------------------------
    struct state {
        bool        active = false;
        bool        mask[p007_census2::CLS_COUNT] = {};
        std::string canonical;   // "fa" when active
        int         bits   = 0;  // TSV column abl_mask: bit i == census class i (fa -> 32)
        int         parse_rc = 0;
        std::string err;

        // runs once, from startup_check (or, defensively, from the first other call).
        // NEVER aborts here: the abort decision belongs to startup_check so that ALL
        // configuration errors (env + census + P009_SKIP interlock) report in one pass.
        state() {
            const int r = parse_mask(std::getenv("P009_ABLATE"), mask, canonical, err);
            parse_rc = r;
            if (r != 1) {
                return; // 0 = silent OFF; -1 = err carried for startup_check
            }
            for (int i = 0; i < p007_census2::CLS_COUNT; ++i) {
                if (mask[i]) {
                    bits |= (1 << i);
                }
            }
            active = true;
            std::fprintf(stderr,
                         "[P009_ABLATE][TAG_P009_ABLATE][MEASUREMENT ONLY - NEVER MERGE - NEVER "
                         "DEPLOY] armed: mask=%s (fa kernel launches are SKIPPED after the B1 "
                         "request boundary; dst stale; model output invalid by design)\n",
                         canonical.c_str());
            std::fflush(stderr);
        }
    };

    inline state & get() {
        static state s; // magic static: parsed once per process
        return s;
    }

    // -----------------------------------------------------------------------
    // fail-CLOSED startup validation - called from ggml_check_sycl() (right after
    // p009_probe::startup_check(), whose P007_* tripwire is inherited unchanged)
    // -----------------------------------------------------------------------
    inline void startup_check() {
        const state & s = get();
        if (s.parse_rc == 0) {
            return; // OFF: silent, no interlocks to check
        }
        const char * census  = getenv("GGML_SYCL_GRAPH_CENSUS");
        const char * p009skip = getenv("P009_SKIP");
        if (s.parse_rc < 0 ||
            (census == nullptr || census[0] == '\0') ||
            (p009skip != nullptr && p009skip[0] != '\0')) {
            std::fprintf(stderr,
                "\n[P009_ABLATE] CONFIG ERROR (fail-CLOSED, refusing to run):\n"
                "  %s\n"
                "  P009_ABLATE=<class csv> accepts exactly one class: fa (K2 ceiling,\n"
                "  W4/W5). Requires GGML_SYCL_GRAPH_CENSUS (the skip counters live in\n"
                "  census columns; un-accounted ablation is refused). Must NOT be combined\n"
                "  with P009_SKIP (one skip mechanism per process). Any other value or\n"
                "  combination aborts by design.\n"
                "  P009_ABLATE=\"%s\" P009_SKIP=\"%s\" GGML_SYCL_GRAPH_CENSUS=\"%s\"\n\n",
                s.parse_rc < 0 ? s.err.c_str()
                               : "P009_ABLATE interlock violated (missing census, or P009_SKIP set)",
                std::getenv("P009_ABLATE") ? std::getenv("P009_ABLATE") : "(unset)",
                p009skip ? p009skip : "(unset)",
                census ? census : "(unset)");
            std::fflush(stderr);
            std::abort();  // rc=134 before any model load, device dispatch, or file write
        }
    }

    inline bool active() {
        return get().active;
    }

    inline int bits() {
        return get().bits;
    }

    // B1 request-boundary arming (the p009_probe::sub_skip_armed lineage, held here so
    // the ablation gate does not depend on the p009 sub/skip mode being armed).
    inline std::atomic<bool> & armed() {
        static std::atomic<bool> v{ false };
        return v;
    }

    // census end hook (runs for every closed row): the first row carrying a
    // {LIGHTNING_INDEXER, TOP_K, TOP_K_MASK} node marks the request boundary.
    inline void note_boundary(uint64_t n_idx_topk) {
        if (!get().active || n_idx_topk == 0) {
            return;
        }
        bool expect = false;
        armed().compare_exchange_strong(expect, true, std::memory_order_relaxed);
    }

    // hot path: returns the class index when this node's dispatch iteration must be
    // skipped, -1 otherwise. With P009_ABLATE unset/empty this is a single bool load and
    // the instrument is inert (dispatch byte-identical to p009-probe).
    inline int skip_class(const ggml_tensor * node) {
        const state & s = get();
        if (!s.active) {
            return -1;
        }
        if (!armed().load(std::memory_order_relaxed)) {
            return -1;  // B1: load / warmup / replay / first-token graphs unskippable
        }
        const int c = p007_census2::class_of(node);
        return s.mask[c] ? c : -1;
    }

} // namespace p009_ablate

#endif // GGML_SYCL_P009_ABLATE_HPP
