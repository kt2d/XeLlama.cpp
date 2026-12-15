# Kernel/tooling asset classification + evidence base (excerpt)

Source: `.workflow_doc/43_fallback_b_strategy.md` §1–§2, verbatim excerpt. Asset code itself is not in this zip; paths refer to the harness-side xellama tree.

# 1. Evidence base (all dated, cited — no re-measurement in this doc)

| Fact | Value | Source |
|---|---|---|
| G-A final grid | pp131 FAIL ×10.1 · pp262 FAIL ×12.7 (CO-RUN lb) · tg131 FAIL ×21.3 (harvest) · tg262 FAIL-bounded · load FAIL +10.7 % · bytes=0 PASS · VRAM FAIL +11.7/+12.0 % (harvest) | ga-report §1/§5 (archive) |
| pp shape vs ctx | 136 → 36.5 → ~20 t/s @16K/131K/262K (non-linear) | ga-report §1; draft r27 |
| Structural deficit reading | per-chunk host orchestration dominates at scale (kernel times « step walls); NOT any single kernel | ga-report §3 structural note (observation class per brief §2.2) |
| 512-row cliff | class = batched per-row compute when one ubatch >512 rows; exact region unresolved; fix REJECTED (owner ①) | ga-report §2.1; draft r28 |
| Loader face | our dual load 66.4 s (×3 + 65.69 clean; incl. ~12 s sha stream) vs carried llama.cpp load wall 195 s dual / 55 s single | ga-report §1; 41_ §0.2 [V]; draft r8.1/r10 (cold-cache caveat) |
| Baseline anchors @ab7 | pp131072 380.448 / pp262144 258.974 / tg@131K 5.162 / tg@262K 3.004 (llama-bench, icpx 2026.2.0) | 001 AC1 (archive) |
| Production baseline runs the model | llama-server @ab7 runs qwen35 (64L trunk + MTP spec-decode) with `-sm tensor -fa on -ctk q8_0 -ctv q5_1` | 42_ §1 [V] |
| ggml-at-pin kernel inventory | SYCL GDN kernel exists (`gated_delta_net.cpp`; `GGML_OP_GATED_DELTA_NET` @ggml.h:583); fattn family (tile/vec/onednn/sparse); mmvq/dmmv; monolithic ggml-sycl.cpp dispatch (7596 ln) | host read-only probe 2026-12-05 (C-02) |
| ggml extension points | `ggml_backend_register` (ggml-backend-reg.cpp:298); `ggml_custom_op` (ggml.h:2786, ggml-impl.h:203) | host read-only probe 2026-12-05 |
| Tree face on host | `/mnt/nvme/llama.cpp` HEAD = **cbe28bb3c** (campaign pin); anchors/baseline binary built at **ab789a246**; blobless clone at ab789a246 exists (`/mnt/nvme/.task003/imp001/clone`) | host read-only probe 2026-12-05 |
| Planner calibration | weights predicted exact; device peaks +11.7/+12.0 % = driver/context overhead unmodeled ⇒ calibrate in B | unfinished-items B9 |
| VRAM @262K envelope | B60-only infeasible (−1.11 GiB); dual fits; A770 ≤4 GiB allocations; sysman authoritative | 40_ §1.5 [V]; 004 |

**Prohibited inferences carried forward** (brief §2.2): no "glue 10× ggml
measured", no "pp delta = host-overhead multiplier", no "B provably
restores performance". B's economics must be re-measured under B's own
criteria.

# 2. Kernel & tooling asset classification (brief §3.2)

Reading discipline: correctness, performance, device, quant types,
dependencies, and unresolved matters recorded **separately per asset**;
nothing is "done + oracle-validated" as a blanket. Classes: **A**
port-priority · **B** port-after-connection-design · **C** held
(no demonstrated perf value) · **D** unresolved/experimental. Every
portability statement below is PROVISIONAL pending TASK-B-001 source-level
confirmation (brief §4.2: no portability assertions without source
confirmation — B-001 is the task that produces them).

## 2.1 Class A — port-priority candidates

| Asset | Files | Correctness face | Perf face | Devices / quant | Reuse form in B | Unresolved |
|---|---|---|---|---|---|---|
| Bit-exact dequantizer family (9 types) | `xellama/quant/dequant_sycl.cpp`, `block_layouts.h`, `kernels/gemm_native/nv_dq.inc` (bit gate) | L0 18/18 bit-exact on 1256 real blocks ×9 types ×2 devices (001 AC2); nv_dq 10/10 (003 AC3) | n/a (substrate) | B60+A770 / 9 types | test-oracle + building block for any custom quant op; pin-verbatim provenance | none known; port only if a B-op needs it |
| Dual parallel loader + GGUF v3 reader | `xellama/gguf/gguf_loader.*`, `model/runner.cpp` ctor path, `mem/arena` staged upload | sha256 gate + inventory byte-closure + 866-tensor offset closure | 66.4 s dual @262K (×3+clean) vs carried 195 s dual face | B60+A770 / all | loader-tool / fork patch candidate (REAL, portable per executor draft §2.3) | re-score vs loader at chosen pin; cold-cache split documented (r10) |
| Oracle/parity/window toolchain | `xellama/tests/{oracle,parity,probe}/*`, `tests/validator/*`, `scripts/sweep*` (attest/settle/resume/cooldown), corun-auditor (process-level v2), trunc-ladder + oracle_cpu/atlas (005) | L0–L3 methodology proven end-to-end; negative selftests PASS | n/a | both | THE "oracle re-diff in CI" asset (41_ §1.C); B-test-harness core | validator-hybrid `--arm-ms` hygiene (governance batch) |
| CR-arithmetic helper chain + findings | `kernels/ops.h` (sycl_cr_div/mul_rn/round_away), `tests/probe/recip_probe*`, `q8probe` | byte-exact chain reproduced independently by Test (002 independent round PASS) | n/a | both; quantizer domains | correctness toolchain for any quant-parity work | LIM-1/2 subnormal exclusions documented |

## 2.2 Class B — connect-after-design candidates

| Asset | Files | Correctness face | Perf face | Reuse form in B | Unresolved |
|---|---|---|---|---|---|
| Placement planner (pure CPU, inventory-driven) | `xellama/plan/placement.*` | calib +0.9/+0.5 %; REFUSE deficit 1.10602 vs carried 1.11; weights exact (004 AC1) | n/a (planner) | capacity/placement decision tool for `-sm tensor` ratio + future split design; **calibrate +11.7/+12.0 % driver/context overhead (B9)** | ggml splits, not our table, govern at B0 — planner outputs decision inputs, not placement truth |
| Two-context device model + arena discipline | `xellama/device/hosts.*`, `mem/arena.*` | sysman-authoritative hard-fail design; ≤4 GiB enforced at allocation; refuse-to-load proven (004 AC4) | n/a | design pattern (+candidate code) for B1 dual-device control extension | dev2dev absent by construction (R6) — same constraint ggml lives under |
| GDN semantics contract + pin graph facts | draft r2.1/r2.2/r5 (archive); `kernels/gdn.*` | pin-mirrored; oracle stage atlas REF≡oracle at every GDN stage (005 r14) | not separately won | **documentation/spec asset**; ggml already has `gated_delta_net.cpp` at pin (SYCL face = recurrent for both phases, pin TODO for chunked) — kernel port LOW value; chunked-prefill idea = B1 optimization candidate, not port | 005 GDN kernel carries fixed rc#20 (warp index) — if ever reused, re-verify vs 512-cliff class (§6.3) |
| FA prefill tiled online-softmax; quant-KV decode attention; quant-KV write | `kernels/fattn.cpp`, `kernels/e2e.*` softmax_chunk/pv_finalize, `kernels/kvcache.cpp` | fattn DecodeK numerics PASS (002); KV write byte-mismatch 0 ×12 cells; FA prefill = runtime face used at G-A | decode-attn VEC transcription 7–56× behind oracle (documented loss, 002 AC-2); prefill FA never compared vs oneDNN-SDPA (O2 OPEN) | port ONLY if B-001/B-004 show a ggml gap the asset closes; KV-write byte-parity kept as reference | O2; comparison conditions not matched (class-D flag) |
| Dual-row zero-transfer execution path (duo demo) | `xellama/duo/duo_main.cpp` | dev2device=0 AND load=0 per token × 11 passes; validator proven (004 AC2) | ratio 6,4 recommended (row-split mechanism) | evidence + mechanism reference for B1 placement study; NOT a B0 component (ggml `-sm tensor` is the baseline mechanism; ab7 baseline IS tensor-split) | row placement via ggml tensor-split mapping only (executor draft §2.3); scheduler removal is lost under B |

## 2.3 Class C — held (no demonstrated perf advantage; not ported)

| Asset | Measured verdict | Cite |
|---|---|---|
| 001 candidate dequant→f16+oneDNN `mul_mat` (persistent f16) | batch win 0.62× med @M=128 BUT win enabled by persistent-f16 mirror — capacity-infeasible at 262K (2× resident, r5 rejected); decode loses 2.06× @M=1; ≈parity @4096; DEC-001-3 fairness caveats | 001 AC5, SUMMARY §3 |
| nv_dcvt (per-call dequant→f16+oneDNN) | −23…−29 % all families both devices (003) | 003 AC1 |
| nv_mvec fused decode matvec | −71…−96 % (dequant-rate-bound) | 003 AC1 |
| nv_tile SIMT ceiling probe | 22–24× behind (by-design D-003-3 evidence) | 003 AC1 |
| Reorder elimination | saves **0.00 GiB** (in-place reorder at pin — planning premise falsified) | 003 AC2/DEV-003-2 |
| 002 standalone primitives (rope/rms_norm/swiglu/ssm_conv) | parity clean (≤3.4e-4…7.4e-3) but ggml has equivalent ops at pin → **ggml-side equivalent ⇒ no port** (brief §4.2 category) | 002 AC-1 |
| fattn DecodeK at current depth | 7–56× behind oracle (documented loss) | 002 AC-2 |
| Native-layout fused GEMM family (general) | all native candidates behind the oracle | 003 verdicts |

## 2.4 Class D — unresolved / experimental (do not port as-is)

| Asset/matter | Why D | Screen before ANY reuse |
|---|---|---|
| **Batched per-row producers (512-row cliff class)** — the 005 runner's batched paths (GDN convpack/hist batched path, batched row-offset producers, QTILE=512 FA tiling interactions) | correctness defect UNRESOLVED (owner ① rejected fix); chaotic decay beyond 512 rows (0.99991→0.7548 ladder) | any kernel considered for port must be screened for >512-row batch assumptions and proven at rows>512 against oracle (TASK-B-001 AC) |
| 005 runtime glue (runner/exec/duo-for-runtime, matvec/gather/combine helpers) | built on the G-A-failed base; contains forensic scaffolding | B-001 classifies helper-by-helper; none auto-ports |
| `XELLAMA_DRAIN` QOF path + all XELLAMA_* forensic env hooks | drain path **proven poisoned**; scaffold never stripped (unfinished-items B2) | never inherit into B; port-by-exception only with hooks stripped |
| Multi-token GDN faces pre-rc#20/#28 | superseded by fixes; historical faces void | context only |
| Shape-dependent determinism (B3) | unexplained | parity-harness design caution |

## 2.5 Findings/documentation carried (non-kernel assets)

Anchor-token mode-chaos envelope; REFUSE-threading fix pattern (joinable
thread terminate); FA-gate semantics map; window discipline pack (attest,
settle-gate, noise floors 0.007 % pp / 0.17 % tg, co-run rule);
`xellama-placement-v1` CSV format; O1 ratio knowledge (row-split 6,4
recommendation; ggml face `-ts 7,3`); qwen35 graph facts (r2.2/r5);
quant-table non-standardness (tsz probe table, 005 r14-A).

