// [TAG_P009_ABLATE] packet-009 S9-09a device smoke: run micro-graphs through the REAL
// SYCL dispatch path (census + p009_ablate hooks live) on one Arc device. No model, no
// server, no llama-server contact. Graph FA carries GGML_OP_FLASH_ATTN_EXT (CLS_FA);
// graph B carries GGML_OP_TOP_K (CLS_IDX_TOPK) purely to arm the B1 request-boundary
// marker, so the second run of graph FA exercises the ablation mask end-to-end: the
// census rows must show row1 abl_skip_fa=0 (pre-B1), row2 arms, row3 abl_skip_fa=1.
// All kernels are pre-existing production ones (VEC decode FA + top_k; JIT cache hits
// expected; phaseB records the NEO cache before/after each arm and any delta is
// disclosed, not attributed).
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// Env contract (set by the runner):
//   GGML_SYCL_GRAPH_CENSUS=<tsv>   census rows (required when P009_ABLATE is set)
//   P009_ABLATE=fa                 ablation mask (unset/empty = OFF -> 53-col census,
//                                  rows byte-identical to p009-probe)
//   GGML_SYCL_FA_PROBE=1           p008 probe columns (optional; abl cols sit BEFORE them)
//   P009_CPY_SPLIT=<sub>           p009 sub stream (optional; allowed co-mount)
// Invalid env -> startup_check aborts during backend init -> rc=134 before ANY file.
#include "ggml.h"
#include "ggml-backend.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

static int fail(const char * m) { std::fprintf(stderr, "SMOKE FAIL: %s\n", m); return 1; }

int main() {
    // 1) backend registry init -> SYCL init -> ggml_check_sycl -> p009 + p009_ablate
    //    startup_checks (fail-CLOSED abort lands here, before any file is created)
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

    // 2) graph FA: decode-shaped FLASH_ATTN_EXT (d=128, n_kv=256 -> FATTN_KQ_STRIDE-
    //    aligned VEC decode path; f16 K/V; all-zero f16 mask [256,1,1,1] - this fork
    //    ASSERTS mask->type == F16 in ggml_flash_attn_ext_impl, so the mask MUST be
    //    f16). graph B: TOP_K -> arms B1.
    // fork ggml_init_params: { mem_size, mem_buffer, no_alloc }. no_alloc=true so
    // tensors have no host data and can be bound to the device buffer below.
    ggml_init_params p{ /*mem_size*/ 8u << 20, /*mem_buffer*/ nullptr, /*no_alloc*/ true };
    ggml_context * ctx = ggml_init(p);

    ggml_tensor * q   = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, 128, 1, 1, 1);
    ggml_tensor * k   = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, 128, 256, 1, 1);
    ggml_tensor * v   = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, 128, 256, 1, 1);
    ggml_tensor * msk = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, 256, 1, 1, 1);
    ggml_tensor * fao = ggml_flash_attn_ext(ctx, q, k, v, msk, 0.088f, 0.0f, 0.0f);

    ggml_tensor * scores = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, 1024, 1);

    ggml_cgraph * gfFA = ggml_new_graph(ctx);
    ggml_build_forward_expand(gfFA, fao);
    // one CPY node rides along so the p009 sub-label stream has work to do in the
    // abl_split arm (COPY is NOT maskable; must never skip - audit asserts that)
    ggml_tensor * ca = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 64);
    ggml_tensor * cb = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 64);
    ggml_build_forward_expand(gfFA, ggml_cpy(ctx, ca, cb));

    ggml_cgraph * gfB = ggml_new_graph(ctx);
    ggml_build_forward_expand(gfB, ggml_top_k(ctx, scores, 16));    // CLS_IDX_TOPK -> arms B1

    // init values + device allocation (fork public API: alloc one device buffer,
    // then bind each tensor with ggml_backend_tensor_alloc at a manual offset)
    std::vector<float>   f128(128, 1.0f), f1024(1024, 2.0f), f256z(256, 0.0f);
    std::vector<uint16_t> h16(128 * 256, 0x3C00);       // f16 1.0 for K and V
    std::vector<uint16_t> h256z(256, 0x0000);           // f16 0.0 mask (no bias)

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

    ggml_backend_tensor_set(q, f128.data(), 0, sizeof(float) * 128);
    ggml_backend_tensor_set(k, h16.data(), 0, sizeof(uint16_t) * 128 * 256);
    ggml_backend_tensor_set(v, h16.data(), 0, sizeof(uint16_t) * 128 * 256);
    ggml_backend_tensor_set(msk, h256z.data(), 0, sizeof(uint16_t) * 256);
    ggml_backend_tensor_set(scores, f1024.data(), 0, sizeof(float) * 1024);
    ggml_backend_tensor_set(ca, f256z.data(), 0, sizeof(float) * 64);
    ggml_backend_tensor_set(cb, f256z.data(), 0, sizeof(float) * 64);

    // 3) FA, B, FA  -> three censused dispatches; row 2 carries TOP_K (arms B1);
    //    row 3 skips its FA node iff P009_ABLATE=fa (census columns audit this below)
    if (ggml_backend_graph_compute(be, gfFA) != GGML_STATUS_SUCCESS) return fail("gfFA#1");
    std::printf("graphFA run1 ok\n");
    if (ggml_backend_graph_compute(be, gfB) != GGML_STATUS_SUCCESS) return fail("gfB");
    std::printf("graphB(top_k) ok\n");
    if (ggml_backend_graph_compute(be, gfFA) != GGML_STATUS_SUCCESS) return fail("gfFA#2");
    std::printf("graphFA run2 ok\n");

    std::printf("SMOKE_OK\n");
    ggml_backend_buffer_free(buf);
    ggml_backend_free(be);
    ggml_free(ctx);
    return 0;
}
