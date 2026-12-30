# TASK-B-005 / Gate B — evidence manifest (window W0 only; campaign stopped after W0)

Date: 2026-12-12 (UTC). Host: `ryzen-5600` (192.168.0.31), user `opencode`.
Authorized face: DESIGN r1 of `.workflow_doc/47_gpu_utilization_study.md` as
approved by owner act `43_` §9.16 (record #13). This packet contains **W0
(pre-flight probe + baseline capture)** only. Windows W1–W8 were **not
executed**: the approved per-window caps cannot contain the recorded
anchor+arm walls (§ Feasibility below); per the act this is a
STOP-and-report outcome, not a face adjustment. Full face: MEASUREMENT
section, `47_gpu_utilization_study.md` (dated 2026-12-12).

## Identity block (from `window_w0-preflight-20261212.log`)

| Face | Value |
|---|---|
| Host / kernel | ryzen-5600 / 7.3.0-15-generic |
| Driver | intel-opencl-icd `26.27.39122.14-1` (Level Zero UR `1.15.39122`) |
| Devices | B60 `8086:e211` @10:00.0 (23.8634 GiB idle-free), A770 `8086:56a0` @06:00.0 (15.8913 GiB idle-free) — both baselines exact-matched at W0 attest |
| Service | `llama-server.service` = `inactive` (pre and post) |
| Model | `/mnt/nvme/llama.cpp/models/MTP/Qwen3.8-27B-UD-Q4_K_XL.gguf` sha256 `3f227079003add2511437e5b1e94812e363385225bf6a9b47b0054a72bc8b01e` = recorded face (`00_project_state.md`) ✓ (anchor-JSON `model_size` 17,548,181,504 is the tensor-payload field, not the file size; sha match is the identity) |
| llama-bench (F1) | sha256 `e10ddfc12e8e…7b8f` — matches recorded face ✓ |
| libggml / libggml-sycl (F1) | `b122f6e3f42b…7df7` / `614d034b84b2…d883` — match recorded face ✓ |
| Instrument `b005_decode` | sha256 `8da8169cdadc…4bed` |
| Instrument `sysman_sampler` | sha256 `20edddd7c8a5…160e` |
| icpx | 2026.2.0 (2026.2.0.20261001) |
| Config face (pinset, UNSET knob envs) | `-ngl 99 -sm tensor -ts 7/3 -dev SYCL0/SYCL1 -fa on -ctk q8_0 -ctv q5_1 -b 4096 -ub 2048`; `ZES_ENABLE_SYSMAN=1 GGML_SYCL_GET_MEM_API=0` |
| Build presence (D-face check) | F1 knob-off build present; comparator series-home `/mnt/nvme/.task003/b003/xellama-patch/` present (patch + health.sh + README + xell_kvw.hpp). PRESENCE ONLY — nothing rebuilt. |

## W0 window record

- Declared `w0-preflight-20261212`, start 2026-12-12T06:24:40Z, end
  06:26:26Z, cap 2700 s, **actual 106 s**, `valid=1` (pre/post attestation
  clean: service inactive, foreign=none, idle baselines exact, device
  count 2, no drift).
- Determinism reference captured:
  `w0_tokens_ref_4096_64_seed20261212.txt` (depth 4096, n_gen 64, seed
  20261212) sha256 `0572e231…c346` (recorded in window log). **Face
  caveat:** harness ran `n_threads 4` (context default) vs recorded
  anchor face `n_threads 6` — see ledger §“instrument correction
  required”; reference is NOT window-usable until recaptured at face.

## Files

| File | Content |
|---|---|
| `window_w0-preflight-20261212.log` | W0 declaration, identity block, pre/post attestation, sequence + rc lines, valid=1 |
| `w0_sampler_probeA.csv` | sysman sampler idle probe, 20 s @10 ms |
| `w0_sampler_probeB.csv` | sampler @10 ms concurrent with harness smoke (420 s cap; engine rows = 0 — see finding) |
| `w0_harness_smoke.log` / `.timeline` | D2 harness smoke (depth 4096, 16 warmup + 32 measured, seed 42); `LOAD_MS 24659.1 / 7278.5` (cold/hot page cache), `FILL_MS 11648.6` (352 t/s @4K), `walls_med_ms 60.72`, `O_frac_mean 0.436 %` |
| `w0_harness_determinism.log` / `.timeline` | determinism-capture run (seed 20261212) |
| `w0_tokens_ref_4096_64_seed20261212.txt` | token reference stream |
| `w0.nohup.out` | driver stdout (`W0_DONE`) |
| `build.sh`, `b005_decode.cpp`, `sysman_sampler.cpp`, `w0.sh` | instruments + window driver as executed (out-of-tree scratch; no fork source touched) |
| `SHA256SUMS` | all of the above |

Host copy: `/mnt/nvme/llama.cpp/xellama/bench/results/task-b-005/`
(created; only new files there) + scratch `/tmp/opencode/task-b005/`.

## Key findings (detail in `47_` MEASUREMENT 2026-12-12)

1. **S3 engine telemetry UNAVAILABLE to this account**:
   `zesDeviceEnumEngineGroups` → `ZE_RESULT_ERROR_INSUFFICIENT_PERMISSIONS`
   (0x70010000), count=0, both devices, with and without render group;
   no sudo. DESIGN §5-1 fallback applies ⇒ even with feasible caps, H1
   outcomes cap at REJECTED-partial / UNRESOLVED; SUPPORTED unreachable.
2. **Sampler face established**: memory state @10 ms polls (delta
   10.02–10.07 ms), 0.57 % of one core — inside §5-3 budget.
3. **Campaign infeasible under approved caps** — recorded anchor-pair
   (pp131 + tg131, `-r 2`, §8.3 head AND tail) = 28.33 min/leg ⇒
   56.7 min/window overhead before any arm; minimum-fit vs caps:
   W1 ≥ 66 min (60), W2–W3 ≥ 66 (60), W4–W6 ≥ 88 (60), W7 ≥ 124 (90),
   W8 ≥ 76 (30); aggregate ≥ ≈ 10.7 h vs approved ≈ 8.25 h (and vs
   cap-sum 8.75 h). STOP per act after W0; owner decision requested.

### RESUMED campaign additions (executor #14, 2026-12-12T10:2xZ)

| File | What |
|---|---|
| `window_w0b-precondition-20261212.log` | **THE W0b window log**: attests, identity recheck, SUDO_PROBE DENIED (single stdin try, C-06 held), OPTION-1-ONLY determination, M-3 ref capture, close valid=1 (106 s) |
| `w0b_tokens_ref_4096_64_seed20261212_nt6.txt` | **Window-usable determinism reference @n_threads=6** (M-3 corrected; token-stream sha identical to the 4-thread face `0572e231…c346`; prior face stays labeled not-window-usable) |
| `w0b_ref.sha` | Reference SHA face for window determinism comparisons |
| `w0b_s3_user_retest.csv` | User-side engine-enum retest post-r6 (both GPUs rc=0x70010000 count=0 — INSUFFICIENT_PERMISSIONS persists) |
| `w0b_sampler_spotcheck.csv` | Sampler 10 ms spot-check (cpu 0.5616 %, poll_delta_max 19.3 ms) |
| `w0b_harness_det.timeline` | W0b determinism-recapture harness timeline |
| `w0b_harness_det.log` | Recapture run log (`CTX n_ctx=4224 n_threads=6 n_threads_batch=6`) |
| `window_w1-h1-131k-20261212.log` | **THE W1 window log**: attest/baseline/identity PASS + head anchors + cfg checks + §5-3 A/B legs → WINDOW_INVALID(sampler-overhead) close (1796 s < cap) + leaked-process disclosure + campaign STOP note |
| `window_w1-h1-131k-20261212.MISDECLARED.log` | 19-s misdeclared start closure (executor script defect; ZERO timed cells / zero GPU measurement; preserved append-only) |
| `w1-h1-131k-20261212_anchor_head_pp131.json` | Head anchor pp131 (avg 379.342; cfg-PASS; no tail pair exists — window closed before tail phase) |
| `w1-h1-131k-20261212_anchor_head_tg131.json` | Head anchor tg131 (avg 5.161487; cfg-PASS) |
| `w1-h1-131k-20261212_sampler.csv` | Sampler CSV — face CONTAMINATED (leaked poller interleaved; disclosed in window log) |
| `ab_off.timeline` / `ab_on10.timeline` / `ab_on50.timeline` | §5-3 A/B leg raw STEP outputs (off leg NOT sampler-free — confound disclosed) |
| `ab_off.rate` / `ab_on10.rate` / `ab_on50.rate` | A/B leg medians (60.64 / 60.51 / 60.49 ms) |
| `journal_w1-h1-131k-20261212.log` | W1 co-run journal (30 s cadence; all rows foreign=none) |
| `journal_campaign.txt` | Executor polling journal (foreign checks each poll; all none) |
| `src/b005_decode.cpp` | D2 harness source with n_threads=6 pin (M-3 fix; rebuilt binary sha `1144fd37…` recorded in W0b/W1 logs) |
| `src/sysman_sampler.cpp` | Sampler source (adds `--state-file`/`--max-lifetime`/`--mem-every`; binary sha `99bee555…`) |
| `src/build.sh` | Instrument build script (CPU-only icpx; scratch only) |
| `src/common.sh` | Window library (CAP-clobber BUGFIX + A/B stop fixes) |
| `src/wh1.sh` | W1 window script (A/B leg-face version actually used) |
| `src/wh3.sh`, `src/w7.sh`, `src/w8.sh` | Declared W4–W8 window scripts (written, NOT executed — campaign stopped at W1) |
| `src/w0b_part1.sh`, `src/w0b_part2.sh` | W0b phase scripts (executed) |
| `src/cfgcheck.py`, `src/drift.py` | Config-identity + anchor-drift checkers (used by d1cell/drift gates) |
| `src/s3_root.sh` | Root-side Option-3 probe payload (executed exactly once inside the single sudo -S try) |
| `src/stats.py` | Campaign analysis script (NOT run — no analyzable campaign; retained) |

## RECORD #15 additions — §5-3 correction executability demonstration (2026-12-12, `rec15/`)

Bounded mechanism demonstration for the §5-3 measurement-validity correction
(`47_` §16; owner `43_` §9.18). NO W-slot declared; NO performance claim; W0b
faces cited, not repeated; scripts are lifecycle DEMO tooling, not campaign
window scripts.

| File | What it is |
|---|---|
| `rec15/README_rec15.md` | Self-contained demonstration record: faces, commands, timestamps, results, boundary closure |
| `rec15/sampler_ctl.sh` | Lifecycle-control library of record: pre-start zero-count gate, per-leg one-process ownership (`--state-file` clean exit ⇒ self-accounting), leak detection, kill-switch sweep, trap-containment pattern |
| `rec15/d1_overhead.sh` | Overhead-face measurement driver (idle host, clean-exit accounting; 120 s faces) |
| `rec15/d1/10_10.csv` | Recorded campaign face @120 s: **cpu 0.3745 %** (prior-session faces 0.5707/0.5616 — cross-session drift ≈1.5×; 20 s repeat 0.3763 recorded in README) |
| `rec15/d1/50_2.csv` | 50 ms poll / M@100 ms: **0.1795 % — over budget** (budget is binding) |
| `rec15/d1/50_10.csv` | 50 ms / M@500 ms: 0.0799 % |
| `rec15/d1/100_5.csv` | **SELECTED campaign face** 100 ms / M@500 ms: **0.0535 %** (≈3.2× margin under B=0.17 %) |
| `rec15/d2_lifecycle.sh` | Lifecycle smoke driver (start/stop, state-gating, W1-defect leak reproduction, kill-switch, trap containment) |
| `rec15/journal_legA.log`, `journal_legB.log`, `journal_legC.log` | D2 per-leg `samplers=` count faces (leak visible; cleared by sweep) |
| `rec15/d4_attribution.sh` | Attribution demo driver — W0b-class legs (4096/64 tok/seed 20261212) off/on/on; mechanism only |
| `rec15/legs/off/{timeline,harness.log,tokens.txt}` | Sampler-free control leg (rc=0; NO sampler artifact; token SHA = W0b ref `0572e231…c346`) |
| `rec15/legs/on1/{sampler.csv,timeline,harness.log,tokens.txt,state,pid}` | ON leg #1: accounting **0.0507 %**, 90/90 rows contained, token SHA = W0b ref |
| `rec15/legs/on2/…` | ON leg #2: accounting **0.0575 %**, 90/90 contained, token SHA = W0b ref |
| `rec15/journal_on1.log`, `journal_on2.log` | ON-leg journals: `samplers=1` all rows + independent `/proc` cpu_ticks/uptime face |
| `rec15/registry` | Monotonic-ns sampler lifetime brackets (containment verifier input) |
| `rec15/rec15_verify.sh` | Independent verifier (no host access needed): SHAs, accounting, counts, containment, /proc cross-face |
| `rec15/verify_output.txt` | Verifier output face (all faces PASS; token SHAs all = `0572e231…c346`) |

## Record #16 — RE-ISSUED CAMPAIGN under C-R3 (2026-12-12T12:48Z–17:39Z)

Owner act `43_` §9.18 bounded re-issue W1–W8 under C-R3 (`47_` §16.3).
**Result: W1–W3 valid=1 (H1 family complete); W4 recorded valid=0
(anchor-drift close-guard fired on an executor script defect — full
disclosure + disposition options in `47_` §17.1/§17.5); W5–W8 UNEXECUTED
(STOP rule honored).** Ledger: `47_` §17 (single dated MEASUREMENT section).

| Files (pattern) | Content |
|---|---|
| `window_w{1,2,3}-h1-131k-r16-20261212.log`, `window_w4-h3-131k-r16-20261212.log` | Window declarations, attestations, identity blocks, per-leg C-R3 lifecycle lines (PRECHECK/START/STOP with accounting), verifier + drift faces, closes |
| `journal_w*-r16-20261212.log` | 30 s co-run journal, every line `mono_ns=`/`foreign=`/`samplers=` (126+126+126+175 lines; all green) |
| `w1-h1-131k-r16-20261212_registry` (×4 windows) | Monotonic-ns per-leg sampler brackets (containment verifier input) |
| `w*-r16-*_anchor_*.json` (12 valid passes + 4 W4) | D1 anchor cells (pp131/tg131 `-r 2`) — drift inputs |
| `w4-h3-131k-r16-20261212_arm_ts{73,64,55}.json` | W4 H3 arm cells (informational; window recorded INVALID) |
| `w{1,2,3}-h1-131k-r16-20261212_harness.timeline` / `.log` | D2 harness H1 runs (300 measured steps; `RUN walls_med_ms` ≈ 194.08, `O_frac_mean` 0.144–0.148 %) |
| `w{1,2,3}-h1-131k-r16-20261212_det*.{timeline,log}`, `*_det_tokens.txt` | Determinism legs — token SHA = W0b ref `0572e231…c346` ×3 (TOKEN_MATCH) |
| `w*-r16-*_sampler.csv` (25 legs) | Per-leg sysman sampler CSVs (100 ms/M@500 ms; accounting tails 0.0373–0.0593 %; engine rows = 0 — permission face) |
| `w*-r16-*_procface.log` | Independent `/proc` cpu-ticks/uptime attribution face per leg (5 s cadence) |
| `src16/` | Campaign scripts as executed (`wh3_16.sh.as_executed` = exact W4 script incl. close-guard defect; `.fixed` = post-close repair, NOT re-executed), C-R3 verifier, dry-run driver + output, reporting extractor, NOTES.md |

Host mirror: `/mnt/nvme/llama.cpp/xellama/bench/results/task-b-005/`
(identical incl. this MANIFEST + SHA256SUMS). Old record-#14 INVALID logs
(`window_w1-h1-131k-20261212.log` etc.) preserved untouched; `-r16-` ids
guarantee no overwrite.

## Record #17 — W5–W8 EXECUTION (2026-12-12T22:07Z–2026-12-13T03:22Z)

Owner act `43_` §9.19 (W4 accepted via artifacts; H1 REJECTED-partial FINAL;
H3 CONTINUE via W5–W8; D3 separate). Fixed scripts (`src16/wh3_16.sh`=
wh3_16.sh.fixed, `w7_16.sh`, `w8_16.sh`). **Result: W5 valid=1, W6 valid=1
(H3 triple complete); W7 valid=0 (`cap-budget-anchor_tail_tg131` —
pre-registered §10-7 need_guard; 262K arms ran 1484/1481/1646 s > the
min-124 re-issue fit; tail tg131 never started, partial data flagged);
W8 UNEXECUTED (STOP at W7, no-replacement).** Ledger: `47_` §18. **H3
outcome (§2.2a): `-ts 6/4` wins tg@131K (+2.16 % vs 7/3; 7/3 ≡ 5/5 tie)
on the triple {W4 owner-adjudicated, W5, W6}.** T3 duty conjunct
missing-evidence (privilege); no Gate C.

| Files (pattern) | Content |
|---|---|
| `window_w5-h3-131k-r16-20261212.log`, `window_w6-h3-131k-r16-20261212.log`, `window_w7-262k-confirm-r16-20261212.log` | Window declarations, attestations, identity blocks, per-leg C-R3 lifecycle, verifier + drift faces, closes (W5/W6 valid=1; W7 valid=0 cap-budget) |
| `journal_w{5,6}-h3-131k-r16-20261212.log` (175 ln ea), `journal_w7-262k-confirm-r16-20261212.log` (244 ln) | 30 s co-run journal, every line `mono_ns=`/`foreign=`/`samplers=` (W7 one self-audit artifact §18.4) |
| `w{5,6}-h3-131k-r16-20261212_registry`, `w7-262k-confirm-r16-20261212_registry` | Monotonic-ns per-leg sampler brackets (containment verifier input) |
| `w{5,6}-h3-*_anchor_{head,tail}_{pp131,tg131}.json`, `w7-262k-*_anchor_{head_pp131,head_tg131,tail_pp131}.json` | D1 anchor cells (`-r 2`) — drift inputs; W7 tail_tg131 absent (cap stop, never ran) |
| `w{5,6}-h3-*_arm_ts{73,64,55}.json` | W5/W6 H3 arm cells (valid evidence) |
| `w7-262k-*_arm_ts{73,64,55}.json` | W7 262K arm cells — **flagged partial (window INVALID; non-adjudicating)** |
| `w{5,6}-h3-*_arm_*_sampler.csv`, `w{5,6}-h3-*_anchor_*_sampler.csv`, `w7-262k-*_sampler.csv` | Per-leg sysman sampler CSVs (100 ms/M@500 ms; accounting tails 0.0373–0.0576 % ≤ B; `enum_engines rc=…count=0` denial face in every header) |
| `w{5,6}-h3-*_procface.log`, `w7-262k-*_procface.log` | Independent `/proc` cpu-ticks/uptime attribution face per leg (5 s cadence) |
| `src16/dryrun17.sh`, `src16/dryrun17_output.txt` | Record-#17 mandatory pre-declaration dry run: A1 guard-path static resolution (12/12 RESOLVES), A2 FIXED drift.py EVALUATES (PASS rc=0), A3 record-#16 typo defect class reproduced in isolation (rc=40); + C-R3 machinery sleep-leg verify (booleans 1), leak class REFUSED (rc=40) |
| `rec17_stats.txt` | Read-only campaign analysis (anchors, H1 face carried, H3 triple medians + pairwise tie, W7/W8 partial) |
| `rec17_w7_verify.txt` | Independent CRL3 re-derivation for W7 (6 legs prepost/accounting/face/containment=1; journal boolean 0 via the §18.4 self-audit artifact only; ladder 0) |
| `w{5,6,7}.nohup.out` | Raw window stdout (launch/close faces) |
| `src16/` | Campaign scripts as executed (sha `fc726bd4…` wh3_16.sh = fixed face) |

Host mirror: `/mnt/nvme/llama.cpp/xellama/bench/results/task-b-005/`
(identical incl. this MANIFEST + SHA256SUMS). W4 record-#16 artifacts and
the record-#14 INVALID logs preserved untouched; `-r16-` ids guarantee no
overwrite. W8 (pp-ancillary) produced no files (never declared).
