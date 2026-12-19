// [TAG_P008_PROBE] packet-008 S8-02 FA probe GLUE: env gate, startup validation
// (fail-CLOSED), thread-local per-run binding onto the p006_census/p007 census-v2 run
// struct, the sparse re-entry handoff, and the level-2 mask D2H sampling.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// Spec canon: campaign/packets/logs/packet-008/S8-01/analysis/probe_spec.md (cols 54-64).
//
// Hard constraints honored here (plan-008 D1 / S8-02 acceptance):
//   * HOST-SIDE ONLY, zero new SYCL kernels: nothing in this file launches a kernel.
//     Level 2 only enqueues one D2H memcpy of a single mask row (<= 512 KiB) on the
//     current FA stream and waits - a copy operation, never a JIT'd kernel, so the NEO
//     JIT cache stays byte-invariant. Level 1 (the measurement level used by S8-03/04)
//     touches no device API at all beyond what dispatch already does.
//   * env GGML_SYCL_FA_PROBE: unset/empty/0 = OFF (default). 1 = branch+shape columns.
//     2 = + mask row sampling (diagnostics only; costs a stream sync per sampled call).
//     Any other value: startup_check() (called from ggml_check_sycl) prints a CONFIG
//     ERROR banner and aborts the process - fail-CLOSED, acceptance ④.
//   * Gated by the census: columns exist only while GGML_SYCL_GRAPH_CENSUS is active
//     (the census binds the thread-local run). With the census off, every hook below
//     hits a null thread-local and returns: zero output, zero counters.
//   * Probe OFF (level 0): every entry point below is one predictable load and return;
//     no file, clock, device, or atomic traffic is added to the FA path (S7-05 pattern).

#ifndef GGML_SYCL_P008_FA_PROBE_HPP
#define GGML_SYCL_P008_FA_PROBE_HPP

#include "p008_fa_probe_core.hpp"

#include "common.hpp"           // ggml_backend_sycl_context, GGML_ABORT via ggml.h
#include "fattn-dpas.hpp"       // ggml_sycl_flash_attn_ext_dpas_variant (added, host-only)

#include <cstdlib>
#include <string>
#include <vector>

namespace p008_probe {

    // best_fattn_kernel values (fattn.cpp-local enum) passed as plain ints from the hook.
    enum best_fk : int {
        BEST_FK_NONE    =   0,
        BEST_FK_VEC     = 100,
        BEST_FK_DPAS    = 120,
        BEST_FK_ONEDNN  = 150,
        BEST_FK_TILE    = 200,
        BEST_FK_MKL     = 300,
    };

    struct probe_state {
        int              level;     // 0/1/2; -1 = invalid (startup_check must abort)
        std::string      raw;       // raw env value for the CONFIG ERROR banner
        probe_state() {
            const char * v = std::getenv("GGML_SYCL_FA_PROBE"); // THE single getenv site
            raw   = (v != nullptr) ? v : "";
            level = parse_level(v); // invalid stays -1: startup_check aborts on it
        }
    };

    inline probe_state & ps() {
        static probe_state s; // magic static: parsed once per process
        return s;
    }

    // Called from ggml_check_sycl() (once per process, before any graph runs): the only
    // place allowed to reject a bad env value - acceptance ④ requires startup refusal.
    inline void startup_check() {
        const probe_state & s = ps();
        if (s.level < 0) {
            std::fprintf(stderr,
                         "[P008_FA_PROBE] CONFIG ERROR: GGML_SYCL_FA_PROBE='%s' is invalid "
                         "(expected unset/empty/0/1/2). Refusing to start: measurement-only "
                         "probe, fail-CLOSED. [MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY]\n",
                         s.raw.c_str());
            std::fflush(stderr);
            GGML_ABORT("p008_fa_probe: invalid GGML_SYCL_FA_PROBE (fail-closed)");
        }
        if (s.level > 0) {
            std::fprintf(stderr,
                         "[P008_FA_PROBE] on: level=%d, census-gated (only active while "
                         "GGML_SYCL_GRAPH_CENSUS is set) [MEASUREMENT ONLY - NEVER MERGE - "
                         "NEVER DEPLOY]\n", s.level);
            std::fflush(stderr);
        }
    }

    // level as seen by the hot-path hooks; -1 cannot reach here (startup_check aborts
    // first), so any nonzero value means "probe armed, census binding decides the rest".
    inline bool armed() {
        return ps().level > 0;
    }

    // ---- census run binding (thread-local; bound by census begin, released by the RAII
    // guard member of p006_census::run when graph_compute_impl's scope exits - every path,
    // including a throwing census end(), releases the binding) ----
    inline thread_local fa_run * g_cur = nullptr;

    struct pending_sparse {
        bool                 set  = false;
        const ggml_tensor *  orig = nullptr; // the ORIGINAL FA op (pre-gather)
    };
    inline thread_local pending_sparse g_pend;

    struct binding_guard {
        fa_run * fa = nullptr;
        binding_guard() = default;
        binding_guard(const binding_guard &) = delete;
        binding_guard & operator=(const binding_guard &) = delete;
        ~binding_guard() {
            if (fa != nullptr) {
                g_cur       = nullptr;
                g_pend.set  = false; // a mark with no consumed note must not leak runs
                g_pend.orig = nullptr;
            }
        }
    };

    inline void begin_run(fa_run & fa, binding_guard & guard) {
        if (!armed()) {
            return;
        }
        g_cur       = &fa; // reset() is unnecessary: fa is a fresh per-run struct
        guard.fa    = &fa;
    }

    // fattn-sparse.cpp calls this directly before re-entering ggml_sycl_flash_attn_ext
    // with the gathered shallow copies (probe_spec col 55: "process-local flag raised at
    // the dst_c/dst_g re-entry, read+cleared inside the re-entered FA entry").
    inline void mark_sparse(const ggml_tensor * dst_orig) {
        if (!armed()) {
            return;
        }
        g_pend.set  = true;
        g_pend.orig = dst_orig;
    }

    // digest inputs of an FA op (probe_spec col 60; n_stream proxy = mask->ne[3]).
    inline uint64_t digest_of(const ggml_tensor * dst) {
        const ggml_tensor * Q    = dst->src[0];
        const ggml_tensor * K    = dst->src[1];
        const ggml_tensor * V    = dst->src[2];
        const ggml_tensor * mask = dst->src[3];
        return digest64(Q ? Q->ne[0] : 0, Q ? Q->ne[2] : 0, K ? K->ne[2] : 0,
                        K ? (int) K->type : 0, V ? (int) V->type : 0, mask != nullptr,
                        /*causal=*/ 0, // no causal op-param in this tree (mask-based FA)
                        mask ? mask->ne[3] : 1);
    }

    // level-2: sample ONE mask row (row 0 of the ORIGINAL op's mask) with a D2H memcpy.
    // Never a kernel launch; never at level < 2; cap 32 sampled calls per census run
    // (probe_spec §3 cost rule). Silently skipped while a queue is recording (graph
    // capture) or on any device error (the probe is observational).
    inline void sample_mask_row(ggml_backend_sycl_context & ctx, const ggml_tensor * dst) {
        fa_run * fa = g_cur;
        if (fa == nullptr || ps().level < 2) {
            return;
        }
        if (fa->l2_sampled >= 32) {
            return;
        }
        const ggml_tensor * mask = dst->src[3];
        if (mask == nullptr || mask->data == nullptr || mask->ne[0] <= 0) {
            return;
        }
        int64_t n = mask->ne[0];
        if (n > 262144) {
            n = 262144; // 512 KiB cap at f16
        }
        try {
            dpct::queue_ptr stream = ctx.stream();
            if (stream->ext_oneapi_get_state() == sycl::ext::oneapi::experimental::queue_state::recording) {
                return;
            }
            std::vector<uint16_t> buf((size_t) n);
            stream->memcpy(buf.data(), mask->data, (size_t) n * sizeof(sycl::half));
            stream->wait();
            int64_t finite = 0, nz = 0;
            for (int64_t i = 0; i < n; ++i) {
                const float x = half2float_bits(buf[(size_t) i]);
                if (x == x && x != 1.0f / 0.0f && x != -1.0f / 0.0f) { // finite
                    finite++;
                    if (x != 0.0f) {
                        nz++;
                    }
                }
            }
            fa->mask_rows++;
            fa->mask_finite += finite;
            fa->mask_nz     += nz;
            fa->l2_sampled++;
        } catch (...) {
            // observational: a failed sample never disturbs the run; fa_mask_rows keeps
            // the count of successfully sampled rows, so gaps are visible in the TSV.
        }
    }

    // fattn.cpp calls this right after ggml_sycl_get_best_fattn_kernel() selected fk and
    // before the switch dispatches it (probe_spec §2: 計装点 = kernel 選択直後).
    inline void note_selection(ggml_backend_sycl_context & ctx, const ggml_tensor * dst,
                               int best_fk) {
        if (!armed()) {
            return;
        }
        fa_run * fa = g_cur;
        if (fa == nullptr) {
            return; // census off: probe has nowhere to accumulate -> zero behavior
        }

        // kernel branch of THIS call (post-gather op for sparse re-entries)
        int64_t b;
        switch (best_fk) {
            case BEST_FK_VEC:    b = FA_BR_VEC;    break;
            case BEST_FK_ONEDNN: b = FA_BR_ONEDNN; break;
            case BEST_FK_TILE:   b = FA_BR_TILE;   break;
            case BEST_FK_MKL:    b = FA_BR_MKL;    break;
            case BEST_FK_DPAS:
                {
                    const int v = ggml_sycl_flash_attn_ext_dpas_variant(ctx.device, dst);
                    b = (v == 5) ? FA_BR_SG8 : (v == 4) ? FA_BR_XE2 : FA_BR_NONE;
                }
                break;
            default:             b = FA_BR_NONE;   break;
        }

        const bool sparse      = g_pend.set;
        const ggml_tensor * og = sparse ? g_pend.orig : dst;
        g_pend.set  = false;
        g_pend.orig = nullptr;

        if (sparse) {
            if (b == FA_BR_XE2) {
                b = FA_BR_S_XE2;
            } else if (b == FA_BR_SG8) {
                b = FA_BR_S_SG8;
            } else if (b == FA_BR_MKL) {
                b = FA_BR_S_MKL;
            }
            // else: sparse -> {ONEDNN,VEC,TILE} keeps the dense code with fa_sparse=1
            // (documented deviation; readable as an anomaly signal - header comment).
        }

        // original-op fields (probe_spec cols 56/57/59/60); dst = THIS (post-gather) op
        const ggml_tensor * K_eff = dst->src[1];
        const int64_t n_kv_eff    = K_eff ? K_eff->ne[1] : 0; // gathered width when sparse
        const ggml_tensor * K_org = og ? og->src[1] : nullptr;
        const int64_t n_kv        = K_org ? K_org->ne[1] : 0; // real KV length
        const ggml_tensor * Q_org = og ? og->src[0] : nullptr;
        const int64_t q_rows      = Q_org ? Q_org->ne[1] : 0;
        const int64_t sel_cap     = og ? ggml_get_op_params_i32(og, 4) : 0;
        const uint64_t digest     = og ? digest_of(og) : 0;

        fa->note(b, sparse ? 1 : 0, q_rows, n_kv, n_kv_eff, sel_cap, digest);
        if (sparse || best_fk != BEST_FK_NONE) {
            sample_mask_row(ctx, og); // level-2 only; row 0 of the ORIGINAL mask
        }
    }

} // namespace p008_probe

#endif // GGML_SYCL_P008_FA_PROBE_HPP
