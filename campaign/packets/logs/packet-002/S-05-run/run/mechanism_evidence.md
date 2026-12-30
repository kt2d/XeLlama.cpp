# mechanism evidence (fallback phase, GGML_SYCL_DEBUG=1, separate run per D4)
# packet gate wording: CPU fallback op count before>0 -> after=0

| metric | baseline | after |
|---|---|---|
| supports_op TOP_K_MASK -> false (probed, NOT on SYCL = CPU fallback) | 320 | 0 |
| supports_op TOP_K_MASK -> true (kept on SYCL) | 0 | 832 |
| [SYCL][OP] call ggml_sycl_op_top_k_mask (fused kernel executions) | 0 | 1664 |
| resolve_fused_ops top-k mask->CPU warnings at load | 2 | 0 |

op histogram deltas (baseline - after, top of diff):
  ggml_sycl_cpy                            baseline=48030    after=41374    delta=+6656
  ggml_sycl_scale                          baseline=6656     after=1664     delta=+4992
  ggml_sycl_repeat                         baseline=5688     after=696      delta=+4992
  ggml_sycl_get_rows                       baseline=28056    after=24728    delta=+3328
  concat_impl_sycl                         baseline=10092    after=6764     delta=+3328
  ggml_sycl_clamp                          baseline=3328     after=0        delta=+3328
  ggml_sycl_fill                           baseline=11228    after=7900     delta=+3328
  ggml_sycl_op_set_rows                    baseline=10140    after=8476     delta=+1664
  ggml_sycl_cumsum                         baseline=1664     after=0        delta=+1664
  ggml_sycl_add                            baseline=7550     after=5886     delta=+1664
  ggml_sycl_mul                            baseline=2838     after=1174     delta=+1664
  ggml_sycl_sub                            baseline=1664     after=0        delta=+1664
  ggml_sycl_dup                            baseline=11880    after=10216    delta=+1664
  ggml_sycl_op_top_k_mask                  baseline=0        after=1664     delta=-1664

workload identity (identical core-op counts): ggml_sycl_mul_mat=59496, ggml_sycl_op_mul_mat=30010, ggml_sycl_op_mul_mat_sycl=17096
