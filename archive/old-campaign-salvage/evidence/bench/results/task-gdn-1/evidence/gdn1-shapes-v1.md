# gdn1-shapes-v1 — FROZEN shape set + B(s)/F(s) tables (TASK-B-GDN-1, M0-3)

Frozen: 2026-12-14, M0 dispatch (Implement, Stage A). Pin `ab789a246c1a59fbade35a28100bc2d38ea19188`
(clone `/mnt/nvme/.task003/imp001/clone`, HEAD re-verified this dispatch, porcelain 0).
Measured-kernel byte anchor `gated_delta_net.cpp` sha256
`37231c7f1fd3ec143edd295470ac7ec65c39616446785d7ccbc29c6ad5` (405 ln) — re-measured
host-side AND against a local copy byte-identical at this sha (read-only face below).
These tables are FIXED BEFORE any timed leg (§6.1); any divergence in a window ⇒ §8-10 STOP.

## 1. [U] resolutions by observation (no GPU; [U-6] explicitly NOT here — M1-only per MINOR-1 binding reading)

All file cites are at the pin clone; recorded-log cites give path:line.

### [U-1] Production GDN shape set — RESOLVED
Op-tensor face per `ggml-sycl.cpp:6645–6651` (`S_v=src_v->ne[0]`, `H=src_v->ne[1]`,
`n_tokens=src_v->ne[2]`, `n_seqs=src_v->ne[3]`, `D=S_v²·H`, `K=op_params_i32(0)`):

| field | value | observation |
|---|---|---|
| `S_v` | **128** | `src/models/qwen35.cpp:365` `head_v_dim = hparams.ssm_d_state`; recorded `print_info: ssm_d_state = 128` (`task-decfa-1/evidence/s1-smoke-decfa1-20261214_s0.log:209`; GGUF kv `qwen35.ssm.state_size = 128` :97) |
| `H` (= n_v_heads) | **48** | `qwen35.cpp:367` `num_v_heads = hparams.ssm_dt_rank`; recorded `print_info: ssm_dt_rank = 48` (log:210). Same mapping in the split law `src/llama-model.cpp:726` `n_v_heads = hparams.ssm_dt_rank` |
| `H_k` (= n_k_heads) | **16** | `qwen35.cpp:366` `num_k_heads = hparams.ssm_n_group`; recorded `ssm_n_group = 16` (log:211) |
| `D = S_v²·H` | 786,432 floats | arithmetic on the two rows above |
| v tensor ne | `[128, 48, n_seq_tokens, n_seqs]` | `qwen35.cpp:450–454` (view of conv_qkv_mix) |
| q/k tensor ne | `[128, 16, n_seq_tokens, n_seqs]` | `qwen35.cpp:438–446`; `delta-net-base.cpp:15–28` asserts `S_k==S_v` |
| g, beta tensor ne | `[1, 48, n_seq_tokens, n_seqs]` | `qwen35.cpp:392/410` (`reshape_4d(1, num_v_heads, …)`) |
| state tensor ne | `[128, 128, 48, n_seqs]` | `qwen35.cpp:422`; `delta-net-base.cpp:33` assert |
| model face | arch qwen35, 64 layers, 48 GDN + 16 FA (interval-4), `ssm_d_inner = 6144` | recorded log:165 (`arch = qwen35`), :208; `qwen35.cpp:17–22` is_recr default interval-4 face; GDN skip-layers observed 3/7/…/63 in load log |

Cross-check vs prior-campaign face `44_` §B3.4 ("B60 (state); H=48/HK=16/head 128"):
head-count face MATCHES (H=48, HK=16, head 128).

Production prefill face `s*`: `n_tokens = 2048, n_seqs = 1` — recorded argv face
`-b 4096 -ub 2048` (`48_` §B.0, packet §2.2). n_seq_tokens = n_tokens at n_seqs=1.

### [U-4]/[U-5] K face and KDA/keep_rs instantiation — RESOLVED: `K = 1`, KDA=false, keep_rs=false
- Op impl: `kda = (src_g->ne[0] == S_v)` (`gated_delta_net.cpp:317`); qwen35 g has
  `ne[0] == 1` ⇒ **KDA = false**.
- `keep_rs = K > 1` (`gated_delta_net.cpp:359`). Builder: `keep = cparams.n_rs_seq > 0`;
  keep=false path passes **K=1** (`delta-net-base.cpp:98–101,36`).
- `n_rs_seq` at the campaign tool faces — RECORDED OBSERVATION: every anchor/harness
  load log prints `llama_context: n_rs_seq = 0` and `llama_memory_recurrent: … 0 rs_seq`
  (e.g. `task-b-005/w1-h1-131k-r16-20261212_harness.log:2494`+`:2635`, and all
  `rec15/legs/*/harness.log`, `w0_harness_*.log`, `w0b_harness_det.log`). Pin source
  confirms this is the default face: `llama_context_params.n_rs_seq = 0` default
  (`llama-context.cpp:4397`), set non-zero ONLY via `params.speculative.need_n_rs_seq()`
  (`common/common.cpp:1748`, `common/common.h:417` — returns 0 unless a spec-type
  DRAFT_MTP/EAGLE3/… is configured), and ll.

  anchor/study faces carry NO spec-decode (`47_` §6.4 recorded face).
- ⇒ measured production instantiation = template `<KDA=false, keep_rs=false>`,
  `launch_gated_delta_net<false, false>`; B(s) state term is the 1R+1W-of-s0 form
  exactly as §6.1 pre-declared ("≈ 6.3 MB R+W per launch — K=1 face").
- Disclosed (NOT measured, NOT gated): the MTP `llama-server` face (recorded argv
  `--spec-type draft-mtp --spec-draft-n-max 4`, `47_` §6.4 citing `42_` §1) would carry
  `n_rs_seq = 4` ⇒ K=5, keep_rs=true (K snapshot-slot state writes at prefill). The
  study/anchor face of this campaign is the no-MTP face (`47_` §6.4 verbatim); the
  packet §6.1 frozen state term is the K=1 face. Adopting the MTP-server face as gate
  face would change the frozen B(s) table ⇒ owner act, not executor choice.
- Fusion face ([U-7]) — RESOLVED BY OBSERVATION (refined at pre-CR self-review;
  supersedes the initial dst-tail assumption): production runs the **fused-cache
  launch face**. Chain: `GGML_SYCL_ENABLE_FUSION: 1` recorded (log:33; default 1,
  `ggml-sycl.cpp:112`); at the K=1 face the graph is GDN(K=1 hard-coded) → `new_state`
  VIEW at `tail_off` → CPY → `ssm_states_all` row view (`delta-net-base.cpp:35–53,
  110–118`), and the matcher `ggml_sycl_try_gdn_cache_fusion` (`ggml-sycl.cpp:6631–
  6697`) fires: GDN non-OUTPUT ✓, first computed follower is the CPY (expanded
  immediately, `delta-net-base.cpp:114–116`) ✓, src view at `tail_off` contiguous ✓,
  dst ne `{D, n_seqs, min(n_tokens,K)=1, 1}` with `D = n_embd_s = ssm_d_state·
  ssm_d_inner = 786,432` (`llama-hparams.cpp:271`, Mamba-face branch) ✓, `nb[1] = D·4` ✓.
  ⇒ kernel receives `state_d = cache->data` (the dedicated cache row) and
  `state_slot_stride = 0` (K=1, `ggml-sycl.cpp:6696`); the follow-up CPY is skipped —
  it is not part of the measured launch. Kernel bytes/grid/template identical between
  faces; per-launch byte COUNTS identical (state 1R+1W, 6.3 MB @S=1 — frozen B(s)
  unchanged); only the state-write base pointer differs (dst tail → dedicated row).
  The harness reproduces this fused face (`stateface=fused_cache,slot_stride=0` in
  every leg CSV header). Single measured instantiation ⇒ W-1 runs one face per shape
  (§12 [U-7] both-faces clause not live). Disclosed sub-face: production single-seq
  faces may alias the read row and write row of `ssm_states_all` (same physical 3 MB);
  harness uses distinct buffers — matches the packet §6.1 R+W accounting, ≤2 % page-
  identity effect on the memory floor term only (compute floor dominates at s*, [U-3]).

### [U-2] Per-device GDN placement at `-ts 7/3` — RESOLVED: d* = BOTH devices
- At `-ts` (tensor split) llama creates ONE **Meta device** wrapping SYCL0+SYCL1
  (`src/llama.cpp:158–179` "creating a Meta device with N devices"; recorded at load
  log:130–131 device 0 SYCL0, device 1 SYCL1). All model/compute buffers sit on the
  Meta device (recorded `load_tensors`/`sched_reserve` Meta() faces, log:2480/:3744).
- The meta backend splits the GDN op explicitly: `ggml/src/ggml-backend-meta.cpp:877`
  `handle_gated_delta_net` asserts inputs q,k,v,g,beta split on `SPLIT_AXIS_1`
  (heads axis) and state on axis 2/1/0, and returns the per-device split — i.e. each
  device runs the kernel over its head-aligned slice of every GDN layer.
- Head-alignment granularity for the model at hand: `src/llama-model.cpp:722–770`
  (QWEN35 branch) splits qkv/conv/state tensors in whole k-head-group units:
  `s_cache` (the SSM state cache) segments `{{n_k_heads · head_v_dim · head_v_dim, head_ratio}}`
  (:759–761) = 16 units of 3 v-heads ⇒ with two devices at `-ts 7/3` BOTH devices own
  whole k-head groups of the GDN state and weights for EVERY GDN layer. (Exact
  per-layer rounding is load-time arithmetic, not needed for d*: 70/30 over 16 units
  is nonzero on each side.)
- Runtime corroboration: the pin build with this model and `-ts 7/3` has completed the
  DECFA-1 S-1 smoke and all recorded 47_-study windows without abort ⇒ the
  `handle_gated_delta_net` assert face held (the split-form launch is the production
  face, never a fallback).
- Prior-campaign state face `44_` §B3.4 "B60 (state)": at the PIN meta-device law the
  state is head-split across BOTH devices; the prior face is carried as history only.
- ⇒ `d*` = {SYCL0 (B60), SYCL1 (A770)}: GO requires `H(d, s*) ≥ 2.0` on EACH (§6.2).
- NIT-1 reading (record #30): `share_ctx` reported per-device AND as the
  placement-weighted sum; weight = recorded placement ratio 7:3.

### [U-6] — NOT resolved here (binding reading): in-window M1 only.

## 2. Frozen shape set S (s* first; §4)

| id | n_tokens | n_seqs | gated? |
|---|---|---|---|
| **s\*** | **2048** | **1** | YES (gate face) |
| c1 | 1 | 1 | reported (decode contrast) |
| c2 | 32 | 1 | reported |
| c3 | 128 | 1 | reported |
| c4 | 512 | 1 | reported |
| opt1/opt2 | 1 / 2048 | 4 | optional (time-permit; never gated) |

Instantiation for ALL cells: `<KDA=false, keep_rs=false>`, K=1, `scale=1/√128`,
`neqk1=16`, `rq3=1`. Wide/narrow switch (`gated_delta_net.cpp:277`):
`H·n_seqs·S_v/4 = 48·1·128/4 = 1536 ≥ 1024` ⇒ **C=4 (wide) for every cell**
(incl. n_seqs=4: 6144 ≥ 1024). Grid `launch_gated_delta_net:265`: `(48, n_seqs, 16)`,
block `(32, 2, 1)`.

### Stride face (production-faithful; harness reproduces EXACTLY)

From `qwen35.cpp` build path (observed above): q/k pass through
`build_gdn_l2_norm = scale(rms_norm(·))` (`models/models.h:14–18`) ⇒ materialized
CONTIGUOUS tensors; v remains a strided view of `conv_qkv_mix` (row width
`2·key_dim + value_dim = 2·2048 + 6144 = 10240` floats; the `ggml_cont_*` calls are
commented out at `qwen35.cpp:466–468`). All strides in floats:

| tensor | layout | strides (floats) |
|---|---|---|
| q | `[128,16,T,S]` contiguous | `sq1=128  sq2=2048  sq3=2048·T` |
| k | `[128,16,T,S]` contiguous | same as q (same-stride assert holds) |
| v | view of mix `[10240, T·S]`, v region starts at float 4096 of each row | `sv1=128  sv2=10240  sv3=10240·T` |
| g, beta | `[1,48,T,S]` contiguous | `sb1=1  sb2=48  sb3=48·T` (impl passes beta strides for both, `gated_delta_net.cpp:342–351`) |
| curr_state (input) | `[128,128,48,S]` contiguous | seq-stride `H·S_v²` = 786,432 |
| dst | `[128,48,T,S]` contiguous (scores only at the fused face) | state written to DEDICATED cache row `[128,128,48,S]` (`state_slot_stride = 0` at K=1, `ggml-sycl.cpp:6696`; see [U-7] above — fusion matches, dst tail never touched) |

### B(s) — unique-byte footprint per launch, §6.1 terms (base-10 bytes)

`B(s) = read(q)+read(k)+read(v)+read(g)+read(beta)+read(state)+write(state)+write(dst)`,
each unique address once. Per-shape terms: `q=k=T·S·8192`, `v=dst=T·S·24576`,
`g=beta=T·S·192`, `state R = state W = S·3,145,728`:

`B(T,S) = T·S·65,920 + S·6,291,456`

| id | T,S | q+k | v+dst | g+beta | state R+W | **B(s) bytes** | write frac |
|---|---|---|---|---|---|---|---|
| c1 | 1,1 | 16,384 | 49,152 | 384 | 6,291,456 | **6,357,376** | 49.9 % |
| c2 | 32,1 | 524,288 | 1,572,864 | 12,288 | 6,291,456 | **8,400,896** | 46.8 % |
| c3 | 128,1 | 2,097,152 | 6,291,456 | 49,152 | 6,291,456 | **14,729,216** | 42.7 % |
| c4 | 512,1 | 8,388,608 | 25,165,824 | 196,608 | 6,291,456 | **40,042,496** | 39.3 % |
| **s\*** | **2048,1** | 33,554,432 | 100,663,296 | 786,432 | 6,291,456 | **141,295,616** | **37.8 %** |
| opt1 | 1,4 | 65,536 | 196,608 | 1,536 | 25,165,824 | 25,429,504 | — |
| opt2 | 2048,4 | 134,217,728 | 402,653,184 | 3,145,728 | 25,165,824 | 565,182,464 | — |

§6.1 K=1 check: state term `2·H·S_v²·4 = 6,291,456 B ≈ 6.3 MB R+W` ✓.
C-05 check: worst single allocation (opt2 v+mix buffer) = 402,653,184 B ≈ 0.375 GiB
≤ 4 GiB ✓; instrument sweep max buffer 256 MB ✓.

### F(s) — arithmetic ops per launch from the pin recurrence (non-KDA path)

Counted from `gated_delta_net.cpp:94–197` per head per token (mul/add each 1 flop;
warp shuffles not flops; `exp` = 1 flop; native `exp` count per head-token = 1):

- `kq` dot + reduce: `2·S_v − 1`
- per column (S_v columns/head): `acc.x` 2·S_v + `acc.y` 2·S_v + delta 2 +
  state-update 2·S_v + readout 3 = `6·S_v + 5`
- total per head-token: `(2·S_v−1) + S_v·(6·S_v+5) + 1 = 6·S_v² + 7·S_v = 99,200`

`F(T,S) = 48 · T · S · 99,200 = T·S·4,761,600`

| id | F(s) flops |
|---|---|
| c1 | 4,761,600 |
| c2 | 152,371,200 |
| c3 | 609,484,800 |
| c4 | 2,438,400,000 |
| **s\*** | **9,751,756,800** |
| opt2 | 39,007,027,200 |

### bw_copy declared face (pre-declared matched-face rule, §6.1)

- Sweep footprint ladder (total bytes touched = read + write):
  **F ∈ {4e6, 8e6, 1.6e7, 3.2e7, 6.4e7, 1.28e8, 2.56e8}** — every frozen B(s) is
  bracketed by two sweep sizes (c1: [4e6, 8e6]; s*: [1.28e8, 2.56e8]). Both bracket
  values are reported; `BW_meas(d, B(s))` = linear interpolation in log space
  (log F vs log BW) between the brackets — no extrapolation anywhere in the frozen set.
- Instrument write mix (PRE-DECLARED, fixed): **w_instr = 0.40** (write bytes / total
  touched bytes) at every sweep size. Rule check vs B(s) write fractions (table above):
  max deviation 9.9 pp (c1), s* deviation 2.2 pp — ALL within the §6.1 ±10 pp rule.
- Region decomposition (deterministic, in-source): `W = w·F` written, `R = (1−w)·F`
  read; copy region C = W (reads src[0:W], writes dst[0:W]); read-only region
  R − W consumed by a per-workgroup FMA reduction + one atomic add (result printed;
  never optimized away). Single kernel launch per timed rep.
- reps: N=5 per size, median.

### flops_ref declared face

Naive un-smatted `C = A·Bᵗ` f32 dot-product kernel (one output element per work-item,
row-major A, column-major-transposed B for coalesced loads, NO tiling, NO vector
hints, `-O2` build flag only): N = 1024 cube ⇒ `F_ref = 2·N³ = 2,147,483,648` flops
exact. Reps: N=5, median. Deliberately non-tuned (§6.1: biases floor UP — conservative
for the gate); any sharpening requires an owner-visible record before any gate-adjacent leg.

## 3. Timing protocol (frozen, §5.1/§6.1)

warmup 5 + timed 25 per GDN cell; SYNCHRONIZED WALL timing per rep (steady-clock
around `launch` + `queue.wait()` — the queue-sync'd wall face; host launch overhead
is inside the timed span, identically for every cell and instrument, and is part of
the launch-face cost). Median reported, full 25-rep distribution persisted per leg
(verdict script recomputes median/p05/p95 from the R rows; the binary stores no
summary).
Instruments: 5 timed reps, median. Fill: deterministic host LCG, seed **20261214**
(recorded per leg CSV header; identical seeds across windows ⇒ identical data).
Value ranges (no NaN/inf paths): q,k uniform [−1,1); g uniform [−8,0] (decay logits,
`exp(g) ≤ 1`); beta uniform [0,1); state uniform (−1,1); mix buffer covers q/k/v
regions (q,k regions of the mix are read by neighbors in production layout too).
Leg identity rule (§8-10): every leg CSV carries the full face
(mode/device/T/S/K/KDA/keep_rs/seed/warmup/reps/binary sha); verdict script
re-checks each row against THIS file; mismatch ⇒ STOP.

## 4. Anchors used (all recorded, none re-measured)

- pp131K = 380.448 t/s ⇒ `T_ubatch_recorded = 2048/380.448 s = 5.383 s` (§6.5).
- `share_ctx(d) = 48·T_gdn(d, s*)/5.383`; weighted face
  `share_ctx_w = (7·share_ctx(B60) + 3·share_ctx(A770))/10` (NIT-1; placement ratio
  from `-ts 7/3` recorded argv). `< 0.15` attention flag applies to the weighted face.
- Idle-baseline VRAM faces carried per `47_` §12.1 (B60 ≈ 23.8634 GiB / A770 ≈
  15.8913 GiB free) — attest face.
