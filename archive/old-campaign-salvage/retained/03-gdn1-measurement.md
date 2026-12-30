# GDN-1 measurement + verdict (excerpt)

Source: `.workflow_doc/30_implement/TASK-B-GDN-1.md` §18, verbatim excerpt. §16 (2026-12-14 A770 fp64 instrument STOP) is measurement-not-established history, superseded by §18; see SALVAGE.md.

## 18. GC-RUN-2 — record #33 lineage (2026-12-15, owner GC RE-ENTRY grant): **ALL WINDOWS PASS; H* B60 0.0447 / A770 0.1289 => RECORDED-NOT-GO; named residual CLOSED (float-atomic REAL on A770); envelope 1.22/150**

Owner grant 2026-12-15 (verbatim clauses preserved in map): pre-verify the
ratified shas (`10fbf7e5…` src, `a03e0984…` binary, `a54e2991…` fix-5; NOT
§16.1's stale `51da6d07…` list — CR7 note); S-1 re-enactment to close the
float-atomic-on-A770 face; W-1→W-2 only on full S-1 PASS; per-device measured
H* with the default adjudication rules (GO-candidate ≥2.0 each / GRAY [1.5,2.0)
STOP-owner / <1.5 RECORDED-NOT-GO; NO-GO-first); instrument failure at S-1 ⇒
immediate STOP; envelope **149.73 GPU-min remaining / expiry 2026-12-16T23:23Z
/ no extension, re-window, or extra measurement**; no estimation, no gate
changes, no source changes, no commits/deploys; **OBS-1 PRE-ENTRY NOTE binding:
the ~4× declared-convention-vs-carried-copy-BW gap is EXPECTED — never a STOP
cause by itself**. [F] = measured this act.

### 18.1 PRE-VERIFY + PRE-FLIGHT — PASS [F] (03:25:03Z, before any GPU command)

Host == workspace == CR7-ratified: `src/gdn_micro.cpp 10fbf7e5e51dec4b…`;
`build/gdn_micro a03e09841e5d1d95…`; `build_gdn1.sh a54e2991…`; MANIFEST
`d7249a27…`; kernel `37231c7f…`; `commonG.sh 1b664b4d…`; windows `s1 a8f1cc3d`
/ `w1 610a30fd` / `w2 e8a4315d` / `bw_sweep a7ce85a2`; `paths.inc d6e81fca`;
`verdict_faces.py 0689226e`; `crl3_verify.py e4882076`; shapes FROZEN
`7bc9261d…`; sampler `99bee555…`; libs `4a5d8532`/`fda92ca1`. Pin
`ab789a246c1a…` porcelain **0**; `llama-server.service` **inactive**
(observe-only); foreign tenants **NONE** (self-match-safe ps + dri-render fd
count **0**); idle faces **EXACTLY** B60 23.8634 / A770 15.8913 GiB free;
`sg render -c` face OK; setvars rc=0 (icpx 2026.2); `sycl-ls` == 2 level-zero
GPUs. Zero-drift ⇒ launch authorized.

### 18.2 Window accounting (all three as-authored, order S-1→W-1→W-2) [F]

| window | UTC start | UTC end | elapsed (cap) | valid | GPU-min consumed | cumulative | remaining |
|---|---|---|---|---|---|---|---|
| S-1 redo (`s1-smoke-gdn1`) | 03:25:33 | 03:25:49 | 14 s (1800) | **1** | 0.23 | 0.50/150 | 149.50 |
| W-1 (`w1-gdn1`) | 03:28:19 | 03:28:43 | 22 s (3600) | **1** | 0.37 | 0.87/150 | 149.13 |
| W-2 (`w2-gdn1`) | 03:32:51 | 03:33:16 | 21 s (3600) | **1** | 0.35 | **1.22/150** | **148.78** |

(cumulative includes the 2026-12-14 S-1 STOP's 16 s = 0.27). Period status:
concluded 2026-12-15, **inside** the 2026-12-16T23:23Z deadline; no extension,
no re-window, no added legs; zero CAP/ladder events (need_guard never fired,
`ladder_advances=0` all windows). Outer logs: `s1_run2.log f28ec1f5…` 28 ln,
`w1_run.log 7b972aba…` 44 ln, `w2_run.log b84b627a…` 44 ln; window logs
`0ebb1928…` 241 ln / `99d14f5c…` 323 ln / `c3397bef…` 348 ln (all mirrored,
sha-tied).

### 18.3 S-1 re-enactment — PASS; named residual CLOSED [F]

Legs 10/10 PASS. **d1-bw float-atomic-on-A770 REAL-MACHINE FACE (the §17.2
residual): `BWCOPY_RESULT res=1.21311e-30 bytes_touched=128000000 (read=
76800000 write=51200000 mix=0.4000)`** — identical face on d0 (`1.21311e-30`);
CR-GDN1-12 exact prediction 1.213221e-30 ⇒ drift **−9.1e-5 rel**, squarely the
pre-adjudicated inter-group arrival-order class (never a gate input, adjud. 2
rides). CSV rows `R,0,99588923.0 / R,1,2185648.0` ns (first-invocation JIT
face, disclosed as authored). d1-fl first-run face closed (A770 `R,0,24674946`
ns). DETERMINISM (pre-declared L13 rule, ≤0.05): **d0 dev=0.0133 PASS /
d1 dev=0.0166 PASS**. CRL3_VERIFY `legs=10 overall=1` (all-9 checks; acct
0.036–0.063 % ≤ B=0.17; samplers post=0). IDLE_BASELINE exact pre+post.
`== window s1-smoke-gdn1 end=2026-12-15T03:25:48Z valid=1 reason=smoke
complete`. **No instrument-unobtainable condition ⇒ W-1 authorized per owner
rule 3.**

### 18.4 Raw measured values per device (medians; full CSVs in bundle) [F]

GDN per-launch wall T_gdn (ns), reps 25 (warmup 5), both passes (W-1 / W-2):
B60: T=1 30407/30197 · T=32 113203/109846 · T=128 363323/376868 ·
T=512 1559411/1519867 · **T=2048 5892815/5894228**.
A770: T=1 122821/130255 · T=32 650492/651014 · T=128 1869103/1871939 ·
T=512 3708991/3754016 · **T=2048 14593678/14501004**.
BW ladder (declared-convention GB/s, median of 5; OBS-1 ~4× face EXPECTED per
CR7 PRE-ENTRY NOTE — no STOP taken): B60 W-1 77.8/84.7/97.2/112.2/**123.6** @
T=1/32/128/512/2048-interpolated; A770 35.3/40.8/50.1/61.3/**67.4** (W-2:
B60 80.9/89.1/92.1/104.1/123.6; A770 34.7/39.2/47.2/64.7/70.9).
flops_ref FLOPS_meas: B60 7.412e10 / 7.373e10; A770 8.664e10 / 8.616e10
(W-1/W-2; N=1024, 2·1024³ ops per invocation). BWCOPY_RESULT reported datum:
ladder-consistent (`res` ∝ footprint; 4e6→9.4745e-32 … 3.2e7→7.58195e-31;
per-invocation = res/reps face per CR-GDN1-11).

### 18.5 H* arithmetic (per device, full precision; s* = T=2048) [F]

Frozen formulas: B(2048) = 2048·65,920 + 6,291,456 = **141,295,616 B**;
F(2048) = 2048·4,761,600 = **9,751,756,800 ops**. BW interpolated in log-space
between the measured bracket [128 MB, 256 MB] (both reported). Independent
recompute (raw CSV medians) reproduced the frozen verdict tool EXACTLY:
- **B60 W-1**: floor = max(141295616/123.5710 B/ns, 9751756800/74.12006 B/ns)
  = max(1,143,437 ns, **131,567,046 ns** compute-dominant) = 131.567 ms;
  H = 5,892,815/131,567,046 = **0.044789**
- **B60 W-2**: floor = max(1,143,297, 132,264,264) ns; H = 5,894,228/132,264,264
  = **0.044564** ⇒ median **H*(B60) = 0.04468** (tool 0.0447)
- **A770 W-1**: floor = max(2,095,741, **112,561,092** compute-dominant) ns;
  H = 14,593,678/112,561,092 = **0.129651**
- **A770 W-2**: floor = max(1,992,819, 113,183,566) ns; H =
  14,501,004/113,183,566 = **0.128119** ⇒ median **H*(A770) = 0.12889**
  (tool 0.1289)
Cross-window stability (§6.3 contingency): both devices far inside the SAME
band; ΔH*/H* = 0.5 % (B60) / 1.2 % (A770) — no band-edge sign flip ⇒ no GRAY
override. Gate: H* ≥ 2.0 required per device (both carry GDN at the −ts 7/3
placement); **measured 0.0447 / 0.1289 ⇒ both devices < 1.5 ⇒ RECORDED-NOT-GO
(NO-GO-first).** Conservatism note (pre-declared): the non-tuned flops_ref
biases the floor UP and H DOWN; even an 80×-faster FLOPS instrument leaves
B60 H ≈ 3.6/22-scale… direction of any instrument correction cannot rescue
GO: A770 needs FLOPS_meas ≤ 8.35e9 to reach H=2.0 (measured 8.66e10, 10.4×
away), B60 needs ≤ 4.5e9 vs 7.41e10 (16.4× away) — instrument-grade
uncertainty (≲1 % cross-window) cannot span that. Kernel-vs-floor reading:
the pin recurrence already runs BELOW this two-constraint floor at s*
(T_gdn ≈ 1/22 floor on B60), i.e. **no ≥2× prefill headroom exists on either
device in the M-GDN-GATE sense.**

### 18.6 Companion faces (reported, never gate inputs) [F]

share_ctx = 48·T_gdn(2048)/5.383 s: **B60 0.0526 / A770 0.1297**; weighted
(7:3 placement) **0.0757 < 0.15 ⇒ ATTENTION-FLAG RECORDED** (even absent the
verdict, end-to-end prefill share is small). Full H(d,s) curves across S show
monotone decline from T=1 (B60 0.372/0.384, A770 0.681/0.710 — memory-dominant
at T=1, sub-1 regardless) — the decode-contrast face; no shape on either
device reaches H=1, let alone 2.0. `44_` §B3.3 counter-face: nothing observed
contradicting the recorded production anchor.

### 18.7 Instrument faces [F]

Sampler lifecycle: CRL3 overall=1 in ALL THREE windows (legs 10+14+14,
zero leak pre/post, zero escalation, accounting 0.036–0.063 % ≤ B,
ladder_advances=0). Determinism: S-1 med-pair gate PASS both devices;
cross-window T_gdn stability ≤ 2.3 % (A770 T=1) / typical ≤ 0.6 % at s*.
C-R3 verifier: ran in-window at W-1 (faces block) and W-2 (`--pair w1-gdn1`
stability block, `per-window H*` + `median H*` + VERDICT lines emitted as
authored). Single-process rule: journal `samplers=` faces + post-window ps =
0 gdn_micro / 0 sysman_sampler; one GPU process at a time throughout.

### 18.8 Boundary attestation (GC-RUN-2)

GPU commands ONLY inside the three authored windows via `sg render -c bash
<script>` (as-authored; zero edits — all shas re-verified identical AFTER the
runs), plus the authorized pre/post observation faces (sysmanprobe/sycl-ls/ps,
mirroring the 2026-12-14 pre-flight precedent). Service never signaled
(inactive before/after); zero external tenants pre+post (idle faces exact);
C-02 read-only untouched; b003 FROZEN untouched; decfa1 untouched; pin clone
read-only porcelain **0**; NO commits anywhere; NO source/script/binary change
the whole act (binary `a03e0984…` unchanged post-runs; execution is its only
use); KEY CHANNEL ONLY (C-06 held); sudo none. Envelope: **57 s this act
(0.95 min); cumulative 1.22/150 GPU-min; 148.78 unused; period honored**
(early completion per owner: campaign done, STOP before deadline — unused
budget is not re-purposed). Host writes: evidence/ (+ legs/, logs/ run faces,
gc_run2_evidence.tgz, GC_RUN2_FILE_HASHES.txt), MANIFEST note 8 (`d7249a27…`
⇒ `e3c61cbf…`, both sides). Workspace: evidence + legs + logs mirrors
(226/226 sha-verified), this §18, ONE ledger bullet. Budget rows untouched.

### 18.9 Verdict face + next actor

**RECORDED-NOT-GO** — `H* (s*=2048) = 0.0447 (B60) / 0.1289 (A770)`, both
< 1.5, measured grade, both windows agreeing; C-R3-valid; closes candidate 2
(the GDN prefill-headroom hypothesis) with full attribution data; ends ONE
hypothesis, not the campaign (§E stop-rule-3 form). The A770 instrument
history is fully resolved: MEASUREMENT-NOT-YET-ESTABLISHED → **ESTABLISHED**
(this act; d1-bw/d1-fl REAL, f32 instrument sound on both devices). No GO
path exists at the pre-registered bar without a gate redefinition — OWNER-ONLY
act. **NEXT DECISION: OWNER** (close candidate 2 vs. redefine gate vs. other;
GDN-2 drafting remains unauthorized). STOP.
