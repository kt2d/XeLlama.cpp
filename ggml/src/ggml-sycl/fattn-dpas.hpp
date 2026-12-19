#ifndef GGML_SYCL_FATTN_DPAS_HPP
#define GGML_SYCL_FATTN_DPAS_HPP

#include "common.hpp"

// q4_0 / q8_0 K/V flash attention for decode and small batches on Xe2 XMX (s8 x s4 / s8 x s8 DPAS)
bool ggml_sycl_flash_attn_ext_dpas_supported(int device, const ggml_tensor * dst);

// [TAG_P008_PROBE] MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY (S8-02, host-only):
// identifies WHICH DPAS judgment answered inside ggml_sycl_flash_attn_ext_dpas_supported
// when it returns true: 5 = the ACM sg8 judgment (Xe1 path), 4 = the Xe2 judgment,
// 0 = not supported. Pure re-evaluation of the same side-effect-free predicates - it
// never dispatches, launches, or mutates anything.
int ggml_sycl_flash_attn_ext_dpas_variant(int device, const ggml_tensor * dst);
void ggml_sycl_flash_attn_ext_dpas(ggml_backend_sycl_context & ctx, ggml_tensor * dst);

// stage A probe for the sg8 (Xe1) DPAS forms (XMX remedy 7): runs once per device at backend init
// when GGML_SYCL_FA_SG8_PROBE selects a variant (full / bare); never changes FA dispatch
void ggml_sycl_fa_sg8_probe(ggml_backend_sycl_context * ctx);

#endif // GGML_SYCL_FATTN_DPAS_HPP
