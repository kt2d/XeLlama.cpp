// S8-07 (packet-008 option 3) offline CPU unit test for the relaxed sparse-FA
// decode gate CORE (ggml/src/ggml-sycl/fattn-sparse-gate.hpp).
//
// Branch policy: p008-fa is promoted by OWNER DECISION ONLY (plan D6).
//
// CPU-only: compiles the EXACT header the backend includes (no ggml.h, no
// <sycl>) and checks the machines whose behavior S8-08/S8-09 depend on:
//   1. sparse_fa_parse_qmax - env gate incl. the fail-CLOSED invalid inputs
//   2. sparse_fa_q_gate     - OFF non-interference (qmax==1 == historical
//                             Q->ne[1] == 1) + relaxed multi-row conditions
//                             (S8-06C F-03: mask rows, oneDNN)
//   3. sparse_fa_gather_width - production widths incl. the q=3 row added by
//                             S8-06C (6,656 / threshold 13,312 / TILE class)
//                             + identity with GGML_PAD's bit pattern
//   4. combined firing table - short structurally OFF, 40k/108k fire,
//                             boundaries, decode (q==1) threshold unchanged
//
// Exit 0 = all checks pass. Prints one [CASE] line per check group.
#include "fattn-sparse-gate.hpp"

#include <cstdio>
#include <cstring>
#include <initializer_list>  // range-for over { 0, 1 } (GCC 12 strictness)

static int g_fail = 0;
static int g_pass = 0;

#define CHECK(cond, name)                                                          \
    do {                                                                           \
        if (cond) {                                                                \
            g_pass++;                                                              \
        } else {                                                                   \
            std::printf("[CASE] FAIL %s (%s:%d)\n", (name), __FILE__, __LINE__);   \
            g_fail++;                                                              \
        }                                                                          \
    } while (0)

#define CHECKF(cond, fmt, ...)                                                     \
    do {                                                                           \
        if (cond) {                                                                \
            g_pass++;                                                              \
        } else {                                                                   \
            std::printf("[CASE] FAIL " fmt " (%s:%d)\n", __VA_ARGS__, __FILE__,    \
                        __LINE__);                                                 \
            g_fail++;                                                              \
        }                                                                          \
    } while (0)

// reference GGML_PAD from ggml.h (must stay the bit pattern the helper uses)
static int64_t ref_ggml_pad(int64_t x, int64_t y) {
    return (x + y - 1) & ~(y - 1);
}

int main() {
    // ---- 1. parse: unset/empty -> 1 (OFF); "1".."8" pass; everything else -1 ----
    CHECK(sparse_fa_parse_qmax(nullptr) == 1, "parse: unset -> default 1 (OFF)");
    CHECK(sparse_fa_parse_qmax("")      == 1, "parse: empty -> default 1 (OFF)");
    CHECK(sparse_fa_parse_qmax("1")     == 1, "parse: '1' -> 1");
    CHECK(sparse_fa_parse_qmax("2")     == 2, "parse: '2' -> 2");
    CHECK(sparse_fa_parse_qmax("3")     == 3, "parse: '3' -> 3");
    CHECK(sparse_fa_parse_qmax("4")     == 4, "parse: '4' -> 4");
    CHECK(sparse_fa_parse_qmax("8")     == 8, "parse: '8' -> 8 (limit)");
    CHECK(sparse_fa_parse_qmax("0")     == -1, "parse: '0' invalid (fail-closed input)");
    CHECK(sparse_fa_parse_qmax("9")     == -1, "parse: '9' invalid (> limit)");
    CHECK(sparse_fa_parse_qmax("10")    == -1, "parse: '10' invalid");
    CHECK(sparse_fa_parse_qmax("-1")    == -1, "parse: '-1' invalid");
    CHECK(sparse_fa_parse_qmax("+2")    == -1, "parse: '+2' invalid (no sign)");
    CHECK(sparse_fa_parse_qmax("02")    == -1, "parse: '02' invalid (no leading zero)");
    CHECK(sparse_fa_parse_qmax(" 2")    == -1, "parse: ' 2' invalid (no trimming)");
    CHECK(sparse_fa_parse_qmax("2 ")    == -1, "parse: '2 ' invalid");
    CHECK(sparse_fa_parse_qmax("2x")    == -1, "parse: '2x' invalid");
    CHECK(sparse_fa_parse_qmax("on")    == -1, "parse: 'on' invalid");
    CHECK(sparse_fa_parse_qmax("2,4")   == -1, "parse: '2,4' invalid");
    CHECK(sparse_fa_parse_qmax("0x2")   == -1, "parse: '0x2' invalid");
    CHECK(sparse_fa_parse_qmax("99999999999999999999") == -1, "parse: huge invalid");
    std::printf("[CASE] parse_qmax done (pass=%d fail=%d)\n", g_pass, g_fail);

    // ---- 2a. OFF non-interference: qmax==1 gate == historical (q == 1) -------
    // Historical behavior: engage iff q == 1, for ANY mask rows / onednn.
    for (int64_t q = 1; q <= 64; ++q) {
        const int64_t masks[] = { 1, 2, q, 4096 };
        for (int64_t m : masks) {
            for (int od : { 0, 1 }) {
                const int g = sparse_fa_q_gate(q, 1, m, od);
                CHECKF((q == 1) == (g >= 0), "OFF: q=%lld m=%lld od=%d engage=%d",
                       (long long) q, (long long) m, od, g >= 0);
                CHECKF(q == 1 ? g == 0 : g == -1, "OFF: q=%lld path code", (long long) q);
            }
        }
    }
    std::printf("[CASE] qmax==1 historical equivalence done (pass=%d fail=%d)\n",
                g_pass, g_fail);

    // ---- 2b. relaxed qmax==4: q==1 keeps legacy path; 2..4 ride; else reject ---
    for (int64_t q = 2; q <= 4; ++q) {
        CHECK(sparse_fa_q_gate(q, 4, q, 0) == 1, "ON: q in 2..4, rows match, onednn off -> ride");
        CHECK(sparse_fa_q_gate(q, 4, 1, 0) == -1, "ON: broadcast mask (rows==1) -> reject (F-03#1)");
        CHECK(sparse_fa_q_gate(q, 4, q + 1, 0) == -1, "ON: mask rows mismatch -> reject");
        CHECK(sparse_fa_q_gate(q, 4, q, 1) == -1, "ON: onednn on -> reject (F-03#2)");
    }
    CHECK(sparse_fa_q_gate(1, 4, 1, 0) == 0, "ON: q==1 -> legacy path regardless of qmax");
    CHECK(sparse_fa_q_gate(1, 4, 4, 1) == 0, "ON: q==1 legacy ignores mask rows/onednn");
    for (int64_t q = 5; q <= 64; ++q) {
        CHECK(sparse_fa_q_gate(q, 4, q, 0) == -1, "ON: q=5..63 -> reject (qmax cap)");
    }
    // qmax boundary values behave identically
    CHECK(sparse_fa_q_gate(3, 3, 3, 0) == 1, "qmax=3: q=3 rides");
    CHECK(sparse_fa_q_gate(4, 3, 4, 0) == -1, "qmax=3: q=4 rejected");
    CHECK(sparse_fa_q_gate(8, 8, 8, 0) == 1, "qmax=8: q=8 rides (limit)");
    std::printf("[CASE] relaxed gate done (pass=%d fail=%d)\n", g_pass, g_fail);

    // ---- 3. gather width: production table + PAD identity --------------------
    // n_sel = 2051, margin = 256, pad = 256 (production derivation, fa_dispatch §2)
    const int64_t n_sel = 2051, margin = 256, pad = 256;
    const int64_t want_w[] = { 2560, 4608, 6656, 8704 };   // q = 1/2/3/4
    const int64_t want_th[] = { 5120, 9216, 13312, 17408 }; // ratio: 2 * width
    for (int64_t q = 1; q <= 4; ++q) {
        const int64_t w = sparse_fa_gather_width(q, n_sel, margin, pad);
        CHECKF(w == want_w[q - 1], "width q=%lld: %lld != %lld", (long long) q,
               (long long) w, (long long) want_w[q - 1]);
        CHECKF(2 * w == want_th[q - 1], "threshold q=%lld: %lld", (long long) q,
               (long long) (2 * w));
        CHECKF(w == ref_ggml_pad(q * n_sel + margin, pad), "width q=%lld == GGML_PAD",
               (long long) q);
    }
    // legacy q==1 formula identity over a range of (n_sel, margin)
    for (int64_t ns = 1; ns <= 4096; ns += 7) {
        for (int64_t mg = 0; mg <= 512; mg += 64) {
            CHECK(sparse_fa_gather_width(1, ns, mg, pad) ==
                  ref_ggml_pad(ns + mg, pad), "width(q=1) legacy identity");
        }
    }
    std::printf("[CASE] gather width done (pass=%d fail=%d)\n", g_pass, g_fail);

    // ---- 4. combined firing table (gate >= 0 && 2*width <= n_kv) -------------
    // decode(q==1) threshold 5120 unchanged; verify rides need >= 9216/13312/17408;
    // short ctx (<= 1024) is structurally OFF for every q (9x below the q=2 gate).
    struct Cell { int64_t n_kv; int64_t q; int qmax; bool fire; };
    const Cell cells[] = {
        // short: every q, both qmax settings -> OFF (thresholds 9x above)
        {  768, 1, 1, false }, {  768, 1, 4, false },
        { 1024, 2, 4, false }, { 1024, 4, 4, false }, { 1024, 4, 1, false },
        // q==1 decode fires exactly at the historical 5120 (both qmax)
        { 5119, 1, 1, false }, { 5119, 1, 4, false },
        { 5120, 1, 1, true  }, { 5120, 1, 4, true  },
        // q==1 must NEVER fire because of another q's threshold: unchanged gate
        // boundaries for the relaxed rows (q2/q3/q4)
        { 9215,  2, 4, false }, { 9216,  2, 4, true  },
        { 13311, 3, 4, false }, { 13312, 3, 4, true  },
        { 17407, 4, 4, false }, { 17408, 4, 4, true  },
        // with qmax==1 the relaxed rows stay OFF (env-off non-interference)
        { 40192,  2, 1, false }, { 40192,  3, 1, false }, { 40192,  4, 1, false },
        { 109312, 2, 1, false }, { 109312, 3, 1, false }, { 109312, 4, 1, false },
        // production contexts with qmax==4: verify rides fire (40k/108k measured
        // n_kv from S8-04/S8-05 canon)
        { 40192,  2, 4, true }, { 40192,  3, 4, true }, { 40192,  4, 4, true },
        { 109312, 2, 4, true }, { 109312, 3, 4, true }, { 109312, 4, 4, true },
        // needle ctx 28,672 (>= 17,408): gate arm rides automatically (F-05 note)
        { 28672, 4, 4, true }, { 28672, 4, 1, false },
    };
    for (const Cell & c : cells) {
        const int  g = sparse_fa_q_gate(c.q, c.qmax, c.q, 0);  // production mask/onednn
        const bool fire = g >= 0 &&
            2 * sparse_fa_gather_width(c.q, n_sel, margin, pad) <= c.n_kv;
        CHECKF(fire == c.fire, "fire n_kv=%lld q=%lld qmax=%d: got %d want %d",
               (long long) c.n_kv, (long long) c.q, c.qmax, (int) fire, (int) c.fire);
    }
    // monotone scan: with qmax==1 the firing set must equal the historical set
    // {q==1 && 2*PAD(n_sel+margin) <= n_kv} over a wide n_kv sweep
    for (int64_t n_kv = 0; n_kv <= 120000; n_kv += 137) {
        for (int64_t q = 1; q <= 64; ++q) {
            const int  g    = sparse_fa_q_gate(q, 1, q, 0);
            const bool fire = g >= 0 &&
                2 * sparse_fa_gather_width(q, n_sel, margin, pad) <= n_kv;
            const bool hist = (q == 1) &&
                (2 * ref_ggml_pad(n_sel + margin, pad) <= n_kv);
            CHECKF(fire == hist, "OFF sweep n_kv=%lld q=%lld", (long long) n_kv,
                   (long long) q);
        }
    }
    std::printf("[CASE] combined firing table done (pass=%d fail=%d)\n", g_pass, g_fail);

    std::printf("%s: %d checks, %d failures\n",
                g_fail == 0 ? "TEST_S807_GATE_OK" : "TEST_S807_GATE_FAILED",
                g_pass + g_fail, g_fail);
    return g_fail == 0 ? 0 : 1;
}
