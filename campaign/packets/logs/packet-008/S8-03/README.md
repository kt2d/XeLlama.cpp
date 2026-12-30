# S8-03 — GPU window W1: p008-probe on real Arc hardware (short/40k × verify/decode)

Executed 2026-12-19 09:15–09:59 UTC on Arc (opencode@192.168.0.31, packet-008-only SSH grant).
Bin identity re-verified per launch: p008-probe build 12989 @ `9d4a7a986` (MEASUREMENT ONLY,
NEVER MERGE); libllama.so.1.1.0 `f92408eef76f9441…c8910ff1`, libggml-sycl `b3661657…6174d6cb`,
llama-server `6880b78f…e402260`. Patch vs p007-census2@`54dfcb425`: **12 files, +1065/−2**
(verified via `git diff --shortstat 54dfcb425..9d4a7a986`; CR carry C6). Build warnings 15,804
(S8-02 acceptance quote). Production llama-server never started; guards inactive/pgrep-0/fuser-empty
before AND after the window (phase0 pre/post, fail=0 both; JIT cache 398 files / 731,680 kB
invariant — D1 host-only holds).

## Arms (order fixed; env8 exactly per S7-02 lineage + C5 recorded per run)

| arm | variant | probe | census | FA-DISP | request rc | wall s | content sha vs S7-lineage base |
|---|---|---|---|---|---|---|---|
| w1_short_verify_on  | dflash | 1 | ON | – | 0 | 10.9 | `ae691a6e9137…f5cc1630` **MATCH** (npred 64) |
| w1_short_decode_on  | nospec | 1 | ON | – | 0 | 12.4 | same base **MATCH** |
| w1_k40_verify_on    | dflash | 1 | ON | – | 0 | 302 | `d17ff43c0e7d…3af5b8` **MATCH** (npred 32) |
| w1_k40_decode_on    | nospec | 1 | ON | **1** | 0 | 291 | **MATCH** |
| w1_k40_base_off     | nospec no-draft | OFF | ON | – | 0 | 302 | **MATCH**; 53-col TSV, 0 probe banner |
| w1_short_censoff    | dflash | OFF | OFF | – | 0 | ~9 | **MATCH**; census dir new_files=[] |
| w1_short_verify_l2  | dflash | 2 | ON | – | 0 | ~9 | verification-only (mask structure; NOT a measurement arm) |

Greedy seed 1234 everywhere; `-lv 4` declared deviation (same as S7-02 accepted runs).

## Headline findings (all FAIL=0 in analysis/analysis-out.txt; every count recounted from raw TSV)

1. **C1/C4 firing signature**: all four measured cells MATCH the probe_spec §4 matrix
   (after the three recorded hypothesis corrections below). Zero `fa_branch=-1`, zero
   FA-row `fa_anom≠0`, zero `fa_sparse=1∧branch∈{7,8,9}`, zero mask-cols on measured arms.
   40k decode canon signature EXACT: `branch∈{1,2} ∧ sparse=1 ∧ eff=2560 < n_kv=40192 ∧
   sel_cap=2051 ∧ anom=0` (B60→Xe2=1, A770→sg8=2; 495 rows/dev in production rounds).
2. **Measured branch map (per device)**: short decode B60→Xe2(4), A770→sg8(5) at q=1;
   short verify B60→Xe2(4), A770→TILE(9); 40k verify B60→Xe2(4), A770→TILE(9)/VEC(8@q=2);
   drafter FA (verify arms) deviates to TILE(9), digest `47886386…` disjoint from production,
   dev0 only (LLAMA_DFLASH_DEV=0).
3. **Probe perturbation (same window, k40 verify, census ON both)**: probe-L1 ON 302.3 s vs
   OFF 302.1 s → wall ratio **1.0006**; F-wall per round reproduces S7-02 refs within
   ≤0.06 ms/dev on all 8 device-cells (probe level 1 ≈ zero-cost, host-only; census inflation
   canon r=1.256/1.343/1.552 stays in force separately).
4. **Read-width numerators (for S8-05)**: 40k decode read-ratio **1/15.7** (eff 2560 vs
   n_kv 40192), within-gather selection density 0.801, sel_cap/n_kv=0.051. All other cells 1/1
   (full read). Production rounds busy% : short verify 37/45, short decode 49/40,
   k40 verify 27/58, k40 decode 48/43 (B60/A770) — F share of round-span 4.4–35.7%.
5. **[FA-DISP] cross-check (C5, one arm = k40_decode)**: 1728 FA-DISP lines == 1728 probe
   FA rows; kernel histogram DPAS 1040 = branches {1,2,4}, MKL 640 = {6}, VEC 32 = {8},
   TILE 16 = {9} — exact MATCH (analyzer section 13). Independent of the probe.
6. **OFF probes**: k40_base_off 53-col census + 0 probe banners + content-sha MATCH;
   short_censoff zero files + MATCH (acceptance ⑤ and C2 field-guarantee satisfied at
   production shape on real hardware).
7. **Timeline (acceptance ⑦, honest declaration)**: operator window span 36.8 min; longest
   REAL GPU silence **302.3 s** (k40 verify request send→done; census-ON 40k prefill — same
   driver as S7-02's 302.3 s). The 1116 s top gap is the documented C1-gate stop/re-arbitration
   interval between two batch phases (no GPU held; guards verified idle). Instrument liveness
   during silence: max census-row epoch gap ≤ 2.34 s on every measured arm.
8. **L2 mask structure (production mask, short)**: rows 1/finite 1/nonzero_finite 0 sampled —
   matches S8-02 ON2 finding (mask all-finite, selection not encoded in mask). 40k L2 deferred
   by design (C4: level-2 = verification short runs only).

## Recorded deviations / corrections (see also .workflow_doc/30_implement/TASK-S8-03.md)

- **C1 `fa_anom≠0` scoping (ruling, reported to Row)**: probe sets bit4 on every non-FA row
  under decode/verify labels BY DESIGN (CR S8-02 §2 finding-3 approval, unit test
  "agg: bit4 verify without FA calls"). A literal all-rows reading makes any census-ON run
  self-stop; C1 is therefore read on FA rows (`fa_q_rows≠-1`); non-FA rows must be in {0,16}
  (enforced as FATAL). Non-FA bit4 sentinel counts (verify_on/decode_on/k40_verify/k40_decode/l2):
  4842/8580/4858/4420/1226.
- **Hypothesis-table corrections (for S8-05)**: (a) short-decode rounds include the
  prefill-tail ubatch row (q=4) because the decode GDN selector (replay==0) also matches
  prefill rows — production decode rows are defined q==1; (b) A770 fires TILE(9)/VEC(8) in
  verify (probe_spec pre-wrote only 4-or-8/9 without device split); (c) sel_cap is NOT
  uniformly 2051 — C1 canon (2051 @40k decode) holds exactly; short-ctx rows carry
  771/1027 (n_sel not row-determined by n_kv).
- **Production FA carries TWO alternating shape digests per device** (`1eb5c447…`/
  `496657d3…` B60, `1eb5c447…`/`f6d39b26…` A770), contrary to probe_spec col-60 note
  "本番期待値は 1 組". Both families share branch behavior in every observed cell; C1/C3
  unaffected (digests used in-bin only). Finding handed to S8-05.
- **conditions.txt ACTUAL-env misreport**: s803_run.sh v1 wrote conditions before exporting
  the three probe env vars → lines said `unset` on ON arms. Each conditions.txt carries a
  `CORRECTION` block with true values corroborated by firing evidence; script fixed for reuse.
- **In-run gate caught a real anomaly on attempt 1 and stopped the batch** (rc=41,
  by design): the stop was the mis-scoped C1 reading above; evidence preserved at
  arc_evidence/attempt1-monitor-bug/ + batch_w1.out (also preserves the monitor
  unbound-variable bug fix, and the orphaned-server kill; launch form reverted to the
  S7-02 direct pattern so SRV_PID is the server process).
- Analyzer reference constants verified byte-exact against packet-007/S7-04
  decomposition.txt; round windows/selectors/typ() ported verbatim from s704_decomposition.py.

## Layout

- `scripts/` — Arc-side drivers (authoritative copies; Arc has synced copies incl. fixes)
- `analysis/s803_analyze.py` — desk analyzer (run: `python3 analysis/s803_analyze.py .`);
  smoke-harness negative tests: gate STOPs on branch=-1/FA-row anom/non-{0,16} nonFA
  anom/sparse&789/53-col/measured-mask, PASSes bit4-sentinel
- `analysis/analysis-out.txt` — full desk analysis (13 sections + appendix 6b matrix, FAIL=0)
- `arc_evidence/census/*.tsv` — raw census+probe TSVs (64-col; base_off is 53-col)
- `arc_evidence/runs/<arm>/` — conditions.txt (with CORRECTION), requests.jsonl, c1_gate.txt,
  assert_scan.txt (all `assert_or_UR=0`), monitor.txt, server.log(.gz), arm-specific evidence
  (fa_disp_evidence.txt, l2_mask_evidence.txt, base_reproduce.txt, census_off_probe.txt,
  acceptance_lines.txt)
- `arc_evidence/timeline.txt`, `batch_w1.out` (attempt-1 abort), `batch_w1_cont.out`
- `arc_evidence/attempt1-monitor-bug/` — preserved attempt-1 partials

## SHA-256 manifest (key files)

```
bc9335b3da7d21fea44fbf3367e20eefe6192fff184504cca5fb54928e1379e5  arc_evidence/census/w1_k40_base_off.tsv
f39b5082661498ee44eab49851a2a4970f25c5a828d0ba14c981838bfafba4c3  arc_evidence/census/w1_k40_decode_on.tsv
de66589fbc5ef7c3004325eeeb037608adfcb3703fafc47eb6b774af9872546a  arc_evidence/census/w1_k40_verify_on.tsv
1a726fabcd0df57f7d2e83645bc633e4c9ccc1cb997a753693089511e9b77e71  arc_evidence/census/w1_short_decode_on.tsv
060b5c1d6efa96e5365fff052bf0aa8b540ae18ed5159c81f79cce2d775032ea  arc_evidence/census/w1_short_verify_l2.tsv
7af8c86d14b6883ac8e392f4afc7c11fa78f70f434ccf319f7814090ed404e05  arc_evidence/census/w1_short_verify_on.tsv
c7d3912e8b33baa7f579b8502bd6a53e692c7c8f32e3d952f0bb1ed21ef0a027  timeline.txt
86cc291a012cf38d8bd387181f9a2afd69b226b7dbd835f8c0e634ab2cdfdf51  analysis/analysis-out.txt
3e45faceaa180b875542f2acf6990ccadda81dbb21d18a8dd3ec48485d732354  batch_w1.out
1079e0a69dabf2993f2a695ee61eb305f5aa2d140dda8a83bcd19de6c2b221a9  batch_w1_cont.out
```
