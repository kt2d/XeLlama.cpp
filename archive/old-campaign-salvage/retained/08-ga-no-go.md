# G-A dedicated-runtime NO-GO — confirmed record (whole file)

Source: `.workflow_doc/30_implement/G-A-no-go-confirmed-record.md`, verbatim.

# G-A = NO-GO — Confirmed Record

Author: Plan Agent — Fallback-B planning phase (launch record #1).
Date: 2026-12-05.
Class: CONFIRMED RECORD (derived, pointer-anchored). This document confirms
and freezes the reading of the G-A verdict per brief §1.2 and §2.1; it adds
no measurement and modifies no classification. Original verdict face:
`.workflow_doc/archive/sycl_runtime_campaign_2026-12/30_implement/TASK-IMP-005-ga-report.md`
(§1 grid; §5 CLOSE RECORD — owner decision 2026-12-05). Companion:
`TASK-IMP-005-final-stop-record.md`, `TASK-IMP-005-unfinished-items.md`.

## 1. Verdict

**G-A = NO-GO — FINAL.** Pre-registered as D-005-1 (no relaxation after
seeing data; failure protocol = one bounded re-attempt round, then
STOP→fallback-B). Direction locked 2026-12-04T20:2xZ (bisect landing);
finalized by owner disposition ③ CLOSE / NO-GO, 2026-12-05.

Threshold face (unchanged, restated for the record):
- pp131K / pp262K / tg@131K / tg@262K ≥ baseline binary −3 % at the
  llama-bench @ab7 anchors (pp131072 380.448 / pp262144 258.974 / tg@131K
  5.162 / tg@262K 3.004 t/s).
- Dual load @262K ≤ 60 s. Peak VRAM per device vs planner prediction ±5 %.
- Per-token cross-device bytes = 0.

**No G-A threshold has been changed. No historical measurement has been
replaced. CO-RUN-polluted values are not treated as clean. Unfinished items
are not guessed into PASS/FAIL** (brief §1.2; owner ③).

## 2. Final grid (archived face, verbatim classifications)

| Cell | Gate | Ours | Face classification | Verdict |
|---|---|---|---|---|
| pp @131K | ≥ 369.0 (380.448 −3 %) | 36.524 t/s (rep-A 3588.627 s, rep-B 3588.631 s — 0.0001 % repro) | clean, 2-rep reproducible | **FAIL ×10.1** |
| pp @262K | ≥ 251.2 (258.974 −3 %) | 19.826 t/s (262144 tok / 13222.129 s; dev2device=0) | **CO-RUN lower bound** — polluted, not a clean measurement; rep-B terminal on executor window-sizing error (disclosed) | **FAIL ×12.7 (lower bound)** |
| tg @131K | ≥ 5.007 (5.162 −3 %) | 0.2350 t/s (cell 22:43:13→23:52:56 UTC, rc=0, dev2device=0) | **post-close state-only harvest** (already-available at close; NOT a newly authorized clean window — owner ②); standing mtime caveat applies; advisory settle-parser bug fired, cell ran, disclosed | **FAIL ×21.3** |
| tg @262K | ≥ 2.914 (3.004 −3 %) | value not reached (window-timeout mid-prefill 21:50 UTC; load face clean 65.96 s) | **bounded FAIL** via components argument: clean short-ctx decode upper bound 1.379 t/s < 2.914 floor even at ctx 0 — retry cannot cross the floor | **FAIL-bounded ≥2.1×** |
| dual load @262K | ≤ 60 s | 66.40 / 66.53 / 66.46 s (×3 repro) + clean 4th sample 65.69 s (post-close harvest) | clean values, consistently over gate | **FAIL (+10.7 %)** |
| cross-device bytes/token | = 0 | 0 on every COUNTERS line (incl. 131K pp: 557.5 GB declared-combine host staging reported separately; 262K adds 1.115 TB combine, still 0 cross-device) | clean | **PASS** |
| peak VRAM vs planner ±5 % | pred B60 17.5424 / A770 7.1030 GiB @262K | B60 19.5992 GiB / A770 7.9533 GiB | **post-close state-only harvest**, clean-load face; 5 s sampling caught residency in ONE sample ⇒ true peak ≥ recorded ⇒ exceedance is a lower bound (FAIL direction robust); sysman device-level counters include driver/context overhead unmodeled by the planner = calibration datum for Fallback-B, NOT grounds to move ±5 % | **FAIL (+11.7 % / +12.0 %)** |

tg131K face note (brief §2.1 honored): the earlier **1.379 t/s clean
short-ctx decode figure is an upper-bound input to the tg bounded-FAIL
arguments — a provisional/derived value, not a G-A cell measurement**; it
must never be confused with the tg@131K cell face (0.2350 t/s, harvested)
nor with the tg@262K bounded face.

## 3. Correctness faces that bear on G-A (as recorded, unhidden)

1. **512-row cliff — UNRESOLVED** (culprit class = batched per-row compute
   when one ubatch exceeds 512 rows; three-way bisect at t1024: default
   0.838689 | ubatch-512 0.999878 | chain 0.997403; carry/rope/per-token/
   SoftmaxChunkK exonerated; exact region = owner-gated fix round,
   REJECTED by owner ①). Fix NOT attempted; workaround not accepted as
   perf solution; **carried as an unresolved class-D asset into
   Fallback-B**, NOT auto-resolved by the migration.
2. **Anchor-token mode defect** — ratified at the G-A face: our 271 is the
   exact-semantics token; anchor 40151 is FA-q8_0/q5_1-KV-mode-specific;
   gates UNRELAXED.
3. **REFUSE→exit-2 loader reclassification** (r21 threading fix, validated;
   success path bit-identical).
4. **Single-token floor-bound context** (≈0.992 face below the oracle's own
   family floor 0.9964): REPORT-ONLY per owner clarification. Stands.
5. **L3 as-written FAIL on identity targets**, envelope-bounded (oracle
   modes first-diff among themselves at steps 0–5; our divergences coincide
   with the modes' own disagreement set).

## 4. What may and may not be concluded (brief §2.2)

May: the dedicated runtime's E2E performance fell far short of G-A; host
orchestration is the observed important bottleneck candidate; the runtime's
performance shape vs context (136→36.5→~20 t/s) is design data.

May NOT (prohibited): any claim that "C glue = 10× ggml overhead was
measured"; that the pp delta is a measured multiplier of host-orchestration
overhead; that "ggml migration provably restores performance".

## 5. Disposition trail

- ga-report §4: G-A NO-GO ⇒ packet-mandated fallback-B drafted (executor
  draft = input, not binding).
- Owner 2026-12-05 ①②③: fix round REJECTED; clean window NOT AUTHORIZED;
  CLOSE / NO-GO.
- Owner ④: FALLBACK-B PLANNING (this phase; authority
  `.workflow_doc/fallback-b_prompt.md`).
- Fallback-B will get **its own independent evaluation criteria and task
  packets**; the G-A thresholds above are NOT adjusted to fit Fallback-B
  results (brief §4.4).
