# p008_probe — FA branch/read-width probe for census v2 (packet-008 S8-02)

<!-- MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY -->

**MEASUREMENT ONLY — NEVER MERGE — NEVER DEPLOY.**
Branch `p008-probe` derives from `p007-census2`@`54dfcb425`. The diff is measurement-only
(host-side counters in the FA dispatch chain + census TSV appends); it never changes
dispatch behavior, launch shapes, or any kernel. **Zero new SYCL kernels** — the NEO JIT
cache must stay byte-invariant across probe runs (S8-02 acceptance ③).

Spec canon: `campaign/packets/logs/packet-008/S8-01/analysis/probe_spec.md` (cols 54–64).
This README is the operational doc (column semantics + how to read + declared deviations).

## Gate

`GGML_SYCL_FA_PROBE` — **unset / empty / `0` = OFF (default)**; `1` = branch+shape columns;
`2` = `1` + mask row sampling (diagnostics only — each sampled call costs a stream sync).
Any other value: `ggml_check_sycl()` prints a `[P008_FA_PROBE] CONFIG ERROR` banner and
**aborts at startup (fail-CLOSED)** — acceptance ④. The probe binds only while the census
(`GGML_SYCL_GRAPH_CENSUS=<path>`) owns a run; census OFF ⇒ probe columns do not exist.

OFF semantics (acceptance ②): unset ⇒ every hook is one predictable branch back; no
banner, no counters, no file I/O, no device calls — census rows are **byte-identical to
census v2** (the first 53 columns are additionally a byte-prefix of every probe-ON row —
acceptance ①, mechanically verified in `s802_gates_workspace.sh` + Arc phase C).

## Columns (census v2 col 53 `row_kind` + these 11 ⇒ 64)

| # | col | meaning |
|---|-----|---------|
| 54 | `fa_branch` | kernel branch of the FA selection: `0`=none, `1`=sparse→DPAS-Xe2, `2`=sparse→DPAS-sg8, `3`=sparse→MKL, `4`=DPAS-Xe2, `5`=DPAS-sg8, `6`=MKL, `7`=ONEDNN, `8`=VEC, `9`=TILE, `-1`=mixed in-run. Xe2/sg8 identification comes from the **selection result** re-evaluated via `ggml_sycl_flash_attn_ext_dpas_variant()` (side-effect-free predicates, no arch-table duplication in the probe) |
| 55 | `fa_sparse` | `1` iff a sparse gather re-entry was consumed this run (direct gather evidence; `max` over calls) |
| 56 | `fa_q_rows` | `Q->ne[1]` of the **original** (pre-gather) FA op, `min` over calls; `-1` = no FA call (decode=1 / verify=2–4 / prefill=ubatch rows) |
| 57 | `fa_n_kv` | original `K->ne[1]` (real KV length), `max` over calls |
| 58 | `fa_n_kv_eff` | effective read width: gathered `n_kv_g` when sparse (2560/66,048), else `fa_n_kv`; `max` |
| 59 | `fa_sel_cap` | original `op_param[4]` (n_sel; production QSA = 2051, threshold math 5120/132,096), `min`; `0` = op without n_sel; `-1` = no FA call |
| 60 | `fa_shape_digest` | `hash(D, Q->ne[2], K->ne[2], K->type, V->type, mask!=NULL, causal, n_stream)` as 16 lowercase hex chars; FIRST value seen. `causal` is constant 0 in this tree (no causal op-param). `n_stream` proxy = `mask->ne[3]` (1 when no mask). Production FA = one digest; drafter/other-model FA ⇒ a different digest ⇒ `fa_anom` bit1 |
| 61 | `fa_anom` | bitmask: bit0 branch mixed, bit1 shape mixed, bit2 `fa_n_kv_eff > fa_n_kv`, bit3 sparse with `fa_sel_cap <= 0`, bit4 (decode/verify-labelled runs only) aggregated `fa_q_rows` ∉ {1,2,3,4} |
| 62 | `fa_mask_rows` | level 2 only: mask rows D2H-sampled this run (cap 32 calls, 1 row each) |
| 63 | `fa_mask_finite` | level 2 only: sum of finite elements over sampled rows (≈2051+tail expected for decode @ level 2) |
| 64 | `fa_mask_nonzero_finite` | level 2 only: finite && ≠0 elements (the QSA structure predicts 0) |

Aggregation rule (probe_spec §3): values equal across all FA calls in the run (48 layers ×
n_g share one path) ⇒ that value; disagreement is recorded as `fa_anom` (the anomaly itself
tests the S8-01 firing hypothesis).

## Reading the columns (S8-03/04 arms use level 1)

* Decode @ n_kv≥5120 (40k/108k): expect `fa_branch∈{1,2}`, `fa_sparse=1`,
  `fa_n_kv_eff=2560 < fa_n_kv`, `fa_sel_cap=2051` — the gather evidence line.
* Verify / short decode: `fa_sparse=0`, `fa_n_kv_eff == fa_n_kv` (dense full read).
* `[FA-DISP]` (`GGML_SYCL_MKL_FA_DEBUG=1`, existing, zero-patch) cross-checks n_kv/Q per
  call against the census row; branch-level truth is the probe's (see probe_spec §1).

## Declared deviations from probe_spec (read together with the spec)

1. **sparse → {ONEDNN,VEC,TILE}** (post-gather selection outside the pre-mapped
   `{Xe2,sg8,MKL}`): keeps the dense branch code (`7/8/9`) with `fa_sparse=1` instead of a
   new enum. Such rows are anomaly signals by construction (the ≤108k hypothesis says they
   cannot appear; if one does, S8-05 triages it together with `fa_anom`).
2. **level-2 mask sampling** samples row 0 of the **original** op's mask (pre-gather — the
   selection density is what the column measures), up to 32 calls per census run, via one
   D2H `memcpy` + `wait` per sampled call (a copy op, not a kernel). Graph-capture
   recording queues skip sampling silently; device errors are swallowed (observational) —
   gaps stay visible because `fa_mask_rows` counts only successful samples.
3. **`fa_q_rows`/`fa_sel_cap` = `-1` when the run has no FA call** (instead of 0): rows
   where 56/59 read `-1` are "no FA this run", distinct from a real n_sel=0 op.
4. `causal` digest input is constant 0 (this tree's FLASH_ATTN_EXT has no causal param —
   matches the probe_spec production expectation "causal=0").

## Files

* `ggml/src/ggml-sycl/p008_fa_probe_core.hpp` — pure-C++ core (parse/digest/aggregation/
  row append), unit-tested on CPU.
* `ggml/src/ggml-sycl/p008_fa_probe.hpp` — SYCL/ggml glue (startup_check fail-closed,
  thread-local run binding via `binding_guard`, sparse mark/note, level-2 D2H).
* hooks: `fattn.cpp` (note after selection), `fattn-sparse.cpp` (mark before both gather
  re-entries), `fattn-dpas.{cpp,hpp}` (branch variant identifier), `ggml-sycl.cpp`
  (startup_check + run struct + census header/row appends — the declared pair of `\n`
  tail edits keeps probe-OFF output byte-identical).
* `p008_probe/build_test.sh` + `test_fa_probe.cpp` — CPU-only unit test (no GPU).
* `p008_probe/probe/build_probe.sh` + `s802_probe.cpp` — Arc µs-level FA dispatch-path
  probe (OFF ×2, ON1/ON2 mechanism arms, fail-closed arms; no model, no server).

## Expected ON-probe values (Arc `s802_probe`, self-sets `GGML_SYCL_FA_ONEDNN=0` + `GGML_SYCL_SPARSE_FA=1`)

The probe computes two graphs (both µs-level, doubling as JIT warmup), so an ON run
writes exactly two census rows:

| row | graph | expected FA columns |
|-----|-------|--------------------|
| seq1 | TILE (Q f32[128,1], K/V f16[128,300], mask 42-finite, 2 FA ops, n_sel=2051) | `fa_branch=9`, `fa_sparse=0`, `fa_q_rows=1`, `fa_n_kv=fa_n_kv_eff=300`, `fa_sel_cap=2051`, `fa_anom=0`; both ops share one digest (equal tensor tuples) |
| seq2 | sparse decode (Q f32[256,1], K q8_0[256,6000], V q4_0, mask 2051-finite, n_sel=2051 → `n_kv_g=PAD(2051+margin256,256)=2560`, ratio 5120≤6000 → gather → DPAS-**Xe2** on Arc) | `fa_branch=1` (2 on sg8 archs), `fa_sparse=1`, `fa_q_rows=1`, `fa_n_kv=6000`, `fa_n_kv_eff=2560`, `fa_sel_cap=2051`, `fa_anom=0`; digest differs from seq1 (quantized K/V) |

Gate reasoning (from `ggml_sycl_get_best_fattn_kernel`): seq1 — Q rows 1 < 32 ⇒ MKL out,
K f16 ⇒ DPAS out, n_kv 300 ∤ 256 ⇒ VEC out ⇒ TILE. seq2 re-entry — Q rows 1 ⇒ MKL out;
K q8_0/V q4_0 + Xe2 arch ⇒ DPAS; the mark makes it `1/2/3`. `probe=2` additionally:
seq1 `fa_mask_rows=2, fa_mask_finite=84, fa_mask_nonzero_finite=0`; seq2
`fa_mask_rows=1, fa_mask_finite=2051, fa_mask_nonzero_finite=0`.

**Never merge. Never deploy. Owner decides deletion; keep until packet-008 closes.**
