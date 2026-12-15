# TASK-IMP-001..004 verdict excerpts

Sources: `.workflow_doc/30_implement/TASK-IMP-00{1,2,3,4}.md`, verbatim excerpts (verdict sections only).

## IMP-001

# Implementation Report

> **DATED-RECORD CLASS (PS-10, 2026-10-28, state Decision-026):** this body
> freezes at session close; later acts on it APPEND dated addenda (BE02-F3 /
> BE03-F1 patterns). Shared artifacts a task touches — `35_test.md`
> (APPEND-ONLY — Test sections are APPENDED, never replaced: BE03-F1),
> `40_code_review.md`, `00_project_state.md`, `90_next_actions.md` — carry
> their own invariants and are never replaced.

Author: Implement Agent (owner-dispatched, TASK-IMP-001)

Date: 2026-12-01

Task-ID: TASK-IMP-001

---

# Task Summary

Title: xellama bench scaffold + kernel-level perf/numerics matrix (9 types, both GPUs, oracle ± reorder, candidate)

Objective: Stand up `xellama/` (own dequant→f16+oneDNN `mul_mat` candidate)
against the pinned ggml-sycl oracle (`ab789a246`) on real inventory tensor
shapes; produce the machine-readable perf+numerics matrix, L0 bit-exactness
gate, anchor refresh, tolerance table, and summary feeding gate G-K.

Summary: ALL ACs met. Anchor refreshed at both binary faces (AC anchor =
llama-bench built from the oracle tree @ab789a246, icpx 2026.2.0: pp131072
380.448 (+35.71 % vs carried), pp262144 258.974 (+31.47 %), tg@131K 5.162
(+13.69 %), tg@262K 3.004 (+14.21 %) — drift attributed to environment +
harness face, NOT to code pin, caveats recorded). L0: 9 types × 2 devices ×
1256 real blocks, 100 % bit-exact. Matrix: 2400 rows (3 arms × 2 devices ×
400 rows incl. calibration), zero gaps, validator PASS + negative selftest
PASS. Headline: candidate (dequant→persistent-f16 + oneDNN matmul) loses
decode (median 2.06× slower @M=1 — f16 byte-width vs quantized-weight reads,
by design) and wins batch (median 0.62× @M=128), ≈parity @M=4096.

---

# Acceptance Criteria


## IMP-002

# TASK-IMP-002 — Implementation Report

> **FINAL** (supersedes living draft; process note in §Process).
> Status: **COMPLETE** — all four ACs evaluated; AC-2 perf clause fails and
> is handled via the packet's documented-loss + cost-analysis path.

- Task: non-matmul qwen35 forward primitives (IMROPE rope, RMSNorm, SwiGLU,
  ssm_conv1d, KV-write q8_0-K/q5_1-V, quantized-KV decode attention) + oneDNN
  SDPA probe wrapper, validated at L1 against llama.cpp/ggml oracle at pin
  `ab789a246`, B60 + A770.
- Tolerances: TASK-IMP-001 D-002-1 (gate atol f16 1e-1 / f32 1e-2; rtol is a
  structural detector only — never gates).
- Evidence dir: `xellama/bench/results/task-imp-002/`.

## Per-AC verdicts

### AC-1 — L1 parity ≤ tolerance, ≥3 real shapes each, both devices: **PASS**
Fresh CSVs (regeneration 2026-12-02 07:35–07:41 JST, all windows attested
`service=inactive foreign=none` pre+post; `attest.log`, `run_order.txt`):
`op_parity_B60.csv` (59 rows), `op_parity_A770.csv` (59 rows), validator
`--no-grid` **PASS ×2** (0 violations). Max gate-referenced deviations
(≡ `ref_max_abs` column): rope_q/k ≤3.4e-4, rms_norm ≤7.4e-3 (f16, gate
1e-1), swiglu ≤3.8e-6, ssm_conv(+fused) ≤1.4e-6 — B60 == A770 bit-identical
on static-op rows. **kv_write q8_0/q5_1: `byte-mismatch=0` on all 12 cells**
(rows {1, 4096, 16384} × {q8_0, q5_1} × {B60, A770}) — byte-exact store vs
pin `_ref` semantics, plus dequant-parity gate rows.

### AC-2 — kv-decode-attn parity AND ≥ oracle−2%: **numerics PASS / perf documented-loss**
Parity: 15 cells/device (n_kv {1k,16k,131k} × M{1..5}), `status=ok`,
`ref_max_abs ≤ 6.4e-6`-class vs f64 online-softmax ref over quantized cache
bytes. Perf clause fails by 7–56×; documented loss + cost analysis written
into `SUMMARY.md` §AC-2 (candidate pin-VEC transcription re-reads cache with
scalar 32-block items; 131k decode ≈14.4 s/token vs oracle 0.68 s/token at
65 layers; gap is implementation depth, pin math itself reaches oracle speed
— feeds G-K).

### AC-3 — oneDNN SDPA wrapper measured (no rewrite): **DONE**
`sdpa_B60.csv`, `sdpa_A770.csv` (+ sidecars), validator PASS ×2; reference
numbers recorded for O2.

### AC-4 — Negative test seen: **DONE**
`op_neg_B60.csv` probes fired (rc=0) and validator `--selftest-negative`
caught both injected traps ("zero-timing caught: True; missing-row caught:
True" — SELFTEST PASS on the fresh dataset).


## IMP-003

## AC1 — per-family best native candidate vs oracle, decode + prefill, both devices, verdict ≥−2 %/<−2 % with numbers

Status: **Pass** (the measurement criterion is met; the measured verdict is
"< −2 %" for every family)

Evidence: `xellama/bench/results/task-imp-003/matrix_imp003a.csv`
(616 rows = 22 cells (21 real from `cells_imp003.txt` + 1 driver-kept
calibration) × {oracle 6 M, mvec 4 M, tile 2 M, dcvt 2 M} × 2 devices;
zero gaps) + `analysis_imp003a.txt` + full tables in
`xellama/bench/results/task-imp-003/SUMMARY.md`. Headlines: decode-M1
effective weight GB/s — oracle 273 (B60)/277 (A770) vs nv_mvec 47/71;
prefill avg TF/s — oracle 55.3/59.1 vs nv_dcvt 40.4/43.2, nv_tile 2.5/3.9.
Per-family medians (range): decode B60 q4_K −96.1, q5_K −96.4, q6_K −87.4,
iq4_xs −80.4, q8_0 −76.9; A770 −80.8/−76.0/−71.2/−79.7/−79.2; prefill
(all families) B60 −22.7…−29.1, A770 −26.3…−27.7. All 20 verdicts
"< −2 % SLOWER". Cross-check: oracle numbers reproduce the 001 oracle
envelope (53–68 TF/s prefill class; decode q4_K 150 µs @17408×5120 B60).

Notes: D-003-3 (prefer DPAS on Xe2+) honored — DPAS/XMX is structurally
inapplicable to the M≤5 matvec (arith. intensity ≤ 5 FMAs per ~0.5 weight
byte) and nv_tile deliberately omits it to MEASURE the SIMT ceiling (−93…
−96 % vs DPAS-class oracle = the recorded why); nv_dcvt rides oneDNN (DPAS
internally). Rationale per kernel in `kernel_design_notes.md`.

## AC2 — reorder-elimination verdict: resident-bytes table + program-level statement with GiB saving

Status: **Pass**

Evidence: `xellama/bench/results/task-imp-003/memory_table.md`. Resident
bytes (2-D inventory, model sha 3f227079…b01e): q5_K 7.382 / iq4_xs 2.910 /
q4_K 2.850 / q6_K 2.666 / q8_0 0.122 GiB (five-family set 15.930 of 16.340
total). Verdict: **NO — 0.00 GiB (0.0 %) savable.** Source evidence at the
pin: `ggml_backend_sycl_buffer_init_tensor` allocates only a host flag
struct for reorderable types (ggml-sycl.cpp:822-844, host clone
/mnt/nvme/.task003/imp001/clone); `reorder_qw_planar` doc: "Reorder … in
place … without a full-size temporary copy" (ggml-sycl.cpp:4523+); reorder
applied lazily to the existing buffer (`opt_for_reorder`). Elimination
would COST the decode speedups measured in 001 (q4_K 1.40–2.65×, q5_K
1.62–3.65×, q6_K 3.74–6.65×, q8_0 2.73–6.25×; iq4_xs 0.76–1.29× no
benefit) while freeing nothing.

Notes: falsifies the inherited planning assumption "reorder ON ≈ 2× quant
bytes resident" (DEV-003-2 below) — recorded with line-level evidence.

## AC3 — numerics within tolerance; dequant semantics bit-checked

Status: **Pass**

## IMP-004

## 1. Outcome (per-AC verdicts)

| AC | Verdict | Evidence (`xellama/bench/results/task-imp-004/`) |
|---|---|---|
| AC1 planner dry-run @262K feasible + ±10 % calibration + B60-only REFUSE ~1.1 GiB | **PASS** — dual 65:35 FEASIBLE (B60 HW 18.35 / A770 6.29); B60-only REFUSE rc=2 **deficit 1.10602 GiB**; calib face **13.2588/13.1106** vs measured 13.14/13.05 (+0.9 %/+0.5 %) | `planner_checks_output.log`, `plan_*.log`, `pred_*.csv`, `placement_dual_262K_6535.csv` |
| AC2 dual-row demo, instrumented cross-device bytes/token = 0, both util > 0 | **PASS** — `dev2device = 0` AND `load = 0` per token on all 8 sweep + 3 audit passes; busy B60/A770 both > 0 every row with order tracking the realized ratio; per-token traffic = host-origin ingest 20480 B + declared-combine 40960 B | `duo_imp004a-1202T0257.csv`, `validate_duo_004.log`, `ac4_audit_chunktest_64.log` |
| AC3 ratio sweep ≥4 × pp/tg + noise-floor verdicts + recommendation | **PASS** — 8/8 cells {7,3}{65,35}{6,4}{75,25}×{tg,pp}, 31 reps/5 warmups median; deltas from best 11.5–27.1 % (smallest pairwise 3.4 %) ≫ floors (0.17 %/0.007 %), no ties; **recommended 6,4** (clear winner both proxies: 12.005 ms tg / 196.182 ms pp) | sweep CSV + `SUMMARY.md` table + validator verdict lines |
| AC4 arena chunk audit + sysman on A770 | **PASS** — live census worst segment 170 MiB; cap enforced at allocation; 5 GiB logical → `[4096,1024]` MiB (CHUNKTEST PASS); refuse-to-load fires with stated deficit; all capacity reads `zesMemoryGetState` under `ZES_ENABLE_SYSMAN=1` (no fallback path exists) | `ac4_audit_chunktest_64.log` |
| AC5 negative test (planner infeasibility fires) | **PASS** — injected tiny-cap (A770 4.0 GiB) and 1M-ctx dual both REFUSE rc=2; reproducible rerun | `plan_neg_tinycap.log`, `plan_neg_1M.log` |

Test face: in-task battery appended to `35_test.md` as CLAIMS-to-verify
(C1–C13 with re-derive commands); independent Test round is Row-dispatch
per the established depth-limit precedent (DEV-001-3/003-1 pattern — no
