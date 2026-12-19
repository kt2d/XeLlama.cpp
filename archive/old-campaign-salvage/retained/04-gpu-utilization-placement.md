# GPU utilization / placement findings (excerpts)

Source: `.workflow_doc/47_gpu_utilization_study.md` §17.2–§17.5 and §18.3–§18.9, verbatim excerpts. Old premise: no-MTP anchors, -ts 7/3 baseline, q8_0/q5_1.

### 17.2 H1 — decomposition, noise, classification

Valid H1 windows: **3/3** (W1–W3). D2 harness face at tg@131K (16 warmup +
300 measured, seed 42, `-ts 7/3`, n_threads=6 confirmed in every harness log,
n_ctx=131452):

| Face | W1 | W2 | W3 |
|---|---|---|---|
| step wall median (ms) | 194.09 | 194.10 | 194.07 |
| **O_frac_mean** (host-outer share, exact) | **0.148 %** | **0.144 %** | **0.146 %** |
| LOAD_MS (hot) | 6510.2 | 6496.0 | 6509.0 |
| FILL_MS (131K) | 350 688 | 350 759 | 351 184 |
| anchors pp head→tail (t/s) | 380.497→380.629 | 379.942→379.911 | 379.901→379.975 |
| anchors tg head→tail (t/s) | 5.1619→5.1616 | 5.1611→5.1605 | 5.1618→5.1612 |

- Environment stability: 12 anchor passes, drift ≤ 0.035 % pp / 0.011 % tg;
  cross-window anchor tg range 0.027 % (below the 0.17 % tg tie floor);
  pp range 0.20 % (informational — anchors are identity, not comparators).
  vs recorded comparators: pp −0.15…+0.03 %, tg −0.02…+0.00 % — host state
  matches the campaign-era face.
- **Decomposition:** the exactly-measurable non-device-busy share,
  O_s = W_s − D_s, is **≈ 0.15 % of decode wall** in all 3 valid windows
  (cross-window spread 0.004 pp — far below any band boundary). The I_s term
  of f (§1.2) requires per-device engine activity:
  `enum_engines → INSUFFICIENT_PERMISSIONS (count=0)` re-observed on every
  sampler CSV header (W0b denial face re-confirmed, cited not re-probed).
- **Classification (§2.1 bands, unchanged): REJECTED-partial.** The host-
  outside-`llama_decode` contribution to the decode wall is directly measured
  at ≈ 0.15 % ≪ 5 % in all 3 windows ⇒ that share is *not material* —
  the §5-1 fallback face. Full REJECTED additionally requires
  "dual-idle-with-work-pending never dominates the residual": **not
  evaluable** at current privilege (engine telemetry unavailable) ⇒ strict
  REJECTED not claimable, and SUPPORTED was never reachable (§16.6).
  UNRESOLVED applies only to the I_s residual, i.e., the ceiling face
  recorded in advance, honored here.

### 17.3 H3 — placement

**No valid H3 window.** W4 executed all content (rotation 7/3, 6/4, 5/5;
arms 615/612/684 s; anchors clean) and recorded valid=0 solely via the
close-guard defect above; W5–W6 unexecuted per the STOP rule. Informational
(non-adjudicating — INVALID window, `RATE_DELTA_NONINFORMATIVE` does not even
apply since nothing adjudicates an invalid window): ts7/3 5.16017,
**ts6/4 5.27322 (+2.19 % vs 7/3, above the 0.17 % tie floor)**, ts5/5
5.15727 (7/3 vs 5/5: +0.056 %, inside floor). REFUSE outcome did not occur
(no C-05 capacity events; VRAM faces clean). §2.2 placement statement
remains **OPEN** — the numbers above are a pointer for owner disposition,
explicitly not a ggml-face placement claim.

### 17.4 T0–T3 outcome face (thresholds immutable, §16.7-5)

- **T1: NOT fired.** f ≥ 25 % established in 0/3 windows; evaluable lower
  bound 0.15 %; full f not evaluable (I_s). No extension-packet justification.
- **T2: NOT fired.** Requires T1 (met in 0/3). The queue-profiling-
  unavailable evidence exists (W0b denial) but the T1 conjunct fails.
- **T3: NOT fired** — missing-evidence face recorded in advance (§16.6):
  duty telemetry unavailable at current privilege; additionally 0 valid H3
  windows exist.
- **T0 (5–25 % report-only): not entered on the evaluable component**
  (0.15 % < 5 %, reported); full f cannot be placed in a band — reported,
  not claimed.
- Tie rule: tie floors never applied to an adjudication this record
  (H1 decided on f components; H3 has no valid window).

### 17.5 Device, stability, and boundary closure

- Stability: no DEVICE_LOST / UR-20 / correctness failure anywhere; service
  `inactive` pre/post every window; idle baselines exact at every attest
  (A770 ≤ 4 GiB cap never approached at measurement, per recorded VRAM
  faces); host left idle: samplers=0, foreign=none, baselines exact after
  the STOP (checked 17:43Z).
- Evidence: `xellama/bench/results/task-b-005/` (workspace + host mirror
  identical; MANIFEST + SHA256SUMS extended with record-#16 files +
  `src16/` scripts + dry-run output). Production tree otherwise untouched;
  llama-server observe-only; no git state change; no gated-binary build
  (D NOT APPROVED — never built or run); W7 262K never attempted.
- §10 STOP-list: the operative trigger is **"any invalidated window ⇒ STOP +
  report, no replacement"** — fired at W4, honored immediately; W5–W8 were
  not declared. No §10 design-stop (contamination, overhead, device,
  correctness) fired: the C-R3 mechanism itself performed perfectly
  (25/25 legs clean, budget 3× margin, ladder untouched).
- **Disposition needs (owner acts; no executor preference):**
  **(a)** accept or reject W4 as evidence via the preserved artifacts — the
  close-guard's *input* re-derives from the evidence tree (drift PASS
  0.0063 %/0.0005 %; CRL3_VERIFY overall=1), so acceptance is a rules
  decision, not a re-measurement; **(b)** re-issue W4–W6 (and W7/W8 if
  wanted) under the fixed scripts with a fresh bounded act; **(c)** accept
  H1 REJECTED-partial as the final H1 face at current privilege (3/3 valid
  windows; upgrade to strict REJECTED or any SUPPORTED test requires an
  owner-side privilege act for engine telemetry) and park H3 accordingly.
- Reachability recap (unchanged from §16.6, now execution-tested): H1
  windows decidable — ceiling REJECTED-partial/UNRESOLVED; H3 decidable on
  non-invasive instrumentation — T3 duty escalation unfixable at current
  privilege.

**END OF RECORD #16 MEASUREMENT (2026-12-12). Campaign STOPPED; all
follow-ups are owner decisions; no automatic follow-on dispatch.**

---


### 18.3 H3 — placement (the triple {W4 owner-adjudicated, W5, W6})

**Adjudication face stated first:** W5 and W6 are **window-recorded
valid=1** (full §8.3/§8.4/C-R3 discipline, §18.1). W4's validity face is
**owner-adjudicated acceptance from preserved artifacts** (`43_` §9.19(a) —
a rules decision by the owner, explicitly not a re-measurement; its
window-recorded face remains `valid=0 anchor-drift` per §17.1 and stands
verbatim as history). The triple below mixes these two validity classes as
directed by the owner act.

tg@131K, D1 face `-r 2`, per-window arm medians (t/s):

| Window | 7/3 | 6/4 | 5/5 |
|---|---|---|---|
| W4 (owner-adjudicated) | 5.16017 | 5.27323 | 5.15727 |
| W5 (valid=1) | 5.15966 | 5.27088 | 5.15912 |
| W6 (valid=1) | 5.15951 | 5.26982 | 5.16143 |

Per-face median ± half-range across n = 6 samples (3 windows × 2 reps;
tie floor 0.17 % tg):

| `-ts` | n | median | range |
|---|---|---|---|
| 7/3 | 6 | **5.1598** | 5.1586–5.1609 |
| 6/4 | 6 | **5.2710** | 5.2685–5.2756 |
| 5/5 | 6 | **5.1591** | 5.1558–5.1634 |

Pairwise (§7 rule 2): **6/4 vs 7/3 = +2.156 % ⇒ WIN 6/4** (≈ 12.7× the
tie floor); **6/4 vs 5/5 = +2.123 % ⇒ WIN 6/4**; **7/3 vs 5/5 = −0.013 %
⇒ TIE**. The 6/4 win is present in every one of the three windows
(within-face sample ranges are disjoint from 6/4's); the per-window
rotation (§8.3 Latin) held (no order residue: W4 rotation 7/3→6/4→5/5,
W5 6/4→5/5→7/3, W6 5/5→7/3→6/4).

**Outcome (§2.2 predeclared): (a) — a ranking with pairwise deltas above
the tie floor.** The ggml-face placement statement within the predeclared
set at tg@131K production class: **`-ts 6/4` wins; 7/3 ≡ 5/5 tie.** REFUSE
did not occur in any window (capacity outcome (c) not exercised at 131K;
VRAM min-free per device per arm: 7/3 B60 7.83 / A770 6.97; 6/4 9.14 /
5.40; 5/5 11.07 / 3.53 GiB — all sane). Prior-vs-measured (§7 rule 5,
conflation prohibited): the 004 row-split proxy prior favored 6,4
[different mechanism, `30_implement/TASK-IMP-004.md` AC3]; the ggml `-ts`
face measured here independently lands on the same side — reported
side-by-side, the agreement is noted, it is not a mapping.

### 18.4 W7 262K face (flagged partial — window-recorded INVALID)

Non-adjudicating (§8.2; window valid=0). Single-sample −r 1 medians vs
recorded tg@262K comparator 3.004: **7/3 2.9981 (−0.20 %) / 6/4 3.0346
(+1.02 %) / 5/5 2.9319 (−2.40 %)**. **No REFUSE on any face** — the §13-3
unrecorded question (ggml `-ts 6/4` / `5/5` capacity at 262K incl. C-05)
was faced for the first time and answered feasible at single-pass level:
min free during arms — 7/3 B60 5.17 / A770 5.10; 6/4 6.37 / 3.53; 5/5
**8.76 / 1.11 GiB** (5/5 loads the A770 thin but without error).
Head anchors clean (pp 379.128 / tg 5.1614 head; pp tail 379.116,
partial-bracket pp drift 0.0030 %; tail tg never ran). Journal artifact
disclosed: one line (01:35:17Z, exactly at the anchor_head_pp131 cell's
exit second) carries `foreign=137460 [llama-bench]` — the co-run-audit
pgrep matched the window's OWN exiting llama-bench process when its
cmdline momentarily read as `[llama-bench]` (comm form ⇒ the `b003`
path-exclusion could not apply), making the line unparseable to
`crl3_verify.py` (journal boolean 0 in the W7 re-derivation). All other
243 lines `foreign=none`; the next attest was foreign=none; no external
process exists in any evidence face. Recorded honestly; it changes
nothing (W7's invalidity reason is the cap rule).

### 18.5 W8 — UNEXECUTED

pp-ancillary window (cap 4800 s) NOT declared: W7's recorded invalidation
triggered the no-replacement STOP before W8 (§9.19 original validity rules;
design §10). Its face remains open for an owner decision (a fresh bounded
act would be required; nothing here pre-empts it).

### 18.6 T0–T3 outcome face (thresholds immutable, §16.7-5)

- **T1: CLOSED NOT-FIRED** — H1 family closed 3/3 valid windows,
  REJECTED-partial FINAL per §9.19(c); not re-faced in this dispatch
  (no H1 windows executed; recorded faces §17.2/§17.4 stand).
- **T2: CLOSED NOT-FIRED** (requires T1; §17.4 face stands).
- **T3: NOT FIRED — missing-evidence face.** First conjunct MET: a
  predeclared placement face (6/4) wins pairwise beyond the tie floor at
  tg@131K across the triple. Second conjunct **NOT EVALUABLE**: per-device
  busy-duty telemetry unavailable at current privilege
  (`enum_engines … count=0` re-observed in every record-#17 sampler CSV)
  — the ≥ 15 pp duty-imbalance quantity cannot be computed or excluded
  (§16.6 pre-recorded; the VRAM split faces in §18.3/§18.4 are memory
  distribution, not duty, and are NOT read as a duty proxy). T3 therefore
  cannot fire at current privilege; a duty-capable owner-side privilege
  act would be required to close the second conjunct either way.
- **T0: not entered** (H1 evaluable component unchanged at ≈ 0.15 %, §17.2;
  no new H1 data in this dispatch).
- Tie rule: tie floors applied in §18.3 as pre-registered (the H3 decision
  now rides on the §9.19(a)-adjudicated triple).

### 18.7 Hypotheses + qualification determinations

- **H1 — CLOSED at REJECTED-partial** (restated per `43_` §9.19(c): final
  H1 face at current privilege; upgrade path = owner-side privilege act
  only). No window in this dispatch touched H1 content.
- **H3 — DECIDED within the predeclared set: outcome (a), winner `-ts
  6/4`** (vs production face 7/3: +2.16 %; vs 5/5 tie of 7/3; §18.3).
  Qualification: two window-recorded-valid windows + one owner-adjudicated
  window, predeclared matrix only, tie rule applied, REFUSE not exercised.
  This is a ggml `-ts` face statement at the 131K production class — not a
  production change, not a 262K statement (that tier's confirm window is
  the recorded invalid partial §18.4), and not a claim about the MTP face.
- **Gate C: NOT TRIGGERED** — T2 requires T1 (closed NOT-FIRED); no
  source-hook need arose; nothing in this dispatch approaches Gate C
  eligibility.
- **Orchestration work: NOT qualified** by any record (H1 rejected-partial
  final). **Placement follow-up packet (T3-style): NOT justified** — the
  trigger's duty conjunct is unevaluable; the §18.3 win alone is, per §9,
  not a trigger. Whether to act on the 131K placement statement is an
  owner decision, not a campaign consequence.

### 18.8 Noise, anchors, and stability summary

Anchor drift same-window: W5 pp 0.123 % / tg 0.013 %; W6 pp 0.034 % /
tg 0.014 %; W7 partial pp 0.003 % — all inside 1.0/0.5 limits, ≈ two
orders below. Cross-window anchor tg range (H3 triple + this dispatch):
0.027 % (below the 0.17 % floor). 6/4 face within-window spread ≤ 0.13 %;
the +2.16 % win sits ≈ 16× above the widest observed anchor noise. No
thermal-order residue detectable (Latin rotation complete: each face held
each ordinal position once). Zero device events; host left idle
(samplers=0, foreign=none, idle baselines exact 23.8634 / 15.8913 GiB
after close, 03:22Z).

### 18.9 Engineering recommendation (concise; owner decides)

The 131K ggml-face placement statement (**6/4 > 7/3 ≡ 5/5 at tg@131K,
+2.16 %**) is now decided within the predeclared set and worth an owner
look for production-relevance (it would be a config-face change decision,
separate act; production is MTP-on and this is the no-MTP face — §6.4
standing face-difference applies). If the 262K tier is wanted as evidence,
a fresh bounded act must size the cap from the measured 262K arm walls
(≈ 1480–1650 s/arm here; anchor pair ≈ 1700 s): a W7-shaped window needs
≈ 150 min, i.e. the old 130-min face is structurally short once 3×262K
arms run — say so plainly rather than re-issuing the same mis-sized cap.
No orchestration-class work is supported by any record (H1 final). No Gate
C. **STOP: campaign face complete as authorized (W5–W7 recorded, W8
delivered as the STOP face); all follow-ups are separate owner acts.**

