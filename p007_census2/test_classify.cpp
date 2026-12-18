// [TAG_P007_CENSUS2] packet-007 S7-01 offline coverage check for the census v2 classifier.
//
// Acceptance basis (10_plan.md v1 §4-S7-01 ③): "クラス被覆表（Σclass=n_computed をオフラインの
// node 列挙で確認）". This program enumerates the OFFLINE NODE UNIVERSE — every GGML_OP_* of
// this tree (indices 0..GGML_OP_COUNT-1) as a synthetic tensor — and runs class_of() on it:
//   (1) every op maps to exactly one class in [0, CLS_COUNT) (totality; exclusivity is
//       structural: class_of() returns a single value per node);
//   (2) the printed table is the class coverage table (op -> class), with every member of the
//       residual bucket CLS_OTHER visible for the required disclosure;
//   (3) the MUL_MAT sub-classification matrix (every ggml type x out-dim below/at the lm-head
//       threshold, plus null weight) matches the documented expectation.
// Σclass == n_computed then holds BY CONSTRUCTION for any real graph; the census v2 row
// self-checks it at runtime as cov_gap (must be 0; S7-02 recounts from raw TSV).
//
// CPU-only: uses ggml_init/ggml_new_tensor from libggml-base (host memory). No GPU, no server,
// no model file. Build+run recipe: build_test.sh (Arc, but any host with the build dir works).
#include "ggml.h"
#include "ggml-sycl/p007_census2_classify.hpp"

#include <cstdio>
#include <cstdlib>
#include <cstring>

using p007_census2::class_counts_weight_bytes;
using p007_census2::class_name;
using p007_census2::class_of;
using p007_census2::CLS_COUNT;
using p007_census2::CLS_LM_HEAD;
using p007_census2::CLS_MV_F16;
using p007_census2::CLS_MV_OTHER;
using p007_census2::CLS_MV_Q4K;
using p007_census2::CLS_MV_Q6K;
using p007_census2::CLS_OTHER;

static ggml_context * g_ctx = nullptr;
static int            g_fail = 0;

static ggml_tensor * mk_op(int op) {
    ggml_tensor * t = ggml_new_tensor_1d(g_ctx, GGML_TYPE_F32, 4);
    t->op = (enum ggml_op) op;
    return t;
}

static void check_range(const char * what, const char * opname, int c) {
    if (c < 0 || c >= CLS_COUNT) {
        printf("FATAL: %s (%s) -> class %d out of range\n", what, opname, c);
        g_fail++;
    }
}

int main(void) {
    setvbuf(stdout, nullptr, _IONBF, 0); // crash-resilient output (SIGFPE forensics lesson)
    struct ggml_init_params p = { 64 * 1024 * 1024, nullptr, true };
    g_ctx = ggml_init(p);
    if (g_ctx == nullptr) {
        printf("FATAL: ggml_init\n");
        return 2;
    }

    // ---- (1)+(2) full op universe: every GGML_OP_* -> exactly one class ----
    int n_other = 0, n_listed = 0;
    printf("== census v2 class coverage table: full op universe (offline node enumeration) ==\n");
    printf("op_index\top_name\tclass\n");
    for (int op = 0; op < GGML_OP_COUNT; ++op) {
        ggml_tensor * t = mk_op(op);
        const int c = class_of(t);
        const char * name = ggml_op_name((enum ggml_op) op);
        check_range("op", name, c);
        if (c == CLS_OTHER) { n_other++; } else { n_listed++; }
        printf("%d\t%s\t%s\n", op, name, class_name(c));
    }

    // ---- (3) MUL_MAT sub-classification matrix ----
    printf("\n== MUL_MAT sub-classification (weight type x out-dim) ==\n");
    printf("weight_type\tout_dim\tclass\texpect\n");
    int n_mat = 0;
    for (int wt = 0; wt < GGML_TYPE_COUNT; ++wt) {
        if (wt == GGML_TYPE_COUNT) {
            continue; // sentinel (excluded by loop bound too — defensive)
        }
        const enum ggml_type wtype = (enum ggml_type) wt;
        // Removed placeholder types (ggml_type_name() == "REMOVED"; Q4_2/Q4_3 in this fork)
        // cannot carry a real tensor, and ggml_new_tensor_2d() on them SIGFPEs on a zero
        // block size — pre-existing fork behavior, disclosed in README, NOT census-created.
        // The classifier only reads src[1]->type, so each probe weight is a type tag punched
        // onto one dummy tensor (no per-type allocation).
        const char * wn = ggml_type_name(wtype);
        if (wn == nullptr || strcmp(wn, "REMOVED") == 0) {
            printf("%d\t%s\tSKIPPED (removed placeholder type)\n", wt, wn ? wn : "?");
            continue;
        }
        ggml_tensor * w = ggml_new_tensor_1d(g_ctx, GGML_TYPE_F32, 4);
        w->type = wtype;
        int expect_small;
        switch (wtype) {
            case GGML_TYPE_Q4_0: case GGML_TYPE_Q4_1: case GGML_TYPE_Q4_K: expect_small = CLS_MV_Q4K; break;
            case GGML_TYPE_Q6_K:                                                             expect_small = CLS_MV_Q6K; break;
            case GGML_TYPE_F16: case GGML_TYPE_BF16: case GGML_TYPE_F32:    expect_small = CLS_MV_F16; break;
            default:                                                        expect_small = CLS_MV_OTHER; break;
        }
        const int64_t dims[2] = { 5120, 151936 }; // below / at-or-above the lm-head threshold
        for (int d = 0; d < 2; ++d) {
            ggml_tensor * t = mk_op(GGML_OP_MUL_MAT);
            t->ne[0] = dims[d];
            t->src[1] = w;
            const int c = class_of(t);
            const int expect = (dims[d] >= p007_census2::LM_HEAD_MIN) ? CLS_LM_HEAD : expect_small;
            check_range("mul_mat", ggml_type_name(wtype), c);
            if (c != expect) {
                printf("FATAL: mul_mat weight=%s out=%lld -> %s, expected %s\n",
                       ggml_type_name(wtype), (long long) dims[d], class_name(c), class_name(expect));
                g_fail++;
            }
            printf("%s\t%lld\t%s\t%s\n", ggml_type_name(wtype), (long long) dims[d],
                   class_name(c), class_name(expect));
            n_mat++;
        }
        // null-weight defensive path (out-dim below threshold): must be a valid matvec bucket
        ggml_tensor * t = mk_op(GGML_OP_MUL_MAT);
        t->ne[0] = 5120;
        t->src[1] = nullptr;
        const int c = class_of(t);
        if (c != CLS_MV_OTHER) {
            printf("FATAL: mul_mat weight=null -> %s, expected mv_other\n", class_name(c));
            g_fail++;
        }
        printf("null\t5120\t%s\tmv_other\n", class_name(c));
        n_mat++;
    }

    printf("\n== summary ==\n");
    printf("ops_enumerated=%d (GGML_OP_COUNT-1=%d)\n", GGML_OP_COUNT, GGML_OP_COUNT - 1);
    printf("ops_in_explicit_class=%d ops_in_residual_other=%d (residual is disclosed, not dropped)\n",
           n_listed, n_other);
    printf("mul_mat_cases=%d\n", n_mat);
    printf("weight_bytes_classes_apply=%d (mv buckets + lm head)\n",
           class_counts_weight_bytes(CLS_MV_Q4K) + class_counts_weight_bytes(CLS_MV_Q6K) +
           class_counts_weight_bytes(CLS_MV_F16) + class_counts_weight_bytes(CLS_MV_OTHER) +
           class_counts_weight_bytes(CLS_LM_HEAD));
    printf("%s: partition total+exclusive by construction; per-row runtime self-check = cov_gap column\n",
           g_fail == 0 ? "PASS" : "FAIL");
    ggml_free(g_ctx);
    return g_fail == 0 ? 0 : 1;
}
