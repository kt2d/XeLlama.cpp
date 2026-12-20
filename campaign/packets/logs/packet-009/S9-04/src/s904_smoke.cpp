// [TAG_P009] packet-009 S9-04 device smoke: run three micro-graphs through the REAL
// SYCL dispatch path (census + p009 hooks live) on one Arc device. No model, no server,
// no llama-server contact. Graph B carries GGML_OP_TOP_K (CLS_IDX_TOPK) purely to arm
// the B1 request-boundary marker, so the second run of graph A exercises the skip gate
// end-to-end. All kernels are pre-existing production ones (JIT cache hits expected;
// phaseC records the NEO cache before/after and any delta is disclosed, not attributed
// to the build).
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// Env contract (set by the runner):
//   GGML_SYCL_GRAPH_CENSUS=<tsv>   census rows          (required when P009_* set)
//   P009_CPY_SPLIT=<sub>           sub-label stream     (unset = OFF)
//   P009_SKIP=1|2                  skip gate (needs P009_CPY_SPLIT)
// Invalid env -> startup_check aborts during backend init -> rc=134 before ANY file.
#include "ggml.h"
#include "ggml-backend.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

static int fail(const char * m) { std::fprintf(stderr, "SMOKE FAIL: %s\n", m); return 1; }

int main() {
    // 1) backend registry init -> SYCL init -> ggml_check_sycl -> p009 startup_check
    const size_t ndev = ggml_backend_dev_count();
    std::printf("devices=%zu\n", ndev);
    ggml_backend_dev_t dev = nullptr;
    for (size_t i = 0; i < ndev; ++i) {
        ggml_backend_dev_t d = ggml_backend_dev_get(i);
        std::printf("  [%zu] %s type=%d\n", i, ggml_backend_dev_name(d), (int) ggml_backend_dev_type(d));
        if (dev == nullptr && ggml_backend_dev_type(d) == GGML_BACKEND_DEVICE_TYPE_GPU) {
            dev = d;
        }
    }
    if (dev == nullptr) return fail("no GPU device");
    ggml_backend_t be = ggml_backend_dev_init(dev, nullptr);
    if (be == nullptr) return fail("backend init");

    // 2) build graph A (copy classes) and graph B (TOP_K -> arms B1)
    // fork ggml_init_params: { mem_size, mem_buffer, no_alloc }. no_alloc=true so
    // tensors have no host data and can be bound to the device buffer below.
    ggml_init_params p{ /*mem_size*/ 8u << 20, /*mem_buffer*/ nullptr, /*no_alloc*/ true };
    ggml_context * ctx = ggml_init(p);

    ggml_tensor * big_a  = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 8192);
    ggml_tensor * big_b  = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 8192);
    ggml_tensor * r_a    = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1);
    ggml_tensor * r_b    = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1);
    ggml_tensor * g_src  = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1024);
    ggml_tensor * g_dst  = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1024);
    ggml_set_name(g_dst, "cache_r_l3");                    // P1 target (GDN snapshot cpy)
    ggml_tensor * kv     = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, 8, 16);
    ggml_set_name(kv, "cache_k_l0");                       // sub-label bucket kvs
    ggml_tensor * idx    = ggml_new_tensor_1d(ctx, GGML_TYPE_I32, 1);
    ggml_tensor * four   = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 4);

    ggml_cgraph * gfA = ggml_new_graph(ctx);
    ggml_build_forward_expand(gfA, ggml_cpy(ctx, big_a, big_b));
    ggml_build_forward_expand(gfA, ggml_cpy(ctx, r_a, r_b));        // P2 (level 2 only)
    ggml_build_forward_expand(gfA, ggml_cpy(ctx, g_src, g_dst));    // P1
    ggml_build_forward_expand(gfA, ggml_get_rows(ctx, kv, idx));    // never skipped
    ggml_build_forward_expand(gfA, ggml_cont(ctx, ggml_view_1d(ctx, four, 1, 0))); // P3

    ggml_tensor * scores = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, 1024, 1);
    ggml_cgraph * gfB = ggml_new_graph(ctx);
    ggml_build_forward_expand(gfB, ggml_top_k(ctx, scores, 16));    // CLS_IDX_TOPK -> arms B1

    // init values + device allocation (fork public API: alloc one device buffer,
    // then bind each tensor with ggml_backend_tensor_alloc at a manual offset)
    std::vector<float> f8192(8192, 1.0f), f1024(1024, 2.0f), f16(128, 3.0f);
    std::vector<int>   i1(1, 0);

    ggml_backend_buffer_type_t buft = ggml_backend_get_default_buffer_type(be);
    ggml_backend_buffer_t buf = ggml_backend_buft_alloc_buffer(buft, 1u << 22);
    if (!buf) return fail("alloc device buffer");
    char *   base  = (char *) ggml_backend_buffer_get_base(buf);
    const size_t align = ggml_backend_buffer_get_alignment(buf);
    const size_t cap   = ggml_backend_buffer_get_size(buf);
    size_t off = 0;
    for (ggml_tensor * t = ggml_get_first_tensor(ctx); t != nullptr; t = ggml_get_next_tensor(ctx, t)) {
        if (t->view_src != nullptr) {
            continue;  // views bind after their base, via ggml_backend_view_init
        }
        const size_t sz = ggml_backend_buffer_get_alloc_size(buf, t);
        if (off + sz > cap) return fail("device buffer overflow");
        if (ggml_backend_tensor_alloc(buf, t, base + off) != GGML_STATUS_SUCCESS) return fail("tensor_alloc");
        off = (off + sz + (align - 1)) & ~(align - 1);
    }
    for (ggml_tensor * t = ggml_get_first_tensor(ctx); t != nullptr; t = ggml_get_next_tensor(ctx, t)) {
        if (t->view_src != nullptr && ggml_backend_view_init(t) != GGML_STATUS_SUCCESS) return fail("view_init");
    }

    ggml_backend_tensor_set(big_a, f8192.data(), 0, sizeof(float) * 8192);
    ggml_backend_tensor_set(r_a, f8192.data(), 0, sizeof(float));
    ggml_backend_tensor_set(g_src, f1024.data(), 0, sizeof(float) * 1024);
    ggml_backend_tensor_set(kv, f16.data(), 0, sizeof(float) * 128);
    ggml_backend_tensor_set(idx, i1.data(), 0, sizeof(int));
    ggml_backend_tensor_set(four, f8192.data(), 0, sizeof(float) * 4);
    ggml_backend_tensor_set(scores, f1024.data(), 0, sizeof(float) * 1024);

    // 3) A, B, A  -> three censused dispatches; row 2 carries TOP_K (arms B1);
    //    row 3 may skip (P009_SKIP=1|2 only)
    if (ggml_backend_graph_compute(be, gfA) != GGML_STATUS_SUCCESS) return fail("gfA#1");
    std::printf("graphA run1 ok\n");
    if (ggml_backend_graph_compute(be, gfB) != GGML_STATUS_SUCCESS) return fail("gfB");
    std::printf("graphB(top_k) ok\n");
    if (ggml_backend_graph_compute(be, gfA) != GGML_STATUS_SUCCESS) return fail("gfA#2");
    std::printf("graphA run2 ok\n");

    std::printf("SMOKE_OK\n");
    ggml_backend_buffer_free(buf);
    ggml_backend_free(be);
    ggml_free(ctx);
    return 0;
}
