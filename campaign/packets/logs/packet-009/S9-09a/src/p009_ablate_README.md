# p009_ablate — S9-09a class-ablation mask for the p009-probe lineage

**MEASUREMENT ONLY — NEVER MERGE — NEVER DEPLOY** (`[TAG_P009_ABLATE]`)

Branch `p009-ablate` = `p009-probe@2449a2a23` + this instrument (pure addition:
+62 lines in `ggml/src/ggml-sycl/ggml-sycl.cpp`, 8 anchored hunks, ZERO deletions,
plus new files). Purpose: re-mount the S7-05 ablation layer (p007-ablate semantics)
onto the p009 lineage so the W4/W5 ceiling windows (plan-009 §S9-09, W4 selection
fa@40k per S9-08 §4) run with census v2 + p008 probe columns + the B1 safety gate.
S9-02 premise finding: `P007_ABLATE` does NOT exist in this lineage (p007-ablate is
census2's sibling) — an arm exporting it would silently run un-ablated. The canonical
env here is **`P009_ABLATE`**; the inherited p009 tripwire still aborts on
`P007_ABLATE`/`P007_MEAS_MODE`.

## Env contract

| env | effect |
|---|---|
| `P009_ABLATE=fa` | mask FLASH_ATTN_EXT dispatches (kernel launch + fusion matcher probes skipped; dst stale — output invalid by design). Only `fa` is accepted; every other token aborts fail-CLOSED (rc=134) with its exclusion reason (idx_topk/copy: S7-06 R3; gdn_conv/small: desk-closed S9-08; lm_head: owner ruling). |
| `GGML_SYCL_GRAPH_CENSUS=<tsv>` | **required** while ablating (skip counters live in census columns; un-accounted ablation is refused). |
| `P009_SKIP=…` | **forbidden together** with `P009_ABLATE` (one skip mechanism per process). |
| `GGML_SYCL_FA_PROBE=1` | p008 probe columns; abl block sits BEFORE them (53+6+11=70). |
| `P009_CPY_SPLIT=<tsv>` | allowed co-mount (orthogonal observation stream). |

Startup order in `ggml_check_sycl()`: `p009_probe::startup_check()` (P007_* tripwire)
→ `p009_ablate::startup_check()`. Any config error → CONFIG ERROR banner + abort
BEFORE any model load, dispatch, or file creation.

## B1 safety gate (the p007-ablate gap this lineage closes)

Ablation arms only when a census row containing a `{LIGHTNING_INDEXER, TOP_K,
TOP_K_MASK}` node closes (`p009_ablate::note_boundary`, fired from the same hook as
the p009 skip gate). Model-load / warmup / checkpoint-replay graphs carry none of
those ops; the first real request's first token does (S9-04 desk audit). Before
arming, `skip_class()` returns −1 for every node → load-path graphs are structurally
unskippable. Arming is process-global and sticky (C5 scope inherited).

## Census schema

OFF: rows byte-identical to p009-probe (53 / 64 with probe). ON: six columns between
`row_kind` and the probe block: `abl_mask` (fa→32, the S7-06 firing signature),
`abl_skip_fa|idx_topk|gdn_conv|copy|small` (dispatch-level counters). `n_*`, `wb_*`,
`cov_gap` keep prepass semantics (firing signature = mask matches, `abl_skip_fa>0`,
`cov_gap` unchanged). Read by column NAME (`s706_ceiling.py` is DictReader-based).

## Files

- `src/p009_ablate.hpp` → `ggml/src/ggml-sycl/` (header-only instrument)
- `scripts/apply_p009_ablate.py` → anchored fail-CLOSED patcher for `ggml-sycl.cpp`
  (against the committed p009-probe state; refuses double-apply; zero deletions)
- `test_p009_ablate.cpp` + `build_test.sh` — host unit suite (parser, B1 gate, class
  routing, 10× rc=134 fail-CLOSED scenarios)
- `probe/s909a_smoke.cpp` — device micro-smoke (FA → TOP_K(arms B1) → FA; census
  columns audit the arming + skip; µs-level work, production kernels)

## Evidence

`campaign/packets/logs/packet-009/S9-09a/` (phaseA build + phaseB unit/smoke arms;
bin sha256 table — `--version` is NOT discriminating on this lineage).

## W4 handoff notes

- Arms: env `P009_ABLATE=fa` + census ON (S7-06 signature `abl_mask=32`,
  `abl_skip_fa>0` in ≥1 row, else NO-FIRING per S7-06 C1 discipline).
- Base arms (instrument OFF: no `P009_ABLATE`) must emit the S7-lineage greedy sha
  (short `ae691a6e…`, 40k `d17ff43c…`) — byte-identical dispatch when off.
- C1 gate must NOT read `fa_q_rows=-1` on skipped rows as probe-coverage failure:
  skipped FA nodes never execute, so the p008 fa fields keep their −1 defaults.
