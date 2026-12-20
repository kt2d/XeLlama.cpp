// S8-07 (packet-008 selected option 3): pure decision helpers for the relaxed
// sparse-FA decode gate (GGML_SYCL_SPARSE_FA_QMAX).
//
// Branch policy: p008-fa is promoted by OWNER DECISION ONLY (plan D6) - never
// merge without an explicit owner ruling.
//
// Header-only and dependency-free (no ggml.h, no <sycl>) so the CPU unit test
// (p008_fa/test_s807_gate.cpp) compiles the EXACT functions the backend uses,
// mirroring the S8-02 p008_fa_probe_core.hpp pattern.
//
// Default qmax = 1 must reproduce the historical single-token decode gate
// exactly: the call sites keep every predicate below in the same positions the
// inline checks had before S8-07, and qmax == 1 makes every q > 1 call take
// the same dense fallback it takes today (complete env-off non-interference).
#ifndef GGML_SYCL_FATTN_SPARSE_GATE_HPP
#define GGML_SYCL_FATTN_SPARSE_GATE_HPP

#include <cstdint>
#include <cstdlib>

// Inclusive bounds for GGML_SYCL_SPARSE_FA_QMAX. The cap (8) keeps a typo'd
// env value from opening huge multi-row gather allocations on prefill-failed
// q = 32..63 ubatches (Challenge S8-06C F-03 #3); production never needs more
// than DFlash n_max + 1 = 4.
#define SPARSE_FA_QMAX_MIN     1
#define SPARSE_FA_QMAX_DEFAULT 1
#define SPARSE_FA_QMAX_LIMIT   8

// Parse the raw GGML_SYCL_SPARSE_FA_QMAX value (nullptr when the env is unset).
//   unset / ""   -> SPARSE_FA_QMAX_DEFAULT (env-off: today's exact behavior)
//   "1" .. "8"   -> that value
//   anything else (0, negative, "+2", "01", " 1", "1 ", non-numeric, > 8) -> -1
// The caller MUST refuse to start on -1 (fail-CLOSED, S8-02 acceptance-4
// precedent): silently clamping would hide a typo as a silent behavior change.
static inline int sparse_fa_parse_qmax(const char * raw) {
    if (raw == nullptr || raw[0] == '\0') {
        return SPARSE_FA_QMAX_DEFAULT;
    }
    // strict decimal: every character must be a digit, no leading zero, no
    // sign, no surrounding whitespace (same strictness as the S8-02 probe gate)
    if (raw[0] == '0') { // "0" itself is out of range; "01" is rejected too
        return -1;
    }
    for (const char * p = raw; *p != '\0'; ++p) {
        if (*p < '0' || *p > '9') {
            return -1;
        }
    }
    const long v = std::strtol(raw, nullptr, 10);
    if (v < SPARSE_FA_QMAX_MIN || v > SPARSE_FA_QMAX_LIMIT) {
        return -1;
    }
    return (int) v;
}

// Gathered width for q query rows riding one union gather: the worst-case
// union of the q rows is q * n_sel columns, plus the always-attended slack
// (margin), padded up to the FA K tile. q == 1 reproduces the historical
// PAD(n_sel + margin, pad) exactly; the pad expression is the same bit
// pattern as GGML_PAD (pad must be a power of two; SPARSE_FA_PAD is 256).
static inline int64_t sparse_fa_gather_width(int64_t q, int64_t n_sel, int64_t margin, int64_t pad) {
    return (q * n_sel + margin + pad - 1) & ~(pad - 1);
}

// Relaxed decode-branch Q gate (replaces the historical Q->ne[1] != 1 test).
// Inputs: q = Q->ne[1] (always >= 1), qmax = parsed env value,
// mask_rows = mask->ne[1], onednn = g_ggml_sycl_fa_onednn.
// Returns:
//    0  engage the historical single-row path (q == 1; for every qmax >= 1
//       this is exactly the pre-S8-07 gate's behavior for single-token decode)
//    1  engage the relaxed multi-row ride (2 <= q <= qmax). It additionally
//       requires mask_rows == q: the union/gather read mask at r * mask_s1 for
//       r < q, which a broadcast mask (ne[1] == 1) would read out of bounds
//       (Challenge S8-06C F-03 #1; mirrors the prefill gate), and it forbids
//       the oneDNN re-dispatch, whose staging buffers reserved after dst cannot
//       back gathered views (S8-06C F-03 #2; the MKL side structurally never
//       takes q = 2..4 - Q >= 32 gate - so no extra condition is needed there)
//   -1  reject: fall back to the dense FA chain, like today for every q > 1.
//       With qmax == 1 (default) this arm covers ALL q > 1 calls, so the
//       default predicate q > qmax is equivalent to the historical != 1 test.
static inline int sparse_fa_q_gate(int64_t q, int qmax, int64_t mask_rows, int onednn) {
    if (q > (int64_t) qmax) {
        return -1;
    }
    if (q == 1) {
        return 0;
    }
    if (mask_rows != q) {
        return -1;
    }
    if (onednn != 0) {
        return -1;
    }
    return 1;
}

#endif // GGML_SYCL_FATTN_SPARSE_GATE_HPP
