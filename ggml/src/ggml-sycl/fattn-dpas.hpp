#ifndef GGML_SYCL_FATTN_DPAS_HPP
#define GGML_SYCL_FATTN_DPAS_HPP

#include "common.hpp"

// q4_0 / q8_0 decode and small-batch, and f16 multi-query (2..31) flash attention on Xe2 XMX (DPAS)
bool ggml_sycl_flash_attn_ext_dpas_supported(int device, const ggml_tensor * dst);
void ggml_sycl_flash_attn_ext_dpas(ggml_backend_sycl_context & ctx, ggml_tensor * dst);

// upstream/master Xe2 F16-KV + DEC + PIPE path (isolated TU: fattn-dpas-f16.cpp)
bool ggml_sycl_flash_attn_ext_dpas_f16_supported(int device, const ggml_tensor * dst);
void ggml_sycl_flash_attn_ext_dpas_f16(ggml_backend_sycl_context & ctx, ggml_tensor * dst);

// stage A probe for the sg8 (Xe1) DPAS forms (XMX remedy 7): runs once per device at backend init
// when GGML_SYCL_FA_SG8_PROBE selects a variant (full / bare); never changes FA dispatch
void ggml_sycl_fa_sg8_probe(ggml_backend_sycl_context * ctx);

#endif // GGML_SYCL_FATTN_DPAS_HPP
