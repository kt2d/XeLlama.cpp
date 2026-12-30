# TASK-B-DECFA-1 — evidence manifest (close 2026-12-14)

Task: DECFA-1 (Decode-path FA Cache-read Efficiency, step 1) — M1.0 build +
identity + smoke, M1.1 attribution window W-1. Executor session records
#27/#28 (living draft `30_implement/TASK-B-DECFA-1.md` §9–§14).
Verdict: **RECORDED-NOT-GO** (pre-registered gate, §6 M1.1) — see
`evidence/verdict_faces.txt` and draft §14.

## Root
- `fattn-qdec-tile.patch` — the frozen knob patch (working-tree diff of the
  pin clone; sha `9f3deba5…9f82f`, Code Review record #26 PASS, never
  committed).

## scripts/ (all executed from host `/mnt/nvme/.task003/decfa1/scripts/`)
- `build_f1.sh` — F1 knob build (configure face recorded, draft §10).
- `build_instruments.sh` — sampler rebuild (CPU-only).
- `build_harness.sh` — b005_decode rebuild against F1 install.
- `commonD.sh` — window library (C-R3 port of record-#16 `common16.sh`).
- `smoke_s1.sh` — S-1 smoke window (pre-declared separate ≤30-min window).
- `w1_main.sh` — W-1 attribution window (δ-face + need-arithmetic
  pre-declared in header BEFORE start).
- `dispface.sh`, `s3face.sh` — read-only dispatch/log face probes.
- `analyze.py`, `cfgcheck.py`, `drift.py`, `crl3_verify.py` — analysis
  tools (run on host `tools/py/`; `cfgcheck` = anchor JSON config-identity
  vs `47_` §12 face [PASS all four], `drift` = head/tail anchor drift
  bounds [PASS]).
- `w1report.sh`, `verdict_faces.sh`, `verdict2.sh` — window-report pulls.

## logs/
- `build-f1.log.gz` — full F1 build transcript (40 MB raw; configure line,
  333 compile lines, rc=0 faces; fork PRE==POST inside).
- `smoke-s1.out`, `w1.out` — window launcher stdout (tails).

## evidence/ (window artifacts, per-leg)
- `window_<W>.log` — window logs (`s1-smoke-decfa1-20261214`,
  `w1-decfa1-attr-20261214`): attestations, identity block (binary/model/
  fork/toolchain shas), need_guard lines, CRL3 PRECHECK/START/STOP,
  DET/I_OBSERVE lines, CRL3_VERIFY, ANCHOR_DRIFT, close line.
  Both windows `valid=1 reason=ok`.
- `journal_<W>.log` — 30 s co-run audit (foreign=none throughout;
  samplers-field).
- `<W>_registry` — C-R3 monotonic brackets (START/END per leg).
- `<W>_<leg>_sampler.csv` — per-leg sampler (S/M/H rows; accounting tail);
  `<W>_<leg>_procface.log` — /proc attribution face.
- `<W>_<leg>.log` / `.timeline` — measurement-leg stderr / STEP timeline
  (b005_decode face; `[FA-DISP]` dispatch rows live here for FA_DEBUG legs).
- `<W>_*_tokens.txt` — token streams (det legs = W0b ref match
  `0572e231…c346`; ab legs OFF/ON divergent — M1.2 territory, recorded).
- `<W>_anchor_*.json` — llama-bench `-o json` anchors (config-identity
  checked by `tools/py/cfgcheck.py` on host).
- `analyze_face.txt` — machine faces for both windows (dispatch histograms,
  step-wall medians, sampler min-free, token shas).
- `verdict_faces.txt` — D₁₃₁, δ (measured), slope/f_P, floor, O_gate_value.
- `crl3_verify_s1-smoke.txt`, `crl3_verify_w1-main.txt` — standalone
  C-R3 verifier transcripts (both `overall=1`, rc=0).
- `w0b_ref.sha` — determinism reference seed.

Host mirror: `/mnt/nvme/.task003/decfa1/{evidence,scripts,logs,tools,
build-f1,fork}` (fork remains pinned + frozen patch, zero commits).
`SHA256SUMS` covers every file in this tree (79 files, this manifest and
itself excluded).
