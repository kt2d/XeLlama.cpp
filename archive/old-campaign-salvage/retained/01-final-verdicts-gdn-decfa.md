# Final verdicts — GDN-1 / DECFA-1 (excerpt)

Source: `.workflow_doc/43_fallback_b_strategy.md` §9.23 (2026-12-15), verbatim excerpt. Premise: old campaign, UD-Q4_K_XL, q8_0-K/q5_1-V, no QSA, pin ab789a246.

## 9.23 OWNER FACE — GDN-1 ACCEPTED AS RECORDED-NOT-GO (CLOSED); DECFA-1 + GDN-1 NO-GOs FED BACK FOR NEXT-CANDIDATE SELECTION (2026-12-15, appended under owner act 2026-12-15; §9.1–§9.22 untouched; facts only, no candidate recommendation — the owner decides)

Owner act 2026-12-15 (GDN-1 formally accepted; verbatim clauses in map):
両デバイスの測定は成立しており性能 NO-GO として記録 / 2026-12-14 の A770
計器取得不能による STOP は測定未成立の履歴として別個に保持 / GDN-2 は
起案・実装ともに未承認 / 未使用 GPU 148.78 分は目的外転用せず未使用として
記録 / DECFA-1 と GDN-1 の NO-GO を Fallback-B 戦略記録へ還流し次の候補選定
に反映 / ソース変更・commit・追加 GPU 測定なし. Reflux faces:

1. **DECFA-1 — RECORDED-NOT-GO.** Gate value **O = −21.1 %** (below the
   pre-declared 0.05 floor; face:
   `xellama/bench/results/task-decfa-1/evidence/verdict_faces.txt`, line
   `O_gate_value=-0.2108`; B60 leg a structural no-op `O_B60=0.0`). The q8_0
   knob patch remains **UNCOMMITTED** (campaign boundary; nothing merged).
2. **GDN-1 — RECORDED-NOT-GO at MEASURED grade.** H*(s*=2048) = **0.0447
   (B60) / 0.1289 (A770)** — both devices, both windows (W-1/W-2 Δ ≤ 1.2 %),
   floors compute-dominant; margins to the 2.0 GO bar **10.4×/16.4×** in
   FLOPS-instrument terms (measurement-grade uncertainty cannot cross the
   bar; the pin recurrence already runs BELOW the two-constraint roofline
   floor at s*). Attribution: **device/kernel fact on BOTH devices —
   measurement ESTABLISHED** (C-R3/CRL3/determinism faces clean; instrument
   sound). Companion face: share_ctx weighted **0.0757 < 0.15 ⇒
   ATTENTION-FLAG** (even a fixed kernel would matter little end-to-end).
   Faces: `30_implement/TASK-B-GDN-1.md` §18; evidence bundle
   `gc_run2_evidence.tgz 9f5d6d2e…`, MANIFEST `e3c61cbf…`.
3. **PRESERVED SEPARATELY (owner-ordered distinction — do NOT merge records
   2 and 3 in reading):** the **2026-12-14 A770 instrument-unobtainability
   STOP** (`d1-bw rc=134 "Required aspect fp64 is not supported on the
   device"` — Xe-HPG has no fp64 aspect; f64-accumulator instrument design)
   is **MEASUREMENT-NOT-ESTABLISHED HISTORY**, not a performance verdict.
   It was superseded by the 2026-12-15 f32-instrument re-entry (I-1 → GC
   re-enactment), which ESTABLISHED the A770 measurement face. Faces:
   task-gdn-1 MANIFEST note 6 + S-1 bundle `7c04d0a2…` (history) vs.
   §18/note 8 (established).
4. **GC envelope final face: 1.22/150 GPU-min consumed; 148.78 recorded
   UNUSED — not re-purposed** (owner order); period honored (concluded
   2026-12-15, expires 2026-12-16T23:23Z); no extension/re-window/extra
   measurement used.
5. **GDN-2: NOT authorized — neither drafting nor implementation** (a GO
   would only have made a packet draft-eligible; there is no GO).
6. **Owner's open choice at this node (both listed, neither endorsed by this
   reflux):** (a) candidate-3 decode-floor microbench → packetize; (b)
   Fallback-B generation closure (carrying the Class-A/B kernel-asset
   harvest forward without further candidate probes).

Reading for next-candidate selection (facts restated, no recommendation):
two consecutive headroom-class probes (DECFA-1 KV-quant step-share, GDN-1
prefill-headroom) both closed NO-GO at measured grade on this dual-Arc
target; the cheap-optimization hypothesis space on the current production
graph is thinning per evidence, while the asset-harvest deliverables of the
generation remain intact.
