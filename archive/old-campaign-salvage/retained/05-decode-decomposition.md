# Decode-wall decomposition + candidate ranking as of 2026-12-13 (excerpt)

Source: `.workflow_doc/48_development_direction_proposal.md` §B, verbatim excerpt. Candidates 1 (DECFA-1) and 2 (GDN-1) subsequently closed NO-GO; candidate 3 (decode floor) was never probed. Keep for the decomposition and dispatch facts, not as a live plan.

## B. Evidence-based bottleneck assessment

### B.0 Measurement-face decomposition the ranking rests on

- **[F]** Same-family anchors, no-MTP, knob-off pin build, `-ts 7/3`, `-ctk
  q8_0 -ctv q5_1`, `-b 4096 -ub 2048`, `-fa on` (`47_` §14; recorded argv
  face retrieved from `task-b-005` logs): tg = 5.162 t/s @131 072 and
  ≈ 3.004 t/s @262 144; W1 head-anchor reproduced 5.161487 (−0.01 %)
  (`47_` §12.2). Decode walls: **193.7 ms @131K, 332.9 ms @262K**.
- **[F]** Two-point linear decomposition of those walls (context-proportional
  + context-invariant): proportional ≈ **1.06 ms per 1 K KV → 139 ms (72 %) at
  131K**; invariant ≈ 55 ms. This is arithmetic on recorded anchors, **not** a
  measurement of which op produces the proportional term **[H→M1.1]**.
- **[F]** H1 CLOSED REJECTED-partial at the privilege ceiling: host-outer
  decode share ≈ 0.15 % ≪ 5 % band ⇒ the decode wall is **device-dominated**
  (`47_` §18). Engine telemetry (device-busy vs queue-gap split) is
  `INSUFFICIENT_PERMISSIONS` (`47_` §12.1 M-1) — the device-side attribution
  residual is a known, pre-declared face, not new evidence of a gap.
- **[F]** Production config (recorded logs + GGUF print_info): qwen35 arch,
  64 layers = 48 GDN + 16 FA (interval-4), `n_head = 24`, `n_head_kv = 4`
  (gqa ratio **6**). Head dim (`n_embd_head_k`) not present in retained logs
  **[U]** — byte math below is parametric in D (128/256). MTP face-difference
  is carried per `47_` §6.4 (production server runs MTP spec-decode; anchors
  are no-MTP).
- **[F]** KV unique bytes per token at the production cache face (q8_0 ≈ 1.031
  B/elem incl. block overhead; q5_1 ≈ 0.69 B/elem):
  `16 layers × (4·D·1.031 + 4·D·0.69)` = **28.2 KB/token at D=256**
  (14.1 KB at D=128) → 3.7 GB @131K (1.8 GB @D=128), 7.4 GB @262K.
  Unique-equivalent read rate implied by the decomposition: **≈ 27 GB/s at
  D=256 @131K** (53 GB/s effective at full read amplification of 3–6×) —
  far below the ~0.5–1 TB/s combined device face **[H on amplification:
  see B.1]**.
- **[F]** Anti-drift boundaries honored in this ranking: no P2 loader
  reopening (owner-deferred, `43_` §9.13), no q8_0 write-parity rework (the
  B-003 patch achieved byte parity 24/24 but AC4 recorded **loss** +25 %…
  +2715 % on the *write* bench cells; knob default-OFF,
  `30_implement/TASK-B-003.md` §r6.8/§755), no SYCL-runtime reopening, no
  flag-sweep proposal.

### B.1 Candidate 1 (leading) — Long-context decode attention on the
production cache face: quantized-KV `FLASH_ATTN_EXT` at Q=1 executes through
kernels that (i) do not split the KV scan across workgroups on the A770-side
path, and (ii) fold at most 2 of 6 GQA heads in the shared path, so the
context-proportional share of the decode wall is served at a fraction of
achievable bandwidth.

**1. Observed limitation.** 72 % of the 194 ms decode wall at 131K is
context-proportional [F from anchors], and the component whose cost is
proportional to KV length at decode is the 16 FA layers' cache read (§B.0
byte math ⇒ implied ≪ peak read rate). tg decays 5.16 → 3.00 t/s from 131K →
262K — the limitation scales exactly along the owner's target workload axis.

**2. Source-level mechanism (pin `ab789a246`, all verified this dispatch).**
Decode dispatch chain in `ggml_sycl_get_best_fattn_kernel`
(`ggml/src/ggml-sycl/fattn.cpp`):
- oneDNN fused SDPA short-circuits decode: `Q->ne[1] >= 32` gate at the
  dispatch head and `GGML_SYCL_FA_ONEDNN_MIN_Q 32`
  (`fattn-onednn.cpp:16,120`).
- MKL GEMM path requires `Q->ne[1] >= 32 && K->ne[1] >= 1024` (prompt-processing
  only; `fattn.cpp:161-165`).
- **DPAS decode kernel is ineligible for the production cache face**: it
  requires `K->type == V->type ∈ {q4_0, q8_0}` (`fattn-dpas.cpp:51`) and head
  sizes in {64,96,128,256,512} (`:30-31`); production is K q8_0 / **V q5_1** →
  rejected regardless of arch/build (build itself is conditional on
  `GGML_SYCL_SUPPORT_XMX`, `fattn-dpas.cpp:8-14`, and arch list
  bmg/lnl/ptl/wcl — no Alchemist, `fattn-dpas.cpp:23-27`). Env
  `GGML_SYCL_FA_DPAS` defaults 1 (`ggml-sycl.cpp:108,442`) — so DPAS is not
  the silent production path; **it cannot be, with q5_1 V [F]**.
- F16+GQA decode → TILE with gqa-opt (`fattn.cpp:267-272`), but production
  KV is quantized, and the quantized branch reads
  `if (Q->ne[1] <= 2) { if (arch == bmg_g21 || bmg_g31) return TILE; return
  VEC; }` with the comment *"TILE is faster for quantized KV decode on Xe2
  (BMG); keep VEC on untested archs"* (`fattn.cpp:274-281`) — the **A770
  (non-BMG) side keeps VEC**.
- **VEC has no KV-length split and minimal GQA sharing**: grid is
  `⌈n_q_columns/ncols⌉ × 1 × batch` (`fattn-vec.hpp:119`), i.e. ≈ 2–4
  workgroups per FA layer at decode; no `dst_meta`/combine exists in the vec
  path, so each workgroup streams its heads' entire KV span serially.
  (Vec *does* instantiate the (q8_0, q5_1) production pair at all D —
  `fattn.cpp:80` — so it runs; the issue is parallel form, not support.)
- **TILE folds only powers of 2**: `use_gqa_opt` chain folds gqa_ratio by
  {16,8,4,2} (`fattn-tile.hpp:1199-1213`); production ratio 6 → folds **2 of
  6**, leaving ≈ 3× re-read amplification on the B60 side. TILE does have
  split-KV (`parallel_blocks` grid-y + `flash_attn_combine_results`,
  `fattn-common.hpp:684-706, 1093-1135`) — which is exactly what vec lacks.

Net: at 131K decode the FA cache scan is distributed over a hand-full of
workgroups per layer with 3–6× KV re-read amplification; nothing in the pin
routes quantized decode through a full-fold or split-KV path on both devices.

**3. Causal-link evidence.** [F] anchor decomposition (§B.0); [F] H1
device-dominated closure rules the host out; [F] pin dispatch faces above;
[F] the fork's own comment concedes tile-beats-vec for quantized decode on
BMG, leaving A770 explicitly untested; [F] W5/W6: placement faces move tg by
only ~2 % — a placement lever cannot fix a mechanism that reads 3–6× more
bytes than needed. **[H]**: the proportional 139 ms is dominated by these FA
kernels at sub-peak bandwidth (alternatives it could partially hide: mask
read — negligible, shared row `attn_inp_kq_mask f16 [131584,1,1,1]` from
recorded graph log [F]; GDN state traffic is context-invariant [F]).

**4. Expected impact (hypothesis).** Unique-byte ceiling: removing 3–6×
amplification and workgroup starvation moves FA-decode toward its
unique-equivalent floor (3.7 GB ÷ ~0.5 TB/s ≈ 8–15 ms both devices) from a
plausible 80–140 ms share ⇒ decode wall −40…−60 % at 131K (tg 5.16 → ~8–12).
Conservative planning band (partial win, one-sided A770 routing fix only):
**+10…+40 % tg@131K**, growing at 262K (share rises to 83 % of wall by the
same decomposition). Even the low end dwarfs every placement result recorded.

**5. Smallest code change that tests it.** A default-OFF dispatch knob in
`fattn.cpp` (precedent: knob discipline `45_` §2; B-003's
`XELLAMA_KVW_Q8_0`): route quantized-KV decode (`Q->ne[1] ≤ 2`) to the
**split-KV TILE path on all archs** instead of VEC on non-BMG — a few lines
in one function, no KV-format, numerics-layout, or graph change. Full-GQA
fold (ratio-6 variant of the tile fold chain) is an explicitly deferred
second step, only if the first step's measurement says fold-limited remains.

**6. Measurement to accept/reject.** Pre-registered phase gate M1.1
(attribution window, §C) + A/B tg@131K windows with the C-R3 sampler face,
bracketing anchors, tie floors 0.007 %/0.17 % (`47_` §8, §16). Accept band
and stop conditions in §C/§E.

**7. Main risks / failure modes.** (a) The proportional term is not
FA-dominated (some other context-proportional cost the model misses) — the
phase gate is designed to reveal this cheaply and stop; (b) TILE on Alchemist
was "untested" for a reason (compile/perf regressions on Xe1 — e.g.
work-group-static usage) — bounded by build-and-smoke before any timed cell;
(c) gqa fold 6∉powers-of-2 limits step 1's ceiling on the B60 side (accepted:
step 1 targets the A770 starvation, fold is step 2); (d) ggml tensor-split
head placement at `-ts 7/3` is **[U]** (heads vs bytes) — recorded in M1.1;
(e) numerics: TILE vs VEC reduce KV in different orders — output is not
byte-identical [F-adjacent: `46_` byte-face doctrine] — correctness face is
greedy-token identity on the recorded determinism leg class + logit-drift
report (§C); (f) MTP production face differs (Q>1 draft steps already take
different branches [F from dispatch]) — improvement is claimed on the
recorded no-MTP measurement face first, MTP face is a later explicit check,
not an assumed win.

### B.2 Candidate 2 — GDN runs recurrent-only at the pin: no chunked prefill
kernel (`gated_delta_net.cpp:256` `//TODO: Add chunked kernel for even faster
pre-fill`).

[F] 48/64 layers are GDN; the pin has a single recurrent kernel for both
phases (`launch_gated_delta_net`, 405-line file; per-token serial loop with
state resident in registers, warp-owned columns; occupancy note at `:274`
"launch fewer warps" concedes the parallelism tension). **[H]** GDN layers
plausibly dominate long-prompt prefill (the agent-ingest half of the
workload): pp131K is 380 t/s (5.7 min per full-context ingest) and 48/64
layers execute per-token serial work. Causal link is **unmeasured** — no GDN
timing attribution exists in any record [F]. Smallest test: standalone
microbenchmark of the pin kernel at model shapes (the `44_` oracle pattern)
+ a share bound from pp-depth slopes — no production code touched until the
headroom is proven. Chunked-delta-rule implementation (matmul-blocked,
register-tiled for XMX) is a **large** implementation (weeks-class vs
windows-class) with heavy correctness burden (state evolution vs recurrent
reference). Impact if true: pp 345 s → potentially sub-100 s ingest at 131K —
large for agent loops, but it does not touch decode (the worse reported pain)
and its upside is currently unevidenced. **Rationale for rank 2:** highest
ceiling, lowest evidence, highest cost — the phase-2-style gate belongs after
candidate 1 is decided.

### B.3 Candidate 3 — Context-invariant decode floor ≈ 55 ms: weight-streamed
GEMV (`mmvq`/fused-GEMM face) at ~half of combined peak.

[F] Invariant ≈ 55 ms from the same two-point decomposition; model is
Q4_K_XL ≈ 16–17 GB read per token; recorded load log shows
`CPU_REPACK … cannot be used with preferred buffer type` (repack path
inactive) — a concrete [F] thread to pull on. **[H]** weight GEMV achieves
only ~300 GB/s effective across both devices. Smallest test: microbench of
`mmvq` q4_K shapes vs a device copy-kernel roofline (scratch; no production
change). Risks: GEMV micro-optimization is the most-trodden ggml ground
(lowest novelty), its gain is context-invariant (a ceiling of tg→~7 t/s
if 55 ms → ~28 ms with FA untouched at 139 ms), and any "improvement" here
resembles exactly the tuning the owner prohibits unless a *code-level*
deficiency is found. **Rationale for rank 3:** smaller ceiling on the
workload-defining axis (context) than candidate 1, and less actionable
mechanism than candidate 2.

**Why candidate 1 leads:** it is the only candidate that (i) attacks the
share of the wall that *grows with context* — the owner's defining workload
dimension; (ii) already has a measured decomposition (72 %) plus a verified
in-tree structural asymmetry (vec-vs-tile dispatch, DPAS type gate) rather
than an assumed mechanism; (iii) its smallest test is a knob-guarded dispatch
line-change, not a new kernel; and (iv) it is falsifiable within 4 bounded
windows.

---

