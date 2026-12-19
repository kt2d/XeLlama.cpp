# S8-04 — GPU window W2: p008-probe firing + read-width at 108k (real Arc)

Executed 2026-12-19 11:26–12:18 UTC on Arc (opencode@192.168.0.31, packet-008-only SSH grant).
Bin identity re-verified per launch (4/4 arms + phase0 pre/post): p008-probe build 12989 @
`9d4a7a986` (MEASUREMENT ONLY, NEVER MERGE); libllama.so.1.1.0 `f92408eef76f9441…c8910ff1`,
libggml-sycl `b3661657…6174d6cb`, llama-server `6880b78f…e402260`. Patch vs p007-census2@`54dfcb425`:
**+1065/−2** (CR carry C6; build warnings 15,804 quoted at S8-02 acceptance). Production llama-server
never started; guards inactive/pgrep-0/fuser-empty before AND after (phase0 pre/post, fail=0 both).
NEO JIT cache 398 files / 731,680 kB invariant across ALL arms × before/after + phase0 — **JIT-0**
(acceptance 9: zero new kernel first-sightings; D1 host-only holds on real hardware).

## Arms (order fixed; env8 recorded per run per C5; one server process + one TSV per arm)

| arm | variant | probe | census | FA-DISP | rc | wall s | content sha vs S7-03 base |
|---|---|---|---|---|---|---|---|
| w2_k108_warm_off   | dflash | OFF | ON | – | 0 | 1009.1 | `a2433232ff18…f3df72` **MATCH** (108k, npred 32) |
| w2_k108_verify_on  | dflash | 1   | ON | – | 0 | 1009.3 | `a2433232ff18…f3df72` **MATCH** |
| w2_k108_decode_on  | nospec | 1   | ON | **1** | 0 | 981.1  | `a2433232ff18…f3df72` **MATCH** |
| w2_short_censoff   | dflash | OFF | OFF | – | 0 | 8.3    | `ae691a6e9137…f5cc1630` **MATCH** (short, npred 64) |

Design arbitration (deviation recorded in TASK report): the warm run was made census-ON + probe-OFF
so ONE arm serves as (a) 108k warm-up, (b) OFF-probe column-structure control (53 cols, zero P008
banner), (c) C2 base reproduction at 108k, (d) probe-L1 perturbation denominator vs `w2_k108_verify_on`
(census ON both → the ratio isolates ONLY the probe columns). Kept the window inside the 40–65 min
estimate. Draft acceptance reproduces the S7 lineage exactly: 0.66667 (20/30, meanlen 3.00) on both
108k dflash arms; short 0.77193 (44/57, 3.32) = S7-02 lineage value.

Fixture: `s701-108k.txt` sha256 `a2324a90…ebcd02` (109,158 tok) — verified before every 108k arm.

## Headline results

- **C1/C4**: desk recount (independent of the in-run gate; byte-identical gate logic) = in-run gate,
  cross **MATCH**, all zero: branch=-1 = 0, FA-row anom≠0 = 0, non-FA anom∉{0,16} = 0,
  sparse&branch{7,8,9} = 0, mask cols all zero on measured arms (C4).
- **Firing signature @108k** (rnd production rows, n_fa==1): decode B60 = branch **1** (sparse gather
  → DPAS-Xe2), A770 = branch **2** (gather → sg8); 495 rows/dev, q=1, `eff=2560 < n_kv=109,312`,
  `sel_cap=2051` EXACT (C1 canon holds at 108k), anom=0. verify B60 = branch **4** (Xe2 dense,
  eff==n full n_kv), A770 = branch **9** (TILE) ×176. prefill = branch **6** (MKL dense) both devs.
  **MEASURED-CORRECTION-2 vs probe_spec §4**: dispatch keys on `q_rows` only, not pass type — the 1
  fully-rejected round (of 12) in the verify arm carries q==1 verify rows and fires the DECODE-side
  sparse path (branch 1/2, 16 rows/dev, canon-internal). W1 never saw it (no fully-rejected round).
  Also visible: prefill-tail remainder ubatch (109,158 = 53×2048+610+**4**) → q=4 dense row inside the
  decode round window (S8-03 tail-bucket class, hypothesis-neutral).
- **Read widths**: decode 108k read-ratio **1/42.7** (2560/109,312; eff/n_kv=0.0234); selection
  density vs full ctx = 2051/109,312 = **1.88%**, within-gather density 2051/2560 = 0.801 (unchanged
  from 40k — gather window is constant-size). verify = full dense read (1/1.0).
- **Round/span/busy** (S7-02 defs): verify nR=12 (=32−20) both devs, span med 389.6/389.7 ms, busy
  21.1%/68.5%; decode nR=32 both devs, span med 98.9 ms, busy 46.4%/45.0%; cov_gap=0 all files
  (cov0=Y). **F wall/round reproduces S7-04 within ≤0.2%**: verify 31.91/213.78 ms (S7: 31.89/213.81),
  decode 13.07/20.05 ms (S7: 13.10/20.87) → probe-L1 is GPU-time-neutral at 108k.
- **Probe-L1 perturbation** (same-window census-ON OFF vs ON): wall ratio **1.0003** (W1 1.0006),
  tps ratio 1.0040. Census inflation r=1.207 (S7-03) remains the separate production-scaling canon.
- **[FA-DISP] cross-check** (C5 cap: 1 arm = decode_on): **2816 == 2816 MATCH**, kernel histogram
  DPAS 1040 / MKL 1728 / TILE 16 / VEC 32 equals the probe branch→kernel mapping EXACTLY.
- **Digests** (C3: in-bin use only): production FA carries TWO alternating digests
  (`1eb5c447…` / `496657d3…` B60-side family; `f6d39b26…` pairs with A770); drafter digest
  (`47886386…`) strictly separated from production. All four digest values are IDENTICAL to W1 —
  shape families stable across windows; verify and decode share the same production digest families.
- **Load / VRAM** (acceptance 8): load 14–16 s all arms (S7-03 range holds). Post-load L0
  `used=35.24 GB` decimal (dflash; = S7-03's 35.2 figure), nospec 32.80 GB. In-flight poller peak
  34.3 GiB / 39.8 GiB total (S7-03 peak 35.2 GiB); per-card min free B60 3.18 GiB / A770 2.29 GiB —
  headroom reproduced vs S7-03 (3.25/2.35). Context cost charged at load (S7-03 finding reconfirmed).
  Page cache ~25.3 GB resident, +8 kB/arm drift (S7-03 "~24.4 GB 全走ヒット" behavior reproduced).
- **Operator timeline**: window span **51.6 min** (estimate 40–65 ✓); longest silence **1009.4 s
  ≈ 16.8 min** (planned ~17 ✓; S7-03 was 16.9). Census-row epoch max gap during silence = 2.54 s →
  instrument alive while operator blind. Harness caps (hard 2400 s / stall 600 s / reqto 1500 s)
  never fired: zero HARNESS-CAP events.
- **OFF probes**: warm arm probe-OFF census TSV is 53-col with ZERO `[P008_FA_PROBE]` banner lines;
  short arm with census OFF + probe unset produced ZERO new files in the census dir and zero banner
  lines (S7-02 C-4 form reproduced at W2).
- **assert/UR scan**: 0 on all four server logs.

Analyzer: `analysis/s804_analyze.py` (reproduce: `python3 analysis/s804_analyze.py . >
analysis/analysis-out.txt 2>&1` from this directory; rc=0, FAIL count 0). Every count recounted from
raw TSV/request files (standing lesson). Pre-window smoke test of the analyzer on a synthetic
real-schema tree: `analysis/synthetic_mk.py` + `analysis/synthetic-smoke-out.txt` (rc=0).
`analysis/synthetic_mk.py` remains the reference for analyzer-logic validation without hardware.

Layout: `arc_evidence/census/*.tsv` (raw 53/64-col census; sha256 in `arc_evidence/sha256_manifest.txt`,
7/7 verified equal to Arc copies), `arc_evidence/runs/<arm>/` (conditions/env8 actuals, requests.jsonl,
census_on_evidence / c1_gate / greedy_sha_evidence / jit_before|after / vram_poll.tsv / vram_postload /
monitor / assert_scan / fa_disp_evidence(decode) / server.log.gz; raw server.log left on Arc to halve
bundle size — gz is bit-exact input), `arc_evidence/timeline.txt`, phase0 pre/post logs.
No credentials in bundle (scan reviewed: only LLM `*_tokens` field names matched). No push.
