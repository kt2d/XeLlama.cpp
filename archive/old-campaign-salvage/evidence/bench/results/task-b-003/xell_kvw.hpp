// xell_kvw.hpp — xellama-patch P1a: q8_0 KV-write kernel matching the
// authoritative quantize_row_q8_0_ref byte face (owner P-B4-②/P-B9-②).
//
// Knob: XELLAMA_KVW_Q8_0=1 (env, default OFF — knob-off executes the vanilla
// pin path unchanged, `45_ggml_integration_design.md` §2.3). Read once per
// process.
//
// Math source: xellama campaign asset kernels/kvcache.cpp KvQ8K (transcribed
// verbatim) + integer-domain CR helpers from kernels/ops.h (sycl_cr_div /
// sycl_round_away / sycl_mul_rn) — compiler-independent RNE div/mul and
// half-AWAY rounding, byte-credential: TASK-IMP-002 12/12 cells vs
// quantize_row_q8_0_ref (44_ §B4.2) and BG-0 asset face
// (30_implement/TASK-B-003.md §5.1, owner-accepted R2 evidence).
//
// vs pin cpy_blck_f32_q8_0 (cpy.hpp:46): (a) id composition ref rule
// 1/cr(amax/127) instead of cr(127/amax); (b) rounding half-AWAY
// (roundf face) instead of sycl::rint half-to-even; (c) CR mul instead of
// bare f32 mul. q5_1 and all other types: UNTOUCHED (P-B9-②-1/2).
//
// Index decomposition mirrors the pin's own set_rows_sycl_q ladder
// (set_rows.cpp:68-105) exactly — shape-compatible with the cpy_k merged-GQA
// view (no fixed-head_dim constraint; gate G3 = ne00 % QK8_0 == 0).
#ifndef XELLAMA_PATCH_XELL_KVW_HPP
#define XELLAMA_PATCH_XELL_KVW_HPP

#include "ggml-impl.h" // GGML_LOG_INF / GGML_ABORT

#include <cstdint>
#include <cstdlib>

namespace xell_kvw {

// ---------------------------------------------------------------- knob (§2.3)
static inline bool q8_0_enabled() {
    static const bool enabled = [] {
        const char * v = std::getenv("XELLAMA_KVW_Q8_0");
        const bool on = v && v[0] == '1';
        GGML_LOG_INFO("xellama-patch setrows-kvw pin ab789a246 knob=%s\n",
                     on ? "on" : "off");
        return on;
    }();
    return enabled;
}

// CR helpers — verbatim transcription of xellama/kernels/ops.h:177-256
// (TASK-IMP-002 integer-domain correctly-rounded f32 helpers).
inline float cr_div(float x, float y) {
    const uint32_t bx = sycl::bit_cast<uint32_t>(x);
    const uint32_t by = sycl::bit_cast<uint32_t>(y);
    const uint32_t s = (bx ^ by) & 0x80000000u;
    const int ea = (int)((bx >> 23) & 0xFFu), eb = (int)((by >> 23) & 0xFFu);
    if (ea == 0 || eb == 0 || ea == 0xFF || eb == 0xFF) return x / y;
    const uint64_t mx = ((uint64_t)(bx & 0x7FFFFFu) | 0x800000u) << 26;
    const uint64_t my = ((uint64_t)(by & 0x7FFFFFu) | 0x800000u);
    uint64_t q = 0, r = 0;
    for (int i = 49; i >= 0; --i) {                    // mx < 2^50
        r = (r << 1) | ((mx >> (uint32_t)i) & 1u);
        if (r >= my) { r -= my; q |= 1ull << (uint32_t)i; }
    }
    // q = floor(mx/my) in (2^25, 2^27]; value = (q/2^26)*2^(ea-eb) + tail.
    uint32_t mant; int e;                              // e = biased exponent
    bool sticky; bool rnd;
    if (q >> 26) {                                     // mantissa 1.0..2.0
        mant  = (uint32_t)(q >> 3);
        rnd   = (q >> 2) & 1u;
        sticky = (r != 0u) || ((q & 3u) != 0u);
        e = ea - eb + 127;
    } else {                                           // mantissa 0.5..1.0
        mant  = (uint32_t)(q >> 2);
        rnd   = (q >> 1) & 1u;
        sticky = (r != 0u) || ((q & 1u) != 0u);
        e = ea - eb + 126;
    }
    if (rnd && (sticky || (mant & 1u))) { ++mant; if (mant >> 24) { mant >>= 1; ++e; } }
    if (e <= 0 || e >= 255) return x / y;              // sub/overflow (LIM)
    return sycl::bit_cast<float>(s | ((uint32_t)e << 23) | (mant & 0x7FFFFFu));
}

inline int32_t round_away(float v) {
    const uint32_t b = sycl::bit_cast<uint32_t>(sycl::fabs(v));
    const int e = (int)(b >> 23) - 127;               // biased exponent
    uint32_t q = 0;
    if (e >= 23) {                       // already an integer float (exact
        const int32_t r = (int32_t)sycl::fabs(v);   // under any cvt mode)
        return v < 0.0f ? -r : r;
    }
    if (e >= -1) {                                 // |v| >= 0.5
        const uint32_t mant = (b & 0x7fffffu) | 0x800000u;
        const uint32_t sh = (uint32_t)(23 - e);    // 1..24
        q = (mant + (1u << (sh - 1))) >> sh;       // half ADD = ties-AWAY
    }
    return (int32_t)(v < 0.0f ? -(int32_t)q : (int32_t)q);
}

inline float mul_rn(float a, float b) {
    const uint32_t ba = sycl::bit_cast<uint32_t>(a);
    const uint32_t bb = sycl::bit_cast<uint32_t>(b);
    const uint32_t s = (ba ^ bb) & 0x80000000u;
    const uint32_t ea = (ba >> 23) & 0xFFu, eb = (bb >> 23) & 0xFFu;
    if (ea == 0u || eb == 0u || ea == 0xFFu || eb == 0xFFu) return a * b;
    const uint64_t p = ((uint64_t)(ba & 0x7FFFFFu) | 0x800000u) *
                       ((uint64_t)(bb & 0x7FFFFFu) | 0x800000u);   // 46..48 bits
    uint32_t m, rem, half; int e;                                   // e = biased exp
    if (p >> 47) { m = (uint32_t)(p >> 24); rem = (uint32_t)p & 0xFFFFFFu;
                   half = 1u << 23; e = (int)ea + (int)eb - 126; }
    else         { m = (uint32_t)(p >> 23); rem = (uint32_t)p & 0x7FFFFFu;
                   half = 1u << 22; e = (int)ea + (int)eb - 127; }
    m += (rem > half || (rem == half && (m & 1u)));                 // RNE
    if (m >> 24) { m >>= 1; ++e; }                                  // mant carry
    if (e >= 254) return a * b;                                     // inf path (LIM)
    if (e <= 0)   return sycl::bit_cast<float>(s);                      // flush to +-0 (LIM)
    return sycl::bit_cast<float>(s | ((uint32_t)e << 23) | (m & 0x7FFFFFu));
}

// Per-32-block body — verbatim asset KvQ8K math (kernels/kvcache.cpp:44-59):
// scalar amax scan; d = cr_div(amax,127); id = d ? cr_div(1,d) : 0 (ref rule,
// PRE-f16 d); qs = (int8_t) round_away(mul_rn(x, id)).
inline void xell_cpy_blck_f32_q8_0(const float * __restrict__ xi,
                                   block_q8_0 * __restrict__ dsti) {
    float amax = 0.0f;
    for (int j = 0; j < QK8_0; ++j) {
        amax = sycl::fmax(amax, sycl::fabs(xi[j]));
    }
    const float d  = cr_div(amax, 127.0f);
    const float id = d ? cr_div(1.0f, d) : 0.0f;
    dsti->d = sycl::half(d);
    for (int j = 0; j < QK8_0; ++j) {
        dsti->qs[j] = (int8_t) round_away(mul_rn(xi[j], id));
    }
}

} // namespace xell_kvw

// Launcher: same argument bundle and index ladder as set_rows_sycl_q
// (set_rows.cpp:40-111), q8_0 specialization. Gates per
// `45_ggml_integration_design.md` §3.2 (G3/G5; G1/G2 asserted upstream at
// ggml_sycl_op_set_rows — mirror kept for defense against graph-shape drift).
template <typename TIn, typename TIdx>
static void xell_set_rows_q8_0(const char * __restrict__ src0_d,
                               const TIdx * __restrict__ src1_d,
                               block_q8_0 * __restrict__ dst_d,
                               const int64_t ne00,
                               const int64_t ne01,
                               const int64_t ne02,
                               const int64_t ne03,
                               const int64_t ne10,
                               const int64_t ne11,
                               const int64_t ne12,
                               const int64_t ne13,
                               const size_t  nb00,
                               const size_t  nb01,
                               const size_t  nb02,
                               const size_t  nb03,
                               const size_t  nb10,
                               const size_t  nb11,
                               const size_t  nb12,
                               const size_t  nb13,
                               const size_t  nb1,
                               const size_t  nb2,
                               const size_t  nb3,
                               queue_ptr     stream) {
    // G3: rows must be whole q8_0 blocks (mirrors the pin quantize contract)
    if (ne00 % QK8_0 != 0) {
        GGML_ABORT("xellama-patch setrows-kvw G3 breach: ne00=%lld %% 32 != 0",
                   (long long) ne00);
    }
    // G5: row/idx contiguity (assumed by the pin ladder face)
    if (nb00 != sizeof(TIn) || nb10 != sizeof(TIdx)) {
        GGML_ABORT("xellama-patch setrows-kvw G5 breach: nb00=%zu nb10=%zu",
                   nb00, nb10);
    }
    GGML_UNUSED(ne10);
    GGML_UNUSED(ne13);
    GGML_UNUSED(nb13);

    const int64_t total_blocks = (ne00 * ne01 * ne02 * ne03) / QK8_0;
    constexpr int block_size   = 256;
    const int64_t grid_size    = (total_blocks + block_size - 1) / block_size;

    stream->parallel_for(sycl::nd_range<1>(grid_size * block_size, block_size), [=](sycl::nd_item<1> item_ct1) {
        const int64_t i = item_ct1.get_global_linear_id();
        if (i >= total_blocks) {
            return;
        }
        const int64_t i_base      = i * QK8_0;
        const int64_t i03         = i_base / (ne00 * ne01 * ne02);
        const int64_t rem1        = i_base - i03 * (ne00 * ne01 * ne02);
        const int64_t i02         = rem1 / (ne00 * ne01);
        const int64_t rem2        = rem1 - i02 * ne00 * ne01;
        const int64_t i01         = rem2 / ne00;
        const int64_t i00         = rem2 - i01 * ne00;
        const int64_t i12         = i03 % ne12;
        const int64_t i11         = i02 % ne11;
        const int64_t i10         = i01;
        const size_t  src_offset  = calculate_offset<3>({ nb01, nb02, nb03 }, { i01, i02, i03 });
        const char *  src_block   = src0_d + src_offset + i00 * sizeof(TIn);
        const size_t  src1_offset = calculate_offset<3>({ nb10, nb11, nb12 }, { i10, i11, i12 });
        const int64_t dst_row     = src1_d[src1_offset / sizeof(TIdx)];
        const size_t  dst_offset  =
            calculate_offset<3>({ nb1, nb2, nb3 }, { dst_row, i02, i03 }) +
            (i00 / QK8_0) * sizeof(block_q8_0);
        char * dst_block = reinterpret_cast<char *>(reinterpret_cast<char *>(dst_d) + dst_offset);
        if constexpr (std::is_same_v<TIn, float>) {
            xell_kvw::xell_cpy_blck_f32_q8_0(reinterpret_cast<const float *>(src_block),
                                             reinterpret_cast<block_q8_0 *>(dst_block));
        } else {
            float src_block_f32[QK8_0];
            const TIn * src_block_t = reinterpret_cast<const TIn *>(src_block);
            for (int j = 0; j < QK8_0; ++j) {
                src_block_f32[j] = (float) src_block_t[j];
            }
            xell_kvw::xell_cpy_blck_f32_q8_0(src_block_f32,
                                             reinterpret_cast<block_q8_0 *>(dst_block));
        }
    });
}

#endif // XELLAMA_PATCH_XELL_KVW_HPP
