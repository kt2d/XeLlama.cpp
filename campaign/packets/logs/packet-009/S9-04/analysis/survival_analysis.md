# S9-04 — `get_sub_batch` survival analysis (acceptance ③) + p007-ablate death mapping

Date: 2026-12-20 / Implement (TASK-S9-04). Sources: `p008-fa-meas` branch (read-only),
`p007-ablate` branch (skip-site forensics). All citations are `branch:path:line`.

## 1. The abort site (where p007-ablate W4 died)

`common/common.cpp:2290-2348` (fork-local rewrite; header decl `common/common.h:1142`):

* `common_batch::get_sub_batch(off, n)` rebuilds a `llama_batch_ext` per call and
  `GGML_ABORT`s when a token/embd add fails:
  `GGML_ABORT("... failed to add token %d at index %d (error %d, n = %d)")` (line ~2307).
* The W4 death record (S7-05 raw evidence, carried in result-007): token
  `t.id = -2147483648` (INT32_MIN) + `error -2` → the abort fired on a **garbage token
  value arriving in the host-side `tokens[]` list**, not on a capacity failure per se.
* The same function also carries the DFlash state machinery: `t.state.data`,
  `t.state_row` (`set_embd_state`, `set_embd_state_row` at common.cpp:2256-2270) —
  the drafter feeds device-produced per-token state rows into subsequent batches.
* Call frequency: `get()` == `get_sub_batch(0, size())` (common.h:1139) is invoked on
  **every `llama_decode` chunk of every request** → any garbage introduced anywhere in
  the draft/verify loop lands here. The abort is the *reporting* site, not the origin.

## 2. What p007-ablate actually skipped (forensics on `p007-ablate`)

* Skip site: `ggml/src/ggml-sycl/ggml-sycl.cpp:7133-7136` (`p007_ablate::skip_class`)
  in the dispatch loop head, **before** the launch timer and **all** fusion matchers.
* Class source: `p007_census2::class_of()` — `CLS_COPY` op set is
  `{CPY, GET_ROWS, CONT, CONCAT}` (`p007_census2_classify.hpp:34/81`).
* W4 mask = the whole COPY class → it skipped **CONCAT and GET_ROWS too**, from the
  very first dispatch (warmup graphs at load time included — no request-boundary gate).
* `SET_ROWS` was NOT in CLS_COPY (CLS_OTHER residual) → the death did not require
  skipping SET_ROWS.

## 3. Candidate death mechanisms (honest status)

| # | mechanism | status |
|---|---|---|
| M1 | load-time warmup skips corrupt the recurrent-cache init copies → first DFlash state gather yields INT32_MIN token | **plausible, unproven**; directly excluded by the B1 request-boundary gate (§4) |
| M2 | a skipped graph copy feeding an int32 index buffer (e.g. `cpy_k` idx upload in the idx-memory path) → downstream `SET_ROWS`/`GET_ROWS` OOB | plausible; `SET_ROWS` bounds-asserts, would abort — but observed abort is the host-side batch abort, so not confirmed |
| M3 | skipped D2H token readback | **excluded at source**: the dispatch loop asserts every node's buffer is a SYCL buffer (`ggml-sycl.cpp:7226` region); host readback happens via `ggml_backend_tensor_get`, never as a graph op |

None of M1/M2 is pinned to a single op at source level → **no source proof of skip
survival exists for any copy class beyond the ones with independent survival evidence**.

## 4. Consequences implemented in `p009_probe.hpp`

1. **B1 request-boundary gate** (F-03 resolution): no skip before the first census row
   containing an `{LIGHTNING_INDEXER, TOP_K, TOP_K_MASK}` node. This alone kills M1:
   load-time and first-token dispatches are structurally unskippable. (The p007 W4 arm
   had no such gate — the single biggest difference to this instrument.)
2. **GET_ROWS never skipped** (M2 is a get_rows/idx propagation path by the p007 death
   shape; without proof → no skip). GET_ROWS stays *sub-labeled* so the desk can size
   the K5-B opportunity without executing it.
3. **SET_ROWS never skipped** (not in any pattern; data-flow: its outputs are read by
   `TOP_K_MASK`/attention every request — `llama-graph.cpp:2896/3651/4671`).
4. **CONCAT never skipped**.
5. Skip level 1 = P1 only (GDN snapshot copies): survival evidence is independent of
   p007 — (a) production `gdn_cache` fusion removes exactly this copy when its pattern
   matches (shipped path), (b) p006-patch removed the GDN replay cpy at build sites and
   requests survived (result-006 §census work). Stale slots ⇒ garbage values, valid
   buffers, no OOB.
6. Skip level 2 = P1+P2+P3 (single-row CPY / single-row CONT): **survival unproven**
   (p007 died with a superset; subset untested). Labeled aggressive; S9-03C Q3 trial
   budget (≤2 trials, death ⇒ report, retry ⇒ W4) applies.
7. Launch-floor arithmetic for K5-A/K5-B ceilings comes from the sub-label stream ×
   microbench floor — **not** from executing risky skips.

## 5. Verdict for the plan's K-candidates

* **K5-A** (single-row copy skip): implementable only as skip level 2 (measurement
  arm, trial-budgeted); the safe ceiling number comes from sub-labels + microbench.
* **K5-B** (get_rows self-update skip): **not implemented** — no safe position found
  at source level (M2 unresolvable without a lifetime proof for idx buffers). The
  deliverable per design memo is the analysis + data to price the opportunity; met.
* **K3** (idx/top-k): never skipped anyway (op set excluded); measured via sub-labels
  and the W1 microbench (shape table: `shape_table.md`).
