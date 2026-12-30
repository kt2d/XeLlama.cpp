// S8-07 acceptance smoke: minimal program that ONLY initializes the ggml
// backend registry (SYCL device enumeration) so ggml_check_sycl() runs the
// GGML_SYCL_SPARSE_FA_QMAX parse + env dump - then exits. NO graph, NO model,
// NO server, NO inference (us-level; S8-02 s802_probe.cpp init pattern minus
// the graphs). Evidence-only tool: NOT committed to p008-fa (the branch stays
// instrument-free); lives under campaign/packets/logs/packet-008/S8-07/.
//
//   valid env  -> rc=0, stdout "SMOKE_OK device=...", stderr dump shows the
//                 effective GGML_SYCL_SPARSE_FA_QMAX value
//   invalid env-> fail-CLOSED: [SPARSE_FA_QMAX] CONFIG ERROR + GGML_ABORT
//                 (rc=134) before SMOKE_OK is printed
// usage: s807_smoke
#include "ggml.h"
#include "ggml-backend.h"

#include <cstdio>

int main() {
    ggml_backend_dev_t dev = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_GPU);
    if (dev == nullptr) {
        std::fprintf(stderr, "SMOKE_FAIL: no SYCL device available\n");
        return 2;
    }
    std::printf("SMOKE_OK device=%s\n", ggml_backend_dev_name(dev));
    return 0;
}
