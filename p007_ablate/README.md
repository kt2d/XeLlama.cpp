# p007_ablate — packet-007 S7-05 op-class ablation mask (MEASUREMENT ONLY)

**MEASUREMENT ONLY — NEVER MERGE — NEVER DEPLOY.** Branch `p007-ablate` (base `p007-census2`@
`54dfcb425`, which already contains the census v2 instrument). Retained for evidence; deletion
owner-only. Not pushed (push is owner-only and currently credential-blocked, map §owner-wait).

## What it is (10_plan.md v1 §D5 + §D4; owner ruling 2026-12-18)

`ggml/src/ggml-sycl/p007_ablate.hpp` adds an env-gated mask that **skips the entire dispatch
iteration** (kernel launch + fusion-matcher probes) of graph nodes whose census class is selected:

```
P007_ABLATE=<class csv>     # e.g. P007_ABLATE=fa   or   P007_ABLATE=copy,small
```

Skipping a dispatch iteration means the node's dst stays **stale**: the model output is
**invalid by design**. The instrument exists solely to measure the optimistic ceiling of a
component class as the difference of round spans on matched baselines (plan §D4), in the S7-06/S7-07
measurement windows. Never run production shapes with the mask set.

The "5 masks" of the dispatch note are the five maskable classes of this single env var
(plan §D5 defines one env, `<class csv>`):

| K-id | token (= census class name) | census class | ops (single source of truth: `p007_census2_classify.hpp`) | desk U_prod_max (S7-04) |
|---|---|---|---|---|
| K2 | `fa`       | `CLS_FA` (5)        | FLASH_ATTN_EXT | 65.1% keep |
| K3 | `idx_topk` | `CLS_IDX_TOPK` (6)  | LIGHTNING_INDEXER, TOP_K, TOP_K_MASK | 65.1% keep |
| K4 | `gdn_conv` | `CLS_GDN_CONV` (7)  | GATED_DELTA_NET, SSM_CONV | 18.9% keep |
| K5 | `copy`     | `CLS_COPY` (8)      | CPY, GET_ROWS, CONT, CONCAT | 81.6% keep (co-slice screen) |
| K6 | `small`    | `CLS_SMALL` (9)     | the norm/elementwise list (RMS_NORM, ADD, MUL, UNARY, SOFT_MAX, L2_NORM, … same membership as the census `n_small` column) | 82.2% keep (co-slice screen) |

**K1 `lm_head` is EXCLUDED and has NO mask** (S7-04 desk band U_prod_max 2.8% ≪ the 5% gate;
the drafter-side output projection stays on the non-ablation drafter dish). The token `lm_head`
is a hard config error with an explicit exclusion message — the instrument mechanically refuses
a K1 blind measurement (owner ruling: "do NOT blind-measure K1..K6").

## Activation semantics

* parsed **once** (magic static, first use of `p007_ablate::get()`);
* **unset / empty → completely inactive**: `skip_class()` is a single bool load; no banner, no
  file, no TSV movement, nothing is skipped (OFF probe = acceptance ①);
* **parse error → fail-closed**: ERROR banner on stderr, ablation stays DISABLED (never
  half-skip); unknown tokens are errors; ASCII blanks around tokens are ignored; duplicate
  tokens collapse; matching is case-insensitive;
* valid → one-time banner `[P007_ABLATE] MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY:
  ablation ON mask=...` (startup proof for run logs) and per-row TSV reporting (below).

## Census TSV: 53 → 59 columns (appended at the end only)

The 53 census-v2 columns keep order and semantics byte-for-byte (the v2 header/row prefix is
unchanged); six columns are appended after `row_kind`:

| column | meaning |
|---|---|
| `abl_mask` | bitmask of the active classes (bit i = census class i; `fa`=32, `idx_topk`=64, `gdn_conv`=128, `copy`=256, `small`=512). 0 when inactive |
| `abl_skip_fa`, `abl_skip_idx_topk`, `abl_skip_gdn_conv`, `abl_skip_copy`, `abl_skip_small` | number of nodes of that class whose dispatch iteration was skipped during this call |

Firing signature for S7-06/S7-07 (deviation from the plan's literal "target class column = 0",
declared in TASK-S7-05.md): the `n_*` class columns are the **as-built prepass** counts (graph
structure is unchanged by dispatch-level skips, and the Σclass = n_computed / `cov_gap` = 0
invariants of census v2 are kept sacred). The honest signature is therefore:

```
abl_mask == expected bits            (arm identity, per row)
abl_skip_<cls>  > 0                  for the ablated class (skips really happened)
n_*, wb_*, host_us_*, cov_gap        unchanged vs the matched baseline rows (graph unchanged)
```

## Measurement semantics (disclosed)

* Skipping a class removes only nodes that reach the dispatch-loop head position. Nodes of an
  ablated class that a fusion anchored on a non-ablated head would consume (e.g. the GDN
  fused-cache copies under a GATED_DELTA_NET head, or the conv-window CONT/CPY set under a
  CONCAT head) are never heads and cannot be skipped; conversely, ablating a fusion head
  (e.g. K4 `gdn_conv`) un-fuses its tail nodes, which then dispatch normally unless their own
  class is masked too. Both effects make the measured span difference a conservative side-read
  of the isolated class cost; the per-arm `abl_skip_*` counters plus the S7-04 slice map
  document what each arm actually skipped.
* Multi-device split graphs: the mask applies on every device's dispatch (same classes).
* `host_us_<cls>` of a skipped class tends to 0 for classes that are never fusion inputs
  (`fa`, `idx_topk`); for `copy`/`small` residual host time remains from fused partner heads
  (same disclosure as census v2 host_us).
* Server crash on an ablated arm is anticipated for some classes (plan R3): declare the class
  "ablation not possible — fall back to desk estimate", never hack around it.

## Offline verification (no GPU)

* `bash build_test.sh [BUILD_DIR] [out]` → compiles `test_ablate.cpp` (header-only parser; the
  build dir is only used to locate headers/lib paths like the S7-01 classifier test) and runs
  the parse-table + child-process state tests (unset / valid / invalid / `lm_head` rejection).
* `probe/s705_probe.cpp` + `probe/build_probe.sh`: runs ONE minimal ggml graph (f32 ADD, class
  `small`) on the first SYCL device — µs-level device work, no model, no server — to exercise
  the real `ggml_backend_sycl_graph_compute_impl()` dispatch path (OFF probe + firing-signature
  mechanism sanity before the S7-06 window).

## Files

* `ggml/src/ggml-sycl/p007_ablate.hpp` — the instrument (new file).
* `ggml/src/ggml-sycl/ggml-sycl.cpp` — include, `abl_skip[]` in the census run struct,
  `p006_census::abl_skipped()` helper, the dispatch guard (the single skip site), TSV tail
  (−3/+44: the three rewritten lines are the header literal / row format / row args tail trio,
  same declared pattern as census v2's deviation ①).
* `p007_ablate/README.md` (this file), `p007_ablate/test_ablate.cpp`, `p007_ablate/build_test.sh`,
  `p007_ablate/probe/` — tooling, all measurement-only.
