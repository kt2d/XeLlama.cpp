# S-07 Challenge findings — packet-002 (fused TOP_K_MASK #33697)

Step: S-07 (反証・交絡チェック、助言のみ) per `.workflow_doc/10_plan.md` §Task Breakdown.
Executed 2026-12-15. Method: read-only re-extraction from the S-05 bundle
(`campaign/packets/logs/packet-002/S-05-run/`, including zgrep on the gzipped
fallback logs). No GPU, no Arc host, no execution, no plan re-scope. S-06 ran in
parallel; no conclusions of S-06 are assumed here.

Acceptance condition applied: the enumerated confounder candidates
(acceptance/mean len 変動、cache_prompt、env・ビルドモード差、ub 差、ダンプ overhead)
are each played against each gate verdict, with evidence lines, plus anything
the logs themselves say that the bundle's write-up does not.

Pinned-harness check first: bundle `run-topk-mask-v3.sh` sha256 =
`84104ed08f31768d9e609320cd179d75668620274b6492c8bb6529f8e1b338a0` — matches
README.md:3-5 (S-04 validation identity). Re-extraction commands are given per
finding so Test/owner can repeat them.

---

## Headline: which gate verdicts survive

| Gate (packet-002 採用ゲート) | Verdict under challenge | Survives? |
|---|---|---|
| 正確性一致 (greedy + needle 3腕) | PASS as executed (≤34k prompts, 6/6) | **Survives, but scope-bounded.** Session-length greedy output DIVERGES between arms (F-01) — the packet's 停止条件「正確性がずれる」was never evaluated at the 62k–108k lengths where the speed gate ran. |
| CPU フォールバックが消えている | harness FAIL display overridden by S-05's mechanism evidence | **Survives.** I re-verified the direction from the raw logs myself. But the quoted counts (320 / 1664 / 3328) are all line-shape artifacts; the node-level truth is 832 (F-02). |
| セッション総時間が悪化していない | PASS (−2.82% vs limit +2.0%) | **Survives** (direction robust, ~10× margin vs the worst-case acceptance confound). The *magnitude* claim (−2.82% = the fused-op benefit) does not survive cleanly (F-03). |
| 容量 (VRAM 傾き不変) | PASS (delta ≤ 1.0 KiB/token) | **Survives as "not moved between arms"**, on a weak instrument (n=3, r²≈0.68, plateauing probe curve); the README's "≤0.0002" is actually ≤0.0005, and an unexplained −2.6 GB arm-to-arm load-level offset sits under it (F-05). |

No gate verdict collapses. Two *claims* collapse (session-length safety by
inference; the 1664-execution arithmetic), and one open counter-evidence line
(F-01) should block quiet progression to G-B until a cheap determinism control
resolves it.

---

## F-01 — Greedy session outputs diverge between arms at ≥62k context (High)

Session requests are greedy (`"temperature": 0`, seed 1234 on every call —
bundle `run/tools/ask.py:9,18` and `run-topk-mask-v3.sh:817-823`). The session
content shas are recorded in `run/<arm>/session/requests.jsonl`:

- step0 (61,961-token prompt, 128-token output): baseline
  `521e718fd2f5…` vs after `bbdc4739fcc6…` — **DIFFER** (window.out:71 vs :88).
- step1: `4da1cb1772ae` both arms — AGREE (window.out:73 vs :90).
- step2: `24aa68069837` both arms — AGREE.
- step3 (108,438 total tokens, 27-token output): baseline `bbcb3832e70c` vs
  after `f95bc86d61fc` — **DIFFER** (window.out:77 vs :95).

Corroborating: DFlash draft-path statistics also differ at the same steps
(`run/<arm>/session/acceptance_snapshots.tsv`): step0 80/135 accepted/generated
→ 82/133; step2 19/24 → 20/21 (rate 0.792 → 0.952); step3 17/27 → 19/24.
Identical final tokens with different generated-draft counts (step2) means at
minimum the drafter's forwards (the DFlash model is itself QSA, so it runs
TOP_K_MASK too) are not numerically bit-identical between CPU fallback and the
fused kernel. step0 differing in the *target output* means at 62k either
(a) the fused kernel selects differently from the CPU path near mask cutoffs at
long context, or (b) the QSA/DPAS-FA pipeline is non-deterministic run-to-run
and the arm-to-arm difference is pre-existing noise.

The bundle cannot distinguish (a) from (b): there is **no run-to-run control**
(baseline never ran the session phase twice). Both arms' accuracy phases
agree (window.out:36-42), but they only reach 33,989 tokens; the divergence
appears exactly in the range the accuracy phase never covered.

Why this matters: result-001 §5-A states 「TOP_K_MASK は QSA の sampling
経路なので**選択が変わってはならない**」and the packet lists 正確性がずれる as
a 停止条件. Under (a) the stop condition arguably fires at session length; under
(b) the arms' session-total-time comparison and the whole long-context accuracy
protocol need a determinism methodology the campaign does not yet have. Either
reading must be settled before the owner's merge call (G-B), not silently
averaged into "6/6 AGREE".

Advisory control (no re-scope — it is an S-06-style additional GPU run, which
10_plan.md's S-06 row already allows via window reservation): re-run the
baseline binary twice on the same session fixtures and diff step0/step3 shas.
- baseline-vs-baseline shas MOVE → the stack is non-deterministic at ≥62k; the
  packet's accuracy gate needs to say so, and no arm-vs-arm sha claim at long
  context is meaningful.
- baseline-vs-baseline shas STABLE → the after arm diverges; that is a
  correctness counter-evidence against adopting #33697 as-is at production
  context lengths.

## F-02 — Mechanism gate survives; the quoted counts are line-shape artifacts (Medium)

Packet gate wording 「CPU フォールバックが消えている」, re-verified from raw
logs (not from `mechanism_evidence.md`):

| what | baseline | after | evidence |
|---|---|---|---|
| load-time `resolve_fused_ops … top-k mask … disabled` warnings | 2 | 0 | zgrep 'resolve_fused_ops' `<arm>/fallback/server.log.gz` (baseline lines 0.14.419.337/.339) |
| `supports_op … TOP_K_MASK -> false` | 320 | 0 | zgrep -c |
| SYCL top-k kernel executions `call ggml_sycl_op_top_k_mask:` | **0** | **832** | zgrep -c (colon form) |
| `ggml_sycl_compute_forward: dst=indexer_sel-N` | 832 as `op=CONT` | 832 as `op=TOP_K_MASK` | zgrep + shape census |
| decomposed aux ops (cumsum/sub fully absent after) | 1664/1664 | 0/0 | op_histogram.txt |
| core matmuls | 59496/30010/17096 | identical | op_histogram.txt |

The baseline's 832 `CONT` nodes named `indexer_sel-N` are exactly the
cross-backend CPU→SYCL copy nodes the scheduler inserts when the mask is
computed on CPU — direct per-op proof of the device-sync cost that disappears.
Op-accounting is complete: per-op histogram deltas sum to 38272, which equals
`sycl_op_calls` 298788 − 260516 exactly. Fallback workload identity holds
(identical `prompt_n` 3818/11358, identical 24-token outputs, same content sha
in both arms — window.out:49-50 vs :60-61).

But the write-up's numbers must not be propagated:

- `mechanism_evidence.md:8` / README.md:43-45 say **1664 fused executions**;
  the line census is 832×`call …` + 832×`… done` = 1664 *lines* of one 832-execution
  op. True executions = 832 (= `compute_forward` count).
- Baseline "CPU fallback count" is better stated as **832 nodes** (every mask
  node fell back — the CONT copies prove it), not 320 (the supports-line count
  is a probe-frequency artifact; 320 ≠ node count).
- after `topk_hits=3328` = 4 line shapes × 832 (supports-true,
  compute_forward, call, done).
- "aux-op reductions are exact multiples of 1664" is coincidentally true
  arithmetic built on the inflated count; per-node it is 2×832 (cumsum, sub),
  4×832 (clamp), etc.

The harness FAIL itself is confirmed a proxy-pattern artifact:
`compare.py:91` requires `hits1 == 0`, and the hits pattern is
`FB_GREP='top_k_mask|TOP_K_MASK'` (`run-topk-mask-v3.sh:71`), which matches the
baseline's `supports_op … TOP_K_MASK -> false` decision lines (320). So the
harness was counting log lines, not executions; S-05's decision to override it
with manual extraction is supported by the raw logs above. S-06/S-08 should use
the corrected patterns (colon-form execution grep, CONT census) and never the
1664/3328 figures as "executions".

## F-03 — Speed gate survives; acceptance confound quantified as ≤ ~1.1 s (survives) (Medium)

Per the premise rule (「acceptance と mean len の変動を併記しない tok/s 比較は無効」),
raw acceptance lines ARE recorded per arm — the hard-gate-3 recording duty is
met. As a confound on the −2.82% claim:

- Decode (predicted_ms sum) is **2.51%** of baseline session time
  (18,527 ms / 720,905 ms; after 2.42%) — computed from
  `run/<arm>/session/requests.jsonl`.
- Worst case, even if ALL acceptance advantage were free time, it caps at
  ~1.1 s of the 20.86 s gap; realistically the steps with diverged draft paths
  (step0 −8.43 s, step2 −4.22 s, step3 −4.69 s) show excess-over-neighbors of
  roughly 0.5–1 s total. The prefill-side gain (prompt_ms 720.9 s → 701.2 s,
  −19.7 s) is where the win lives, consistent with sync-removal per QSA ubatch.
- The compared sessions are not strictly the same work (baseline generated ~8
  more draft tokens across 135/27/24/27 vs 133/27/21/24), so −2.82% is a
  headline, not a precise benefit. The gate wording is only
  「悪化していない」against a +2.0% limit; with 4.8 pp of margin against a
  ≤1.1 s confound, the verdict **stands**.

Sub-confounders checked and cleared:
- **cache_prompt**: identical reuse pattern both arms (`cache_n` = 0/59909/75426/90906
  in both arms, window.out:71-78 vs :88-95); fresh server per arm per phase —
  no cross-arm cache contamination.
- **env / build mode**: pairwise `conditions.txt` diff across all 6 phase-pairs
  shows zero env difference (7 production env vars incl.
  `GGML_SYCL_DPAS_GEMM=0` identical); both arms JIT (`GGML_SYCL_DEVICE_ARCH`
  unset), recorded per D3/R3 in every conditions header; bins are distinct
  files (`bbase` sha `3047c467a399…` vs `bafter` sha `d9874b058e0a…`) across
  all 12 logs, and the mechanism difference (fused op runs ONLY in `bafter`
  logs) functionally proves the two binaries are the two arms (no mix-up).
  R3 caveat stands for absolute values (production AOT/JIT still unconfirmed —
  S-01 blocked), but between-arm validity is intact.
- **ub**: session ub=2048 in both; VRAM levels paired per ub.
- **dump overhead (D4)**: `GGML_SYCL_DEBUG=1` applied only to the fallback
  phase (`run-topk-mask-v3.sh:723`), which contributes no timing. Timing phases
  ran `debug=plain` both arms.
- **ordering / shared-host (extra)**: baseline always ran first in every pair
  (systematic); thermal ramp-up would penalize the *after* arm, so the observed
  improvement is conservative on that axis; JIT-cache warm-up favored after only
  in the accuracy phase and was equalized before the timing phase (both binaries
  had run 2 phases). Window exclusive: `window.out:1` records
  llama-server confirmed not running; the known 11434-down window corroborates
  no production contention; the S-05 agent's own inference ran on a different
  host (RTX3060). `window.out.failed1/2-loadperm` show no GPU work before the
  recorded window start.

## F-04 — Capacity gate survives as "not moved"; instrument power and level offset caveats (Medium)

Slope identity between arms is digit-level (17.0736→17.0740,
10.8080→10.8078, 1.0299→1.0304; `run/<arm>/vram/ub*/slope.txt`). But:

- Each fit is OLS over **n=3** probes with **r²≈0.675–0.681**, and the probe
  curve plateaus: baseline ub2048 used-bytes goes 38,985,568,256 → 39,447,212,032
  → 39,447,343,104 at 3,564 / 14,256 / 28,539 tokens — the last +14,283 tokens
  add **128 KiB** (0.009 KiB/token). The "slope" is an artifact of 3 points on a
  saturating curve; detection power for a real slope change is weak. (The
  absolute values vs the premise-sheet 42.6/39.7/37.4 are already disclosed as
  non-comparable in README.md:53-55.)
- README.md:52 claims slope deltas "≤ 0.0002"; the actual max is **≤ 0.0005**
  (ub512). Immaterial to the 1.0 KiB/token threshold, but the number in the
  10行判定 must be the real one.
- Unexplained: per-arm **load-level** device-used offsets, growing with ub:
  VRAM-after-load 37,778,526,208 → 35,168,219,136 (ub2048, −2.61 GB);
  33,951,551,488 → 32,918,753,280 (ub1024, −1.03 GB); 32,252,190,720 →
  31,760,338,944 (ub512, −0.49 GB) (window.out:107/146/119/158/131/170). Same
  model, ctx and args. A fused codelet cannot plausibly account for 2.6 GB;
  most likely external allocations inside the L0 `used` total (the sampler sums
  both GPUs — audit shows drv0 25.6 GB + drv1 17.1 GB — and reads free memory
  of the whole driver, not just the server). Constant-offset differences cancel
  in the between-arm slope comparison, so the gate stands; but the offset shows
  the probe is not exclusive to the measured process and must not be quoted
  beyond "slope identity".
- R5 logging present and good (pre_load / loaded / probes / post_stop in
  `vram_samples.tsv`; post-stop returns to ~62 MB every time — no leak signal).

## F-05 — Conditions hygiene (Low)

- Every `conditions.txt` carries `git=campaign-2026-12@8099914ec` — **stale**
  (predates the `714a139ec` tip the baseline was built from; the after arm is
  `9b26302a8`). The authoritative identities are `bin_sha` + the `notes=` line
  (both correct and arm-distinct across all 12 files). S-08 must not cite the
  `git=` line.
- The fallback phase's `conditions.txt` env line omits
  `GGML_SYCL_DEBUG=1` (applied via the wrapper, `run-topk-mask-v3.sh:723`).
  Hard gate 3 (実測条件の明記) is met in substance (README + script), but the
  conditions header itself under-lists the one env that distinguishes that run.
- `keyword_fallback.txt` is empty in BOTH arms (it greps for the literal word
  'fallback', `run-topk-mask-v3.sh:801`, which this server never prints). It is
  vacuous evidence — fine to keep, never cite it for gate 2.
- bin_sha↔commit linkage is declared (not independently verifiable from the
  bundle); the functional fingerprint (SYCL top-k execution exists only in the
  `bafter` logs, F-02) closes the gap for this goal.

## F-06 — Accuracy-gate coverage notes (Low/Info)

- All three needle arms legitimately share one output sha (`473020b79dea…`):
  the responses are the 10-token code-only answer `KX-7391-QZ` while the prompts
  are genuinely distinct (`prompt_tokens` = 4,119 / 33,989 / 33,989,
  `run/<arm>/accuracy/requests.jsonl`). Not a harness bug — but the needle gate
  rides on 10-token answers, and logprob comparison was off
  (`logprob_sha256=null`, `lp=-` in every line), so near-miss numerical drift
  below the token-flip level is invisible to gate 1.
- The anomaly arm (early-long, in the known ≥28,672 zone) did not reproduce the
  anomaly (code found, both arms) — consistent with the premise-sheet's 2026-12-15
  smoke non-reproduction; treated per plan as both-arms agreement, and correctly
  not treated as "anomaly resolved" (premise §既知事実).
- assert/UR: 0 across all 12 logs, including both 360 MB-class fallback logs
  (`assert_ur.txt`). Clean.

---

## Verdict routing — what each downstream step should carry

- **Gate 1 (正確性)**: PASS **within the executed ≤34k scope**; do not generalize
  to session lengths until F-01's determinism control resolves the step0/step3
  sha divergence. The 10行判定 should carry the diverging session shas
  explicitly.
- **Gate 2 (機序)**: PASS on the packet wording (before>0 → after=0 CPU
  fallback: 832 CPU-scheduled mask nodes + 832 CONT sync copies + 2 load
  warnings → 0 + 832 fused executions). The harness FAIL is a confirmed
  proxy-pattern artifact. Corrected counts must replace 320/1664/3328 in all
  downstream text.
- **Gate 3 (総時間)**: PASS (−2.82%, limit +2.0%); all five enumerated confounds
  individually quantified or excluded; report as non-regression with the
  acceptance table, not as a precise −2.82% benefit.
- **Capacity**: PASS as slope identity; state instrument limits (n=3, r²≈0.68,
  plateau), the corrected ≤0.0005 bound, and the −2.6 GB unexplained level
  offset.
- **For the owner (G-B input)**: F-01 is the one open counter-evidence line. It
  is resolvable with one no-window-pressure control run (baseline binary twice
  on session fixtures) before merge is decided.

Re-extraction commands used (from `S-05-run/run/`):

```sh
# mechanism (corrected patterns)
for a in baseline after; do
  zgrep -c 'op->op=TOP_K_MASK.*-> false' $a/fallback/server.log.gz   # 320 / 0
  zgrep -c 'call ggml_sycl_op_top_k_mask:' $a/fallback/server.log.gz # 0 / 832
  zgrep -c 'compute_forward: dst=indexer_sel.*op=CONT$' $a/fallback/server.log.gz # 832 / 0
  zgrep -c 'resolve_fused_ops' $a/fallback/server.log.gz             # 2 / 0
done
# session divergence + acceptance
grep -n 'RES id=step\|acc-snap' ../window.out
# decode share
python3 - <<'EOF'
import json
for a in ('baseline','after'):
    pm=pdm=0
    for l in open(a+'/session/requests.jsonl'):
        r=json.loads(l); pm+=r.get('prompt_ms') or 0; pdm+=r.get('predicted_ms') or 0
    print(a, pm, pdm, pdm/(pm+pdm))
EOF
```

Severity index: F-01 High · F-02 Medium · F-03 Medium · F-04 Medium · F-05 Low · F-06 Low/Info.
