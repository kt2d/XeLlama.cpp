// [TAG_P008_PROBE] packet-008 S8-02 FA probe CORE: level parsing, branch-id mapping,
// shape digest, and the per-census-run FA aggregation. Pure C++ (no ggml.h, no <sycl>):
// this unit is what the CPU-only unit test (p008_probe/test_fa_probe.cpp) compiles and
// exercises; the SYCL/ggml glue lives in p008_fa_probe.hpp.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// Spec canon: campaign/packets/logs/packet-008/S8-01/analysis/probe_spec.md (cols 54-64).
// Contract: host-side only; NO new SYCL kernels (the JIT cache must stay unpolluted).
// Columns are appended after census v2 col 53 (row_kind); the first 53 columns are a
// byte-prefix of every row, in both probe states. Probe OFF (GGML_SYCL_FA_PROBE unset/
// empty/0, or the census env unset) emits nothing: no banner (startup_check prints one
// only when the level is >= 1), no counters, no I/O. Invalid env value -> startup_check
// aborts the process (fail-CLOSED, acceptance S8-02 ④).
//
// Column layout (census v2 53 cols + these 11, cols 54-64):
//   54 fa_branch     enum: 0=none 1=sparse->DPAS-Xe2 2=sparse->DPAS-sg8 3=sparse->MKL
//                    4=DPAS-Xe2 5=DPAS-sg8 6=MKL 7=ONEDNN 8=VEC 9=TILE -1=mixed
//   55 fa_sparse     1 iff a sparse gather re-entry was consumed this run (max)
//   56 fa_q_rows     min Q->ne[1] of the ORIGINAL FA op (pre-gather); -1 = no FA call
//   57 fa_n_kv       max original K->ne[1] (real KV length)
//   58 fa_n_kv_eff   max effective read width: gathered n_kv_g when sparse, else fa_n_kv
//   59 fa_sel_cap    min original op_param[4] (n_sel; production QSA = 2051; 0 = unset)
//   60 fa_shape_digest  hex64 (16 lowercase hex chars) of the FIRST digest seen
//   61 fa_anom       bitmask (bit0..bit3 set at note(); bit4 at final_anomalies)
//   62 fa_mask_rows  level 2 only: D2H-sampled mask rows this run (<= 32 per run)
//   63 fa_mask_finite      level 2 only: finite element count over sampled rows (sum)
//   64 fa_mask_nonzero_finite  level 2 only: finite && != 0 element count (sum)
//
// Aggregation (probe_spec §3): run-wide FA calls (48 layers x n_g) are expected to agree.
// branch: all equal -> that value, else -1 + bit0. q_rows/sel_cap: min. n_kv/n_kv_eff:
// max (the +1 wiggle inside generation is negligible). sparse: max. digest: first kept;
// a differing later digest sets bit1. bit2 = n_kv_eff > n_kv. bit3 = sparse call with
// sel_cap <= 0. bit4 (decode/verify-labelled runs only, evaluated at row write): FA
// calls exist with the aggregated q_rows outside {1,2,3,4}.
//
// Sparse re-entry semantics: the ORIGINAL op's fields (q_rows, n_kv, sel_cap, digest)
// are carried from the mark made in fattn-sparse.cpp just before the re-entry; the
// post-gather op supplies n_kv_eff (= gathered K_g->ne[1]) and the kernel branch. A
// sparse call whose post-gather selection lands outside {Xe2, sg8, MKL} keeps the dense
// branch code 7/8/9 together with fa_sparse=1 (documented deviation from the spec table,
// which pre-maps only 1/2/3; S8-05 reads sparse+{8,9} as an anomaly signal).

#ifndef GGML_SYCL_P008_FA_PROBE_CORE_HPP
#define GGML_SYCL_P008_FA_PROBE_CORE_HPP

#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <cstring>

namespace p008_probe {

    // ---- branch ids (probe_spec col 54) ----
    enum fa_branch : int {
        FA_BR_NONE        =  0,
        FA_BR_S_XE2       =  1, // sparse gather -> DPAS-Xe2
        FA_BR_S_SG8       =  2, // sparse gather -> DPAS-sg8
        FA_BR_S_MKL       =  3, // sparse gather -> MKL
        FA_BR_XE2         =  4,
        FA_BR_SG8         =  5,
        FA_BR_MKL         =  6,
        FA_BR_ONEDNN      =  7,
        FA_BR_VEC         =  8,
        FA_BR_TILE        =  9,
        FA_BR_MIXED       = -1,
    };

    // ---- fa_anom bits (probe_spec col 61) ----
    enum fa_anom_bit : uint64_t {
        FA_ANOM_BRANCH_MIXED = 1ull << 0,
        FA_ANOM_SHAPE_MIXED  = 1ull << 1,
        FA_ANOM_EFF_GT_NKV   = 1ull << 2,
        FA_ANOM_SPARSE_NOCAP = 1ull << 3,
        FA_ANOM_QROWS_RANGE  = 1ull << 4,
    };

    // env GGML_SYCL_FA_PROBE parse: nullptr/""/"0" -> 0 (OFF); "1"/"2" -> level;
    // anything else -> -1 (invalid; the glue must fail-CLOSED at startup).
    // Strict: whitespace, signs and any other text are all invalid.
    inline int parse_level(const char * v) {
        if (v == nullptr || v[0] == '\0') {
            return 0;
        }
        if (std::strcmp(v, "0") == 0) {
            return 0;
        }
        if (std::strcmp(v, "1") == 0) {
            return 1;
        }
        if (std::strcmp(v, "2") == 0) {
            return 2;
        }
        return -1;
    }

    // FNV-1a 64, byte-wise. The digest input tuple is folded as fixed-order int64s.
    inline void fnv_bytes(uint64_t & h, const void * p, size_t n) {
        const unsigned char * b = (const unsigned char *) p;
        for (size_t i = 0; i < n; ++i) {
            h ^= (uint64_t) b[i];
            h *= 1099511628211ull;
        }
    }

    // shape digest inputs (probe_spec col 60): D = Q->ne[0] after the entry normalisation,
    // q_heads = Q->ne[2], kv_heads = K->ne[2], k_type/v_type = ggml type enums,
    // has_mask = mask != NULL, causal is CONSTANT 0 in this tree (FLASH_ATTN_EXT carries
    // no causal op-param; the dispatch is mask-based -> production reads causal=0),
    // n_stream = mask ? mask->ne[3] : 1 (llama-graph stream dim proxy).
    inline uint64_t digest64(int64_t D, int64_t q_heads, int64_t kv_heads,
                             int k_type, int v_type, int has_mask, int causal,
                             int64_t n_stream) {
        uint64_t h = 14695981039346656037ull;
        const int64_t vals[5] = { D, q_heads, kv_heads, has_mask ? 1 : 0, n_stream };
        for (int i = 0; i < 5; ++i) {
            fnv_bytes(h, &vals[i], sizeof(int64_t));
        }
        const int32_t t[3] = { k_type, v_type, causal != 0 ? 1 : 0 };
        fnv_bytes(h, t, sizeof(t));
        return h;
    }

    // IEEE half -> float without <sycl> (level-2 mask stats run on the raw D2H bits).
    inline float half2float_bits(uint16_t h) {
        const uint32_t sign = (uint32_t) (h >> 15) << 31;
        const uint32_t e    = (h >> 10) & 0x1F;
        const uint32_t m    = h & 0x3FF;
        uint32_t      f     = 0;
        if (e == 0) {
            if (m == 0) {
                f = sign; // +-0
            } else {      // subnormal: renormalize
                int      shift = -1;
                uint32_t mm    = m;
                while ((mm & 0x400) == 0) {
                    mm <<= 1;
                    shift++;
                }
                f = sign | (((uint32_t) (127 - 15 - shift)) << 23) | ((mm & 0x3FF) << 13);
            }
        } else if (e == 0x1F) {
            f = sign | 0x7F800000u | ((uint32_t) m << 13); // inf / nan
        } else {
            f = sign | (((uint32_t) (e + (127 - 15))) << 23) | ((uint32_t) m << 13);
        }
        float out;
        std::memcpy(&out, &f, sizeof(out));
        return out;
    }

    // per-census-run aggregation; embedded into p006_census::run and appended to the row
    struct fa_run {
        uint64_t calls  = 0;   // FA note()s this run (internal; census n_fa counts FA nodes)
        int64_t  branch = 0;   // FA_BR_NONE until the first note; FA_BR_MIXED when mixed
        int64_t  sparse = 0;   // max
        int64_t  q_rows = -1;  // min; -1 = no FA call
        int64_t  n_kv   = 0;   // max (original op)
        int64_t  n_kv_eff = 0; // max (effective read width)
        int64_t  sel_cap  = -1;// min; -1 = no FA call (0 is a legal n_sel=unset value)
        uint64_t digest = 0;   // first seen; 0 = none
        uint64_t anom   = 0;
        // level-2 mask sampling (diagnostics only; 0 rows when the level is < 2)
        int64_t  mask_rows   = 0;
        int64_t  mask_finite = 0;
        int64_t  mask_nz     = 0;
        int      l2_sampled  = 0; // sampled-call counter (cap 32 per run, probe_spec §3)

        // one FA call. branch_pre = mapped branch id with the mapping rule
        // (sparse ? {Xe2->1, sg8->2, MKL->3, else keep} applied by the glue).
        void note(int64_t branch_pre, int64_t sparse_pre, int64_t q_rows_pre,
                  int64_t n_kv_pre, int64_t n_kv_eff_pre, int64_t sel_cap_pre,
                  uint64_t digest_pre) {
            if (calls == 0) {
                branch  = branch_pre;
                q_rows  = q_rows_pre;
                sel_cap = sel_cap_pre;
                digest  = digest_pre;
            } else {
                if (branch != branch_pre && branch != FA_BR_MIXED) {
                    branch = FA_BR_MIXED;
                    anom  |= FA_ANOM_BRANCH_MIXED;
                }
                if (digest != digest_pre) {
                    anom |= FA_ANOM_SHAPE_MIXED; // first digest is kept
                }
                if (q_rows_pre < q_rows) {
                    q_rows = q_rows_pre;
                }
                if (sel_cap_pre < sel_cap) {
                    sel_cap = sel_cap_pre;
                }
            }
            if (sparse_pre > sparse) {
                sparse = sparse_pre;
            }
            if (n_kv_pre > n_kv) {
                n_kv = n_kv_pre;
            }
            if (n_kv_eff_pre > n_kv_eff) {
                n_kv_eff = n_kv_eff_pre;
            }
            if (n_kv_eff_pre > n_kv_pre) {
                anom |= FA_ANOM_EFF_GT_NKV;
            }
            if (sparse_pre != 0 && sel_cap_pre <= 0) {
                anom |= FA_ANOM_SPARSE_NOCAP;
            }
            calls++;
        }

        // completed at census end(): bit4 applies only to decode/verify-labelled rows
        // (label from p006_census::end; any other label never evaluates bit4).
        void final_anomalies(const char * label) {
            if (label != nullptr &&
                (std::strcmp(label, "decode") == 0 || std::strcmp(label, "verify") == 0)) {
                if (calls == 0 || q_rows < 1 || q_rows > 4) {
                    anom |= FA_ANOM_QROWS_RANGE;
                }
            }
        }
    };

    // append the 11 probe fields ("\t..." + "\n") after the 53-column census v2 row.
    // digest prints as 16 lowercase hex chars (fixed width, machine-parseable).
    inline void append_row(FILE * out, const fa_run & fa) {
        std::fprintf(out,
                     "\t%" PRId64 "\t%" PRId64 "\t%" PRId64 "\t%" PRId64 "\t%" PRId64
                     "\t%" PRId64 "\t%016llx\t%" PRIu64 "\t%" PRId64 "\t%" PRId64 "\t%" PRId64
                     "\n",
                     fa.branch, fa.sparse, fa.q_rows, fa.n_kv, fa.n_kv_eff,
                     fa.sel_cap, (unsigned long long) fa.digest, fa.anom,
                     fa.mask_rows, fa.mask_finite, fa.mask_nz);
    }

} // namespace p008_probe

#endif // GGML_SYCL_P008_FA_PROBE_CORE_HPP
