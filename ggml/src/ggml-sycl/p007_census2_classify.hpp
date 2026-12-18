// [TAG_P007_CENSUS2] packet-007 S7-01: op-class classifier for the census v2 extension.
//
// Pure addition: a NEW file. The census in ggml-sycl.cpp includes it; p007_census2/test_classify.cpp
// re-uses it to verify the partition offline (S7-01 acceptance: class coverage table, built by
// enumerating every GGML_OP_* of this tree against class_of() — no GPU, no server).
//
// One class per computed node and exactly one: class_of() returns a single value in
// [0, CLS_COUNT) for every (op, ne, src-type) combination, so
//     sum(per-class counts) == n_computed
// holds by construction for any graph (the census v2 TSV self-checks this per row in `cov_gap`).
// The partition covers the FULL op universe of this tree: ops with an explicit case list into
// their class; everything else — including every op not expected in the production decode /
// verify graph — falls into CLS_OTHER, the residual bucket that must be disclosed
// (10_plan.md v1 §D3), never silently dropped.
//
// Design rationale: 10_plan.md v1 §D3 (census v2 = purely additive extension of the p006
// census; 23-column schema unchanged, new columns appended at the end).
#ifndef GGML_SYCL_P007_CENSUS2_CLASSIFY_HPP
#define GGML_SYCL_P007_CENSUS2_CLASSIFY_HPP

#include "ggml.h"

namespace p007_census2 {

    enum class_kind : int {
        CLS_MV_Q4K   = 0,  // MUL_MAT, weight (src[1]) type Q4_0/Q4_1/Q4_K — target matvec, q4_k family
        CLS_MV_Q6K   = 1,  // MUL_MAT, weight type Q6_K (this fork's ggml ggml.h has no Q6_0 type)
        CLS_MV_F16   = 2,  // MUL_MAT, weight type F16/BF16/F32
        CLS_MV_OTHER = 3,  // MUL_MAT, every other weight type (Q5_K/Q8_0/IQ*/...; defensive: also null src[1])
        CLS_LM_HEAD  = 4,  // MUL_MAT output projection: out features (ne[0]) >= LM_HEAD_MIN (checked first)
        CLS_FA       = 5,  // FLASH_ATTN_EXT — the sparse-FA production path uses the same op: included by construction
        CLS_IDX_TOPK = 6,  // LIGHTNING_INDEXER, TOP_K, TOP_K_MASK
        CLS_GDN_CONV = 7,  // GATED_DELTA_NET, SSM_CONV (GDN body + conv; gate/elementwise pieces live in SMALL via ADD/MUL/UNARY...)
        CLS_COPY     = 8,  // CPY, GET_ROWS, CONT, CONCAT — copy group (same op set as the p006 columns n_cpy/n_get_rows/n_cont/n_concat)
        CLS_SMALL    = 9,  // norm/elementwise small kernels — explicit list at the end of class_of()
        CLS_OTHER    = 10, // residual bucket — DISCLOSED. Known future members include ROPE, ARGSORT, MUL_MAT_ID,
                           // SET_ROWS, REPEAT, TRI, FILL, ROLL, GET_REL_POS, *_BACK ops, CONV/IM2COL families.
        CLS_COUNT    = 11,
    };

    // lm head fingerprint (initial, S7-02 verifies): the output projection produces vocab
    // features (>= 100k on this model family; hidden dims here are <= 16k). Checked BEFORE
    // the weight-type split so the lm head counts as one class regardless of its quant.
    constexpr int64_t LM_HEAD_MIN = 65536;

    inline const char * class_name(int c) {
        static const char * const n[CLS_COUNT] = {
            "mv_q4k", "mv_q6k", "mv_f16", "mv_other", "lm_head",
            "fa", "idx_topk", "gdn_conv", "copy", "small", "other",
        };
        return (c >= 0 && c < CLS_COUNT) ? n[c] : "?";
    }

    // weight-byte accounting (ggml_nbytes(src[1])) applies to the matmul classes only:
    // the four matvec buckets + lm head (10_plan.md §D3 item 1).
    inline bool class_counts_weight_bytes(int c) {
        return c == CLS_MV_Q4K || c == CLS_MV_Q6K || c == CLS_MV_F16 || c == CLS_MV_OTHER ||
               c == CLS_LM_HEAD;
    }

    // Total and mutually exclusive by construction: exactly one return value per node.
    inline int class_of(const ggml_tensor * node) {
        switch (node->op) {
            case GGML_OP_MUL_MAT: {
                if (node->ne[0] >= LM_HEAD_MIN) {
                    return CLS_LM_HEAD; // before the weight-type split
                }
                if (node->src[1] == nullptr) {
                    return CLS_MV_OTHER;
                }
                switch (node->src[1]->type) {
                    case GGML_TYPE_Q4_0: case GGML_TYPE_Q4_1: case GGML_TYPE_Q4_K: return CLS_MV_Q4K;
                    case GGML_TYPE_Q6_K:                                                     return CLS_MV_Q6K;
                    case GGML_TYPE_F16: case GGML_TYPE_BF16: case GGML_TYPE_F32:    return CLS_MV_F16;
                    default:                                                        return CLS_MV_OTHER;
                }
            }
            case GGML_OP_FLASH_ATTN_EXT:                                                            return CLS_FA;
            case GGML_OP_LIGHTNING_INDEXER: case GGML_OP_TOP_K: case GGML_OP_TOP_K_MASK:            return CLS_IDX_TOPK;
            case GGML_OP_GATED_DELTA_NET: case GGML_OP_SSM_CONV:                                    return CLS_GDN_CONV;
            case GGML_OP_CPY: case GGML_OP_GET_ROWS: case GGML_OP_CONT: case GGML_OP_CONCAT:        return CLS_COPY;
            // norm/elementwise small-kernel set — explicit (plan §D3: "RMS_NORM, ADD, MUL,
            // SOFTPLUS(=UNARY), UNARY etc."). Notes for S7-04/S7-05:
            //  * SOFT_MAX is elementwise-small, NOT part of the FA class;
            //  * the GDN alpha-gate tail (ADD+UNARY+MUL fusions) lands here via ADD/UNARY/MUL;
            //  * views/noops never reach the classifier (filtered as n_computed upstream).
            case GGML_OP_ADD: case GGML_OP_ADD_ID: case GGML_OP_SUB: case GGML_OP_MUL:
            case GGML_OP_DIV: case GGML_OP_SCALE: case GGML_OP_CLAMP: case GGML_OP_UNARY:
            case GGML_OP_NORM: case GGML_OP_RMS_NORM: case GGML_OP_GROUP_NORM: case GGML_OP_L2_NORM:
            case GGML_OP_SOFT_MAX: case GGML_OP_GLU: case GGML_OP_SUM: case GGML_OP_SUM_ROWS:
            case GGML_OP_MEAN: case GGML_OP_SQR: case GGML_OP_SQRT: case GGML_OP_LOG:
            case GGML_OP_SIN: case GGML_OP_COS: case GGML_OP_CUMSUM: case GGML_OP_COUNT_EQUAL:
            case GGML_OP_LEAKY_RELU:                                                                return CLS_SMALL;
            default:                                                                                return CLS_OTHER;
        }
    }

} // namespace p007_census2

#endif // GGML_SYCL_P007_CENSUS2_CLASSIFY_HPP
