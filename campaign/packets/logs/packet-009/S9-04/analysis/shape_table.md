# S9-04 — K3-A microbench production shape table (strict op set)

Date: 2026-12-20 / Implement (TASK-S9-04). Op set is **strictly**
`{LIGHTNING_INDEXER, TOP_K, TOP_K_MASK}` (= `CLS_IDX_TOPK`,
`ggml/src/ggml-sycl/p007_census2_classify.hpp:30`-region; SET_ROWS is CLS_OTHER and is
**excluded** — Challenge S9-03C Q1: the table shape follows the class, no widening).

Production model pair (lineage canon S9-02): target
`/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf` (arch
`qwen35`: block_count 65, embedding 5120, n_head 24, n_head_kv 4, key_length 256,
full_attention_interval 4, ssm inner 6144, conv_kernel 4, nextn 1) + drafter
`Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf` (`dflash.selector_top_k` present in metadata).

## Build sites (shape formulas)

| op | build site | operand shapes (formula) |
|---|---|---|
| LIGHTNING_INDEXER | `src/models/qwen35.cpp:598` (`score = ggml_lightning_indexer(ctx0, q, pooled, weights, pool_mask)`) — same API as `deepseek4.cpp:645` | `q  [d_idx, h_idx, nt/n_stream, n_stream]` f32; `pooled [d_idx, n_pool_or_kv, 1, n_stream]`; `weights [h_idx, nt/n_stream, 1, n_stream]`; `mask` broadcast; output `score [n_pool_or_kv, nt/n_stream, 1, n_stream]` f32 |
| TOP_K | `deepseek4.cpp:650` (`ggml_top_k(ctx0, indexer_score, n_top_k)` wrapped in `ggml_cont`) | in: `score [n, nt]` f32 2-D contiguous; `k = min(score->ne[0], hparams.indexer_top_k)`; out: I32 `[k, nt]` |
| TOP_K_MASK | `src/llama-graph.cpp:3620` (`ggml_top_k_mask(ctx0, kq_mask, top_k, nullptr, nullptr, nullptr)`) | `kq_mask [n_kv, n_batch, 1, n_stream]`; `top_k [n_top_k, n_batch, 1, n_stream]` I32; out: masked kq rows |

## Production shapes to measure at W1 (anchors from committed census TSVs)

Census anchors: `packet-007/S7-02/arc_evidence/census/short_verify_on.tsv`,
`short_decode_on.tsv`, `k40_verify_on.tsv` — per-row `n_idx_topk` in {1,3}: every
idx-bearing graph carries 1 or 3 of the ops above; `max_ne1` 5120-6400 on short-run
verify rows (= in-window n_kv), 262144 only on the first prefill row.

| # | scenario (arm) | op | n_tokens (nt) | n (rows scored / n_kv) | k | iters | notes |
|---|---|---|---|---|---|---|---|
| S1 | verify, short ctx (~5.5k in window) | LIGHTNING_INDEXER | 49 (rs window) | 5120..6400 | — | 3/graph | q rows capped by `GGML_SYCL_SPARSE_FA_QMAX=4096` (env9) |
| S2 | verify, short ctx | TOP_K | 49 | 5120..6400 | `indexer_top_k` (from hparams; print at W1 load — `n_top_k = min(ne0, k)`) | 3/graph | contiguous f32 in |
| S3 | verify, short ctx | TOP_K_MASK | 49 | 5120..6400 (mask rows), n_top_k = S2 k | — | 3/graph | |
| S4 | decode, short ctx | all three | 1 | grow up to 6.4k (same window) | S2 rule | 3/graph | |
| S5 | verify, 40k ctx (`k40` fixture) | all three | 49 | ~40k (q-row cap 4096 applies to FA, not to the indexer score rows) | S2 rule | 3/graph | 1056 prefill rows idx=3; 12 rows idx=1 fa=5 (hybrid-island split) |
| S6 | first prefill (chunked, npp=256) | all three | 256 (chunk) | per chunk | S2 rule | — | only after B1 in production; microbench itself has no gate |

Exact numeric resolution procedure for W1 (no guessbook values): load prints the hparams
line (`indexer_*` fields); the S9-05 harness copies `hparams.indexer_head_size`,
`indexer_n_head`, `indexer_top_k` and the census-derived `n_pool`/`n_kv` per arm into the
microbench invocation. Shapes = formulas above × those printed values.

## JIT expectation (before/after diff = 0 at build; run-time disclosed separately)

* The p009-probe **build** adds zero SYCL kernels (host-only header; acceptance ④):
  NEO cache `398 files / 731,680 kB` must be unchanged immediately after the build.
* Running these three ops on Arc hits **existing** NEO JIT cache entries (production
  W1 runs of packet-007 executed all three ops in the drafter path). If a shape-
  variant nonetheless JIT-compiles, that is a runtime-cache event, recorded
  before/after each microbench run by the S9-05 harness (`find ~/.cache/neo_compiler_cache`
  count + `du -sk`), never attributed to the build.
* The s904_smoke graph B (TOP_K only, n=1024) is likewise expected cache-hit-only;
  phaseC records the before/after snapshot around it.

## Harness precedent

Execution joins the existing census analysis via `device_name == dev_phys` (C-6 join,
`packet-006/S6-04/scripts/s604_micro.sh` header) and the sub-label stream join key
(seq). The launch floor for copy ceilings stays the s602 `microbench_sycl` numbers
(pinned sha256 in `s604_lib.sh:13`) — S9-04 adds the three-op shape coverage above.

## n=1 disclosure (S9-03C Q3)

The microbench medians will be computed from a single run per shape (n=1) at W1 within
the window budget; per the accepted policy, any ceiling decision landing in the
MARGINAL band (per F-02: threshold 151 µs/node, band edges 132/162 µs at 4.5/5.5%)
requires a re-run before arbitration — no n=1 decision inside the band.
