# DECFA-1 measurement + verdict (excerpt)

Source: `.workflow_doc/30_implement/TASK-B-DECFA-1.md` §13–§15, verbatim excerpt.

### §13 W-1 attribution window (M1.1) — window `w1-decfa1-attr-20261214`

Cap 5400 s (declared need-sum 5290 s in script header BEFORE start);
actual **4372 s**; launched 03:52:43Z, closed 05:05:36Z `valid=1 reason=ok`.
Pre+post attest PASS (foreign=none, service inactive, idle face exact
23.8634/15.8913 GiB restored at post). C-R3: `CRL3_VERIFY … legs=9
journal_lines=145 prepost=1 journal=1 accounting=1 face=1 containment=1
ladder_advances=0 overall=1 rc=0`; per-leg accounting 0.0371–0.0563 %
≤ B = 0.17 %. Anchors (b005 face, `-r 2`): pp131 head 380.329 / tail
380.481 t/s; tg131 head 5.165794 / tail 5.164573 t/s (recorded `47_` §12
anchors 380.448 / 5.162 — same face to ≈0.03 %); `ANCHOR_DRIFT pp=0.0401 %
tg=0.0236 % PASS`. Determinism leg: token SHA = W0b-ref (quiet face) PASS.

Faces (`evidence/analyze_face.txt`, `evidence/verdict_faces.txt`):
- **D₁₃₁ = 193.626 ms** (median of reciprocals of the four same-window
  tg131 samples; anchor-valid).
- Identity observation at measured depths (FA_DEBUG; timeline leg tags
  `sl16`/`sl65`/`aboff`/`abon`): sl16 `n_kv=16640`, sl65 `n_kv=65792`, ab
  legs `n_kv=131328` — all `% 256 == 0` at every step; OFF arms 16 TILE +
  16 VEC per step strict alternation (aboff 3456 VEC rows, 3456 TILE rows,
  224 ONEDNN prefill rows; 216 decode steps × 16 exact); abon 6912 TILE
  (all), no VEC rows. Condition (i) holds at 16K/65K/131K on the non-BMG
  device (kernels line: OFF `['ONEDNN','TILE','VEC']` vs ON
  `['ONEDNN','TILE']`).
- Slope (b005_decode medians, knob-OFF): 71.601 / 123.977 / 193.979 ms at
  16K/65K/131K; c = 1.0669e-3 ms/token (three-pair spread 0.24 % — linear
  to face precision); floor a = 54.12 ms (`48_` §B.3's ≈55 ms face
  confirmed); **f_P = 0.7209** (context-proportional share of the 131K
  step; FA-class upper face — decode has no other ∝n_kv term).
- δ measured face (declared knob-flip A/B, §12): **δ_A770 = 1 −
  250.697/193.979 = −0.2924** (ON/TILE 29.2 % SLOWER; n=200 each after
  16-step warmup; p05/med/p95: OFF 193.661/193.979/194.457, ON
  250.012/250.697/264.390 — distributions disjoint).
  **O_gate_value = f_P × δ = −0.2108**; direct step-delta share = −29.2 %
  of the step (D₁₃₁-consistent: aboff median 193.98 vs D₁₃₁ 193.63,
  0.2 %). O_B60 = 0 (structural no-op, §2.3 [F] face).
- VRAM: ON-arm A770 min-free dip 6.823 vs OFF 6.897 GiB (≈+76 MB — the
  TILE F16 conversion scratch, `25_` §2.2 reservation face, observed);
  no REFUSE/instability; idle face restored post-window.
- Cross-window consistency: aboff 131K step median 193.98 ms vs b005
  recorded 194.07–194.10 (r16 windows) — 0.05 %.
- ab-leg token faces OFF ≠ ON (`8cc3ba35e822f06e…` vs `fad047dd1b28d27b…`,
  2 tokens each) — recorded as observation (different math ⇒ different
  logits expected); correctness adjudication is M1.2's gate, not
  consumed here.

### §14 M1.1 VERDICT (pre-registered gates, `25_` §6 M1.1) — **RECORDED-NOT-GO**

Gate inputs (all measured, same-window; grade = measured device face, not
estimate-grade): (i) identity — **PASS** (VEC-route quantized-decode
traffic observed on the validated A770 at 16K/65K/131K, knob-OFF);
(ii) O_A770 = f_P × δ = **−0.2108 < 5 %** and O_B60 = 0 < 5 % ⇒ NO-GO arm
of the pre-registered rule (not gray: 5 % floor not met; not
condition-(i) mid-window close: (i) held, the full window ran).
Interpretation (mechanism, non-adjudicating): TILE on quantized decode at
production shape loses to VEC by ~29 % — per-call F16 pre-conversion of
K+V (`25_` §2.2, ≈170 MB R/W added per FA call at 131K × 16 layers) plus
GQA-6 folding only 2-of-6 (≈3× KV re-read amplification, §2.2 [F]) exceed
VEC's parallel-form deficit; the pin comment "keep VEC on untested archs"
is now empirically supported for `intel_gpu_acm_g10`. The H4 premise
("VEC-route traffic is the inefficiency worth routing away") is falsified
at step-1 fidelity: removing VEC routing costs throughput.
Per packet: M1.2/M1.3 NOT run (precondition GO unmet); W-2/W-3 NOT
consumed; next act proposed without self-dispatch (`48_` §C phase gate) —
candidates carried by `48_` §F: GDN chunked-prefill study (candidate 2)
or decode-floor microbench (candidate 3), owner's choice.

### §15 Close-out (record #28 final act)

- Budget: GPU consumed S-1 455 s + W-1 4372 s = **4827 s ≈ 80.5 min**
  (≤ 280 authorized; builds CPU-only, uncounted). Both windows closed
  inside declared caps; no extension; NO-GO ⇒ no further windows spent.
- Evidence: `xellama/bench/results/task-decfa-1/` (79 files + MANIFEST.md +
  SHA256SUMS this act) = workspace canonical; host mirror
  `/mnt/nvme/.task003/decfa1/evidence/` (+ scripts/, logs/, tools/).
- Boundaries: zero source change outside the frozen patch (fork status +
  diff sha identical PRE-build vs POST-close); zero git commits; b003 tree
  never read/written; `/mnt/nvme/llama.cpp` read-only reads only; service
  never signaled (observed inactive at every attest); no privilege use;
  no driver/OS/config change; host left idle (post attest: samplers=0,
  idle VRAM face exact, no procs).
- STOP-list check: no triggering item fired; the outcome IS the
  pre-registered NO-GO branch — recorded, reported, windows closed.
