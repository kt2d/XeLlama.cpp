# S-05-run — packet-002 GPU measurement window (2026-12-15, single stop window, serial 1 stream)

Produced by S-05 (Implement) with `campaign/run-topk-mask-v3.sh` (sha256
`84104ed08f31768d9e609320cd179d75668620274b6492c8bb6529f8e1b338a0`, identical to
the S-04 validation record; copy pinned in this bundle).
Host Arc `192.168.0.31`, working dir `/mnt/nvme/XeLlama.cpp/.packet002/s05-window/`
(raw uncompressed fallback logs remain there; this bundle carries them gzipped).

## Bundle map
- `run/<arm>/<phase>/conditions.txt` — hard gate 3 conditions header (12 files:
  2 arms x {accuracy, fallback, session, vram/ub2048, ub1024, ub512} minus
  shared). `build_mode` line records the **JIT default assumption**
  (S-01 blocked; `GGML_SYCL_DEVICE_ARCH` unset; 10_plan.md D3/R3).
- `run/<arm>/accuracy/requests.jsonl|summary.txt` — greedy 3 + needle 3 arms,
  content sha256 + needle code presence.
- `run/<arm>/fallback/` — separate `GGML_SYCL_DEBUG=1` run (D4).
  `server.log.gz` (raw, ~360 MB uncompressed), `op_histogram.txt`,
  `summary.txt` (`topk_hits`, `sycl_op_calls`), `keyword_fallback.txt`.
- `run/mechanism_evidence.md` — S-05 supplementary extraction: supports_op
  true/false counts, `[SYCL][OP] call ggml_sycl_op_top_k_mask` counts,
  load-time `resolve_fused_ops` warning counts, op-histogram delta table,
  workload-identity lines. **Read this first for gate 2.**
- `run/<arm>/session/` — `session_summary.txt` (per-step wall/prompt_n/cache_n/
  tps + TOTAL), `acceptance_lines.txt` (raw DFlash acceptance/mean len lines),
  `acceptance_snapshots.tsv`. Note: derived ACC_STEP/MEANLEN_STEP columns are
  degenerate (short 27-token decodes); use raw `acceptance_lines.txt`.
- `run/<arm>/vram/ub*/` — `slope.txt` (OLS), `vram_samples.tsv` (load-start /
  loaded / probes / post-stop — R5), `probes.jsonl`, `vram_l0_audit.txt`
  (built-in Level Zero sampler audit — verified on-host, see below).
- `run/compare/verdict.txt` — harness compare output (see caveat under gate 2).
- `assert_ur.txt` — GGML_ASSERT / UR_RESULT_ERROR grep over all 12 server logs (all 0).
- `window.out` — orchestrator timeline (phase START/END + accuracy checkpoint).
- `window.out.failed1-loadperm`, `window.out.failed2-loadperm` — the two
  launches blocked by the model-file permission (`kent:kent 600`), before the
  owner's chmod (11:13:09Z). Evidence, not failures of the harness.
- `run-topk-mask-v3.sh`, `s05_window.sh` — exact scripts run.

## Headline results (details / re-extraction commands)
- Accuracy: 6/6 IDs `AGREE` (sha256 equality; anomaly arm judged by agreement).
  `grep -h RESULT run/*/accuracy/summary.txt`
- Mechanism: baseline = 320 `supports_op ... TOP_K_MASK ... -> false` lines,
  0 `ggml_sycl_op_top_k_mask` SYCL executions, 2 load-time
  `resolve_fused_ops ... set to disabled` warnings; after = 0 false,
  1664 fused executions, 0 warnings. Core matmul op counts identical
  (59496/30010/17096); aux-op reductions are exact multiples of 1664.
  **compare.py's proxy gate (topk_hits baseline==0) FAILs on the 320 supports_op
  decision lines — a wording artifact of the proxy, not a counter-evidence;
  the packet gate wording (CPU fallback gone) is evidenced by the lines above.**
  Re-grep: `zgrep -c "op->op=TOP_K_MASK.*-> false" run/baseline/fallback/server.log.gz`
- Speed: TOTAL_SESSION 739.639 s → 718.780 s (−2.82%, limit +2.0%),
  incremental prefill shown by per-step cache_n.
- Capacity: slope deltas ≤ 0.0002 KiB/token at ub 2048/1024/512 (unchanged).
  Instrument note: absolute slopes (17.07/10.81/1.03, r2≈0.68, 3 probes,
  2-GPU split) are **not comparable** to the premise-sheet 42.6/39.7/37.4
  (single-B60 discrimination run); only the between-arm identity is claimed.
- assert/UR: 0 in every server log.

## Timing (window actuals)
Window 11:13:18Z→12:34:31Z = 81m13s (est. 2–3 h). Longest silence: session
step0 ≈ 351 s (62k-token initial prefill + decode, single request). Model load
≈ 2.5 min; 34k needle request max 230 s. Per-phase durations in `window.out`.
