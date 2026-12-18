// [TAG_P007_ABLATE] packet-007 S7-05 dispatch-path probe.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// Runs ONE minimal ggml graph on the first SYCL device — µs-level device work, NO model, NO
// server, NO load run — to exercise the real ggml_backend_sycl_graph_compute_impl() dispatch
// path before the S7-06 window:
//   * OFF probe  : no env at all  -> no census file, no [P007_ABLATE]/[P006_CENSUS] banner,
//                  graph result correct (instrument structurally inert).
//   * ON sanity  : census env set -> one TSV row with the 59-column schema (abl_mask/abl_skip_*).
//                  With P007_ABLATE=small the ADD node here (CLS_SMALL) must show abl_skip_small>0
//                  with n_small unchanged (the firing-signature mechanism of S7-06). Value check
//                  is expected to FAIL only on the value-destroying arms; pass --no-value-check.
//
// Graph: f32[8] x, y -> z = ADD(x, y)  (dispatch head node class = CLS_SMALL).
// usage: s705_probe [--no-value-check]
#include "ggml.h"
#include "ggml-backend.h"

#include <cstdio>
#include <cstring>
#include <vector>

int main(int argc, char ** argv) {
    const bool check_values = !(argc > 1 && std::strcmp(argv[1], "--no-value-check") == 0);

    // In this tree the SYCL backend registers with device type GPU (ggml-sycl.cpp:
    // "return GGML_BACKEND_DEVICE_TYPE_GPU"); CPU registers as CPU -> GPU here means SYCL.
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

    // 1 MB: ggml_init's pool holds tensor structs + the graph (measured need ~84 KB for this graph)
    // no_alloc=true: ggml_backend_alloc_ctx_tensors() requires it (ggml-alloc.c:1142)
    ggml_init_params params = { /*.mem_size   =*/ (size_t) 1024 * 1024,
                                /*.mem_buffer =*/ nullptr,
                                /*.no_alloc   =*/ true };
    ggml_context *   ctx    = ggml_init(params);
    if (ctx == nullptr) {
        std::fprintf(stderr, "PROBE_FAIL: ggml_init\n");
        return 2;
    }
    ggml_tensor * x = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 8);
    ggml_tensor * y = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 8);
    ggml_tensor * z = ggml_add(ctx, x, y); // CLS_SMALL dispatch head
    if (x == nullptr || y == nullptr || z == nullptr) {
        std::fprintf(stderr, "PROBE_FAIL: tensor creation\n");
        return 2;
    }

    ggml_cgraph * gf = ggml_new_graph(ctx);
    if (gf == nullptr) {
        std::fprintf(stderr, "PROBE_FAIL: ggml_new_graph\n");
        return 2;
    }
    ggml_build_forward_expand(gf, z); // sets GGML_TENSOR_FLAG_COMPUTE (census/dispatch precond)

    ggml_backend_buffer_t buf = ggml_backend_alloc_ctx_tensors(ctx, be);
    if (buf == nullptr) {
        std::fprintf(stderr, "PROBE_FAIL: cannot allocate device buffer\n");
        return 2;
    }

    float xi[8], yi[8], zo[8];
    for (int i = 0; i < 8; ++i) {
        xi[i] = (float) (i + 1);
        yi[i] = (float) (10 * (i + 1));
    }
    ggml_backend_tensor_set(x, xi, 0, sizeof(xi));
    ggml_backend_tensor_set(y, yi, 0, sizeof(yi));

    const enum ggml_status st = ggml_backend_graph_compute(be, gf);
    if (st != GGML_STATUS_SUCCESS) {
        std::fprintf(stderr, "PROBE_FAIL: graph compute status=%d\n", (int) st);
        return 3;
    }
    ggml_backend_tensor_get(z, zo, 0, sizeof(zo));

    std::printf("PROBE_COMPUTED dev=%s z0=%.1f z7=%.1f\n", ggml_backend_dev_name(dev), zo[0], zo[7]);

    int rc = 0;
    if (check_values) {
        for (int i = 0; i < 8; ++i) {
            if (zo[i] != xi[i] + yi[i]) {
                std::fprintf(stderr, "PROBE_VALUE_MISMATCH z[%d]=%.1f expected %.1f\n", i, zo[i], xi[i] + yi[i]);
                rc = 4;
            }
        }
    }
    std::printf(rc == 0 ? "PROBE_OK\n" : "PROBE_VALUES_BROKEN (expected on destroying arms)\n");

    ggml_backend_buffer_free(buf);
    ggml_backend_free(be);
    ggml_free(ctx);
    return rc;
}
