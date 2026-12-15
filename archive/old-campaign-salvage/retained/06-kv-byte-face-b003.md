# KV byte-face findings — TASK-B-003 (excerpts)

Source: `.workflow_doc/30_implement/TASK-B-003.md` §5, §r6.8, §r6.13, verbatim excerpts.

## 5. Results (written when runs land)

Faces per packet: `ref` (authoritative generator, identity record),
`asset` (campaign kernels on target GPU), `f0dev` (`ggml_set_rows` on the
pin libggml SYCL lane), `f0cpu` (same graph, CPU lane = x86-optimized
quantize face). 96 cells/device; byte-exact comparison; CSVs + window
logs copied to `xellama/bench/results/task-b-003/`.

### 5.0 W1 (superseded partial; main dataset valid, tie contaminated by r5 harness bug)

W1 (B60 full, 02:39:59→02:40:06Z UTC, rc=0, valid=1, binary `c63da35b…`):
- **main dataset** (gen_in seed 5000 amp 2.0): asset ≡ ref on ALL 24
  cells. f0dev ≡ f0cpu everywhere; both diverge from ref ONLY on q8_0
  rows≥4096 cells: 2 / 4 / 4 / 18 bytes (rows 4096×256, 4096×1024,
  16384×256, 16384×1024), classes `a` (exact-half ties in random data)
  + 1× `a'`-tagged per cell (composition-diff; see §5.4 forensics).
  q5_1 main: all faces byte-identical ALL cells.
- tie dataset results SUPERSEDED (r5 OOB fix); rerun under W1b.

### 5.1 Main matrix (dataset `main`; final runs W1b/W2)

Sources: `bg0_b60r.csv`, `bg0_a770.csv` (evidence dir; byte-identical
across devices — `diff` of all columns except the device label: EMPTY).

| face | q8_0 | q5_1 |
|---|---|---|
| asset | **0 mismatches, ALL 12 cells** | **0 mismatches, ALL 12 cells** |
| f0dev | 2 / 4 / 4 / 18 bytes (rows 4096×256, 4096×1024, 16384×256, 16384×1024; rows=1 cells 0) — classes `a` (exact-half) + exactly one `a'`-attributed byte per nonzero cell | **0 mismatches, ALL 12 cells** |
| f0cpu | **identical counts + classes + first-mm coords to f0dev in every cell** | 0 |

- Rates: max 18 / 17,825,792 bytes (1.0×10⁻⁶); zero for q8_0 rows=1 and
  for every q5_1 cell.
- First divergences (identical on both devices): `(424,1,by15)` and
  `(106,1,by15)`. Forensic (window log dump, r=424 b=1 by=15): d f16
  bytes EQUAL; ref qs `0x6d`=109 vs got `0x6c`=108 at
  `x·id = 108.5` exactly — ref `roundf` half-away vs pin `rint`
  half-to-even ⇒ class (a) confirmed in production-face data.
- `a'` forensic (r=928 b=4 by=17, both lanes): single qs byte ±1 where
  `cr_div(127,amax) != cr_div(1,cr_div(amax,127))` and the pin face's
  byte matches the `127/amax` composition exactly (`qp==got`) — pin
  id-composition divergence present in the main data domain (the sparse
  deterministic sweep found none; the RNG domain does).
- f0dev ≡ f0cpu byte-identical on ALL cells/devices ⇒ the two pin lanes
  are one face; a future P1 patch would have to cover both.

### 5.2 Tie/edge sub-probe (final runs; post r5 fix)

- **q8_0 class (a)**: divergence on every constructed tie block, counts
  exactly as pre-registered: 124 = 4 blk×31 (1×256); 434 = 14×31
  (1×1024); 444,416 / 1,777,664 = (blocks/32·14)×31 (4096×256,
  16384×256/1024). f0dev ≡ f0cpu; asset ≡ ref ⇒ pin-lane-only half-way
  rounding, 100% of exact-half elements, both devices, all exponent
  regimes {−2,−3,−4,−6,−10,−16,+3}.
- **q8_0 class (a′)**: deterministic sweep scanned 15,872 candidates,
  found 0 (composition equality holds on the swept lattice; main-data
  domain does contain divergences per §5.1 — sweep sparsity, recorded).
- **q5_1 class (c)**: qs/qh bytes = **0 mismatches in ALL cells** — the
  pin `fmin(x0,31.5f)`-clamp face is byte-identical to the ref trunc
  face at the exact-31.5 edge, the nextafter-above edge, the
  beyond-clamp construction, and across random data ⇒ clamp is a
  byte-level no-op on this contract (pre-registered expectation
  confirmed empirically).
- **f16 subnormal d edge (constructed side-effect, class `dm`)**: in
  tie cells only, 1 byte / 1024-blocks-per-scale of q5_1 d bytes differ
  — and there **asset ≡ f0dev ≡ f0cpu (0x0515) ≠ host-generator ref
  (0x0514)**: the three GPU/CPU quantize faces agree; the host
  generator's `sycl::half` conversion differs by 1 ulp in the subnormal
  f16 range (d < 2⁻¹⁴). Never reachable at production magnitudes (main
  dataset: 0 dm cells). Characterization note, not a pin-vs-ref pin
  divergence.
- Zero-block edge (d = 0): equal on all faces.

### 5.3 R1/R2 disposition (per `45_` §8.3 / `46_` §4.4)

**R2 — kernel patch route (P1). Determined, not inferred.**
F0-device-write ≠ authoritative `*_ref` bytes in 8 main-dataset q8_0
cells per device (rows ≥ 4096; classes (a) exact-half and (a′)
id-composition), plus 100% tie-block coverage in the mandatory
sub-probe; identical divergence on B60 and A770, and on both pin lanes
(device + CPU). q5_1 requires NO change (all cells byte-exact vs ref,
clamp is a no-op). Patch scope implication for the owner: **q8_0 write
face only** (rounding mode at exact halves + id composition), both pin
lanes; asset kernels already ≡ ref (no asset change; the `dm` subnormal
edge is a harness-generator characterization note). Patch execution is
NOT part of this dispatch (P-B8-④); disposition returned to owner.

## 6. Measurement-window records (P-B7)

## r6.8 AC4 performance face (BG-7) — RECORDED AS LOSS, all q8_0 cells

Windows `r6-ac4-{f0,f1off,f1on}-{b60,a770}` (one bench process each,
`--bench 15`: graph-compute median of 15 reps, 3 warmups; shapes rows
{1,128,4096} × ne00 {256,1024} × {q8_0,q5_1} × {SYCL,CPU} lanes).
Method: A/A = |F0 − F1off|/F0 (compiler-build noise upper estimate);
verdict per pre-registered rule (TIE inside A/A band, else direction of
measured delta). **Direction: knob-ON is SLOWER on every q8_0 cell,
both lanes, both devices. No win claimed. Face honest per AC4.**

| cell (B60)             | F0 | F1-off | F1-on | Δ on-vs-off |
|------------------------|----|--------|-------|-------------|
| q8_0 SYCL 4096×1024    | 99.1 µs | 87.1 | 2451.6 | **+2715 %** |
| q8_0 SYCL 4096×256     | 28.8 | 30.0 | 72.0 | +140 % |
| q8_0 SYCL 1×256        | 12.5 | 10.4 | 41.4 | +298 % |
| q8_0 CPU 4096×1024     | 155.3 | 162.7 | 3114.2 | **+1814 %** |
| q8_0 CPU 1×256         | 1.8 | 1.6 | 2.0 | +25 % |

A770 face matches (q8_0 SYCL 4096×1024: 141.2 → 367.7 = +166 %; q8_0

## r6.13 AC verdicts + disposition (record #9, P-B9-②)

| AC | Verdict | Face |
|----|---------|------|
| AC1 | **PASS** | F1 clean build rc=0 (tests-OFF deviation recorded); knob-OFF byte-identical to r5/F0 CSVs (both devices); anchors: tg TIE (+0.033 % < 0.17 %), pp +4.46 % = order artifact (F1 ≡ imp001 warm face), no regression, no perf claim. |
| AC2 | **PASS** | Integrated op bit-exact vs `*_ref`: q8_0 24/24 f0-cells/device, both lanes, both datasets; q5_1 unchanged (main bit-exact; tie face byte-identical to r5). |
| AC3 | **PASS** | rows {513,1024,2048,4097,16384}: knob-ON 0 mismatches, all cells, both devices/lanes; knob-OFF reproduces pin (10/10). |
| AC4 | **RECORDED — LOSS on all 24 q8_0 cells** (+25 % … +2715 %), q5_1 control TIE. Correctness knob, default OFF; no win claimed; perf parity is separate design space. |
| AC5 | **PASS** | Production HEAD `cbe28bb3c` + service inactive + oracle install mtimes untouched + fork diff = patch-only + zero git state changes + credentials clean. |
| AC6 | **PASS** | `--corrupt --fail-on-mismatch` → rc=7 (all 4 injected bytes detected, class b); control → rc=0. |

Constraints: q5_1 untouched (zero diff lines; byte-identity verified);
both pin lanes corrected & verified INDEPENDENTLY (per-cell f0dev vs
f0cpu rows); knob default-OFF (absence of env = vanilla, log-verified);
production never touched (C-02); BG-0 contract fully re-run incl.
mandatory tie sub-probe (constraint ⑤); P-B7 window discipline held
(every GPU process in an attested bounded window; runner logs
pre/post; zero foreign-consumer events; no auto-extension); STOP
conditions never triggered.

Disposition returned: **complete** — P1 q8_0 patch executed on both
pin lanes behind `XELLAMA_KVW_Q8_0`, full BG-0 byte contract green
knob-ON, pin byte face preserved exactly knob-OFF, performance face
recorded honestly as a loss (expected for exact-CR scalar math).
Follow-up candidates for the owner (NOT executed here): perf
re-engineering of the CR path (asset-kernel face already proved the
byte contract faster), loader-knob patch (P2, `45_` §3.1), and the
D3 manifest re-baseline covering r6's 25 new evidence files.
