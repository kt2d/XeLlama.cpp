// [TAG_P008_PROBE] packet-008 S8-02 FA dispatch-path probe.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// Runs TWO minimal graphs on the first SYCL device - us-level device work, NO model,
// NO server, NO load run - exercising the real ggml_sycl_flash_attn_ext() selection,
// the sparse gather re-entry, and p008_probe::note_selection() before the S8-03 window
// (S7-05 s705_probe.cpp pattern, FA-shaped). The graphs double as JIT warmup (TILE +
// copy from graph A; DPAS-Xe2 + the four sparse kernels from graph B), so every probe
// arm below runs on an already-warm NEO cache.
//
//   * OFF probe  : GGML_SYCL_FA_PROBE + GGML_SYCL_GRAPH_CENSUS both unset -> rc=0,
//                  PROBE_OK, no [P006_CENSUS]/[P008_FA_PROBE] banner, no census file
//                  anywhere (instrument structurally inert - acceptance (2)).
//   * fail-closed: GGML_SYCL_FA_PROBE=3/abc/... -> CONFIG ERROR banner + abort BEFORE
//                  any graph work and before the census file is opened (acceptance (4)).
//   * ON1        : census + probe=1 -> two 64-column TSV rows:
//                    row seq1 (graph A, TILE):      fa_branch=9, fa_sparse=0, q_rows=1,
//                        n_kv=n_kv_eff=300, sel_cap=2051, anom=0 (n_kv 300 is not a
//                        multiple of 256 -> VEC gate false; Q rows 1 < 32 -> MKL gate
//                        false; K f16 -> DPAS gate false)
//                    row seq2 (graph B, sparse):   fa_branch=1 (gather -> DPAS-Xe2 on
//                        Arc; sg8 archs answer 2), fa_sparse=1, q_rows=1, n_kv=6000,
//                        n_kv_eff=2560 (= PAD(2051+margin 256, 256), the production
//                        decode gather width), sel_cap=2051, anom=0
//                  digests differ between the two rows (f16 dense vs q8_0/q4_0 shapes)
//                  but are equal across the two FA ops of graph A (same tensor tuple).
//   * ON2        : probe=2 -> additionally, per row: graph A fa_mask_rows=2,
//                  fa_mask_finite=84, fa_mask_nonzero_finite=0; graph B fa_mask_rows=1,
//                  fa_mask_finite=2051, fa_mask_nonzero_finite=0.
//
// Env the probe sets itself (deterministic, matches production env8 parity): oneDNN FA
// off; sparse FA decode ON (graph B fires only because its ratio gate passes; graph A
// ops fall through the ratio gate at n_kv=300). FA output VALUES are not checked
// (instrument probe, not a kernel test); only the compute status is.
//
// Graph A: Q f32[128,1,1,1]  K,V f16[128,300,1,1]  mask f16[300,1,1,1] (42 finite
//          zeros + -INF tail), 2 FA ops, n_sel=2051 each.
// Graph B: Q f32[256,1,1,1]  K q8_0[256,6000,1,1]  V q4_0[256,6000,1,1]
//          mask f16[6000,1,1,1] (2051 finite zeros + -INF tail), 1 FA op, n_sel=2051
//          -> decode sparse gather (n_kv_g=2560, ratio 2560*2 <= 6000) -> DPAS-Xe2.
// usage: s802_probe
#include "ggml.h"
#include "ggml-backend.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

int main() {
    // Deterministic dispatch BEFORE the first ggml call (ggml_check_sycl reads env once,
    // and p008_probe::startup_check() runs there): oneDNN off (env8 parity), sparse FA
    // decode on (graph B's re-entry; graph A fails the ratio gate -> unaffected).
    setenv("GGML_SYCL_FA_ONEDNN", "0", 1);
    setenv("GGML_SYCL_SPARSE_FA", "1", 1);

    ggml_backend_dev_t dev = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_GPU);
    if (dev == nullptr) {
        std::fprintf(stderr, "PROBE_FAIL: no SYCL device available\n");
        return 2;
    }
    ggml_backend_t be = ggml_backend_dev_init(dev, nullptr);
    if (be == nullptr) {
        std::fprintf(stderr, "PROBE_FAIL: cannot init SYCL backend\n");
        return 2;
    }

    ggml_init_params params = { /*.mem_size   =*/ (size_t) 8 * 1024 * 1024,
                                /*.mem_buffer =*/ nullptr,
                                /*.no_alloc   =*/ true };
    ggml_context *   ctx    = ggml_init(params);
    if (ctx == nullptr) {
        std::fprintf(stderr, "PROBE_FAIL: ggml_init\n");
        return 2;
    }

    // ---- graph A: TILE path (K/V f16, n_kv=300 not a multiple of 256) ----
    const int64_t DA = 128, N_KV_A = 300;
    ggml_tensor * qa = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, DA, 1, 1, 1);
    ggml_tensor * ka = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, DA, N_KV_A, 1, 1);
    ggml_tensor * va = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, DA, N_KV_A, 1, 1);
    ggml_tensor * ma = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, N_KV_A, 1, 1, 1);
    ggml_tensor * fa1 = ggml_flash_attn_ext(ctx, qa, ka, va, ma, 0.08838834764831845f, 0.0f, 0.0f);
    ggml_tensor * fa2 = ggml_flash_attn_ext(ctx, qa, ka, va, ma, 0.08838834764831845f, 0.0f, 0.0f);
    if (!qa || !ka || !va || !ma || !fa1 || !fa2) {
        std::fprintf(stderr, "PROBE_FAIL: graph A tensors\n");
        return 2;
    }
    ggml_flash_attn_ext_set_n_kv_max(fa1, 2051); // n_sel parity with production QSA
    ggml_flash_attn_ext_set_n_kv_max(fa2, 2051);
    ggml_cgraph * ga = ggml_new_graph(ctx);
    if (!ga) {
        std::fprintf(stderr, "PROBE_FAIL: graph A\n");
        return 2;
    }
    ggml_build_forward_expand(ga, fa1);
    ggml_build_forward_expand(ga, fa2);

    // ---- graph B: decode sparse gather -> DPAS-Xe2 (production QSA shape, scaled) ----
    const int64_t DB = 256, N_KV_B = 6000; // n_kv_g = PAD(2051+256, 256) = 2560; 5120 <= 6000
    ggml_tensor * qb = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, DB, 1, 1, 1);
    ggml_tensor * kb = ggml_new_tensor_4d(ctx, GGML_TYPE_Q8_0, DB, N_KV_B, 1, 1);
    ggml_tensor * vb = ggml_new_tensor_4d(ctx, GGML_TYPE_Q4_0, DB, N_KV_B, 1, 1);
    ggml_tensor * mb = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, N_KV_B, 1, 1, 1);
    ggml_tensor * fb = ggml_flash_attn_ext(ctx, qb, kb, vb, mb, 0.0625f, 0.0f, 0.0f);
    if (!qb || !kb || !vb || !mb || !fb) {
        std::fprintf(stderr, "PROBE_FAIL: graph B tensors\n");
        return 2;
    }
    ggml_flash_attn_ext_set_n_kv_max(fb, 2051);
    ggml_cgraph * gb = ggml_new_graph(ctx);
    if (!gb) {
        std::fprintf(stderr, "PROBE_FAIL: graph B\n");
        return 2;
    }
    ggml_build_forward_expand(gb, fb);

    ggml_backend_buffer_t buf = ggml_backend_alloc_ctx_tensors(ctx, be);
    if (buf == nullptr) {
        std::fprintf(stderr, "PROBE_FAIL: cannot allocate device buffers\n");
        return 2;
    }

    // host fills (values irrelevant; shapes + mask finiteness drive the dispatch)
    std::vector<float> hq((size_t) DA, 1.0f);
    ggml_backend_tensor_set(qa, hq.data(), 0, hq.size() * sizeof(float));
    std::vector<float> hq2((size_t) DB, 1.0f);
    ggml_backend_tensor_set(qb, hq2.data(), 0, hq2.size() * sizeof(float));

    std::vector<uint16_t> zeros((size_t) DA * N_KV_A, 0x0000);
    ggml_backend_tensor_set(ka, zeros.data(), 0, zeros.size() * sizeof(uint16_t));
    ggml_backend_tensor_set(va, zeros.data(), 0, zeros.size() * sizeof(uint16_t));
    std::vector<uint8_t> kz(ggml_nbytes(kb), 0x11); // nonzero-but-finite-ish q8_0 bytes
    ggml_backend_tensor_set(kb, kz.data(), 0, kz.size());
    std::vector<uint8_t> vz(ggml_nbytes(vb), 0x11);
    ggml_backend_tensor_set(vb, vz.data(), 0, vz.size());

    std::vector<uint16_t> hma((size_t) N_KV_A, 0xFC00); // -INF
    for (int i = 0; i < 42; ++i) {
        hma[(size_t) i] = 0x0000; // finite zero = "selected" (QSA form)
    }
    ggml_backend_tensor_set(ma, hma.data(), 0, hma.size() * sizeof(uint16_t));
    std::vector<uint16_t> hmb((size_t) N_KV_B, 0xFC00);
    for (int i = 0; i < 2051; ++i) {
        hmb[(size_t) i] = 0x0000;
    }
    ggml_backend_tensor_set(mb, hmb.data(), 0, hmb.size() * sizeof(uint16_t));

    const enum ggml_status st_a = ggml_backend_graph_compute(be, ga);
    if (st_a != GGML_STATUS_SUCCESS) {
        std::fprintf(stderr, "PROBE_FAIL: graph A compute status=%d\n", (int) st_a);
        return 3;
    }
    const enum ggml_status st_b = ggml_backend_graph_compute(be, gb);
    if (st_b != GGML_STATUS_SUCCESS) {
        std::fprintf(stderr, "PROBE_FAIL: graph B compute status=%d\n", (int) st_b);
        return 3;
    }
    std::printf("PROBE_COMPUTED dev=%s A:fa_nodes=2,n_kv=%lld B:fa_nodes=1,n_kv=%lld\n",
                ggml_backend_dev_name(dev), (long long) N_KV_A, (long long) N_KV_B);
    std::printf("PROBE_OK\n");

    ggml_backend_buffer_free(buf);
    ggml_backend_free(be);
    ggml_free(ctx);
    return 0;
}
