# p008-fa — packet-008 option 3: relaxed sparse-FA decode gate (S8-07)

**Branch policy: NEVER MERGE without an explicit owner ruling — promotion is
OWNER DECISION ONLY (plan D6).** (S8-02 wording adapted: `p008-probe` was
measurement-only and merge-forbidden outright; `p008-fa` is the implementation
candidate — the same marker discipline applies, but the exception path is a
post-gate owner ruling, not automation.)

Implements the S8-06 selected option (§S8-06 memo §4) with the S8-06C
Challenge corrections woven in (map #80 / `20_challenge.md` §S8-06 §3 items
1–3): env `GGML_SYCL_SPARSE_FA_QMAX` lets a short multi-row Q (DFlash verify,
rows 2..qmax) ride the EXISTING sparse-FA union/gather machinery instead of the
dense full-n_kv FA. New SYCL kernel sources: **0**. Default qmax = 1 keeps the
production behavior byte-exact (see non-interference below).

## 1. Spec table (env: GGML_SYCL_SPARSE_FA_QMAX, int, default 1 = OFF)

| q (=Q->ne[1]) | gather width PAD(q·2051+256,256) | ratio fire threshold 2·width | re-dispatched kernel class | note |
|---|---|---|---|---|
| 1 | 2,560 | 5,120 | B60 Xe2 / A770 sg8 | historical decode gate — unchanged formulas |
| 2 | 4,608 | 9,216 | A770 VEC (ACM+quant) / B60 Xe2 | memo §4 |
| 3 | 6,656 | 13,312 | A770 TILE (q≥3) / B60 Xe2 | **row added by S8-06C F-04** |
| 4 | 8,704 | 17,408 | A770 TILE / B60 Xe2 | memo §4 |
| ≥5 (≤8) | 10,752… | ≥21,504 | (class per fattn.cpp) | only reachable via explicit env; 9+/invalid → startup refused |

Gate (all conditions AND, `sparse_fa_q_gate` + existing shape gates):
`q ≤ qmax` ∧ (`q == 1` ∨ (`mask->ne[1] == q` ∧ `g_ggml_sycl_fa_onednn == 0`))
∧ `2·PAD(q·n_sel + margin, 256) ≤ n_kv` ∧ the unchanged
bias/shape/row-size gates. Short ctx (≤1,024) is structurally OFF (9× below
the q=2 threshold); production 40k (40,192) / 108k (109,312) fire for
q = 2..4.

**Fail-CLOSED**: unset/empty → 1; `"1".."8"` → value; anything else (`0`, `9`,
`-1`, `+2`, `02`, whitespace, non-numeric) prints `[SPARSE_FA_QMAX] CONFIG
ERROR` to stderr and aborts startup (`GGML_ABORT`, rc=134) — S8-02 ④ precedent.
Never a silent clamp.

## 2. Env-off non-interference (qmax = 1, the default) — desk argument

1. Gate: with qmax == 1, `sparse_fa_q_gate` returns ≥0 iff `q == 1` (unit-
   tested exhaustively incl. the combined firing sweep), i.e. the historical
   `Q->ne[1] != 1` test (ne[1] ≥ 1).
2. Entry: the removed `return false` after a non-applicable prefill attempt
   now falls through to the decode gate, which rejects every Q > 1 at qmax = 1
   — same control-flow outcome as before (S8-06C F-03 addendum verified this
   fall-through reading against the source).
3. Width: `sparse_fa_gather_width(1, n_sel, margin, 256)` is bit-identical to
   the old `GGML_PAD(n_sel + margin, 256)` (unit-tested identity).
4. Body: the union step and its pool allocation are gated on `Q->ne[1] > 1`,
   unreachable at qmax = 1; `compact_mask` still consumes `mask->data` directly
   for q == 1. The added debug field prints only under
   `GGML_SYCL_SPARSE_FA_DEBUG`.
5. Env site: one `getenv` + strict parse at init; when unset, zero log noise
   beyond the added `GGML_SYCL_SPARSE_FA_QMAX: 1` dump line (C5: makes the
   per-arm env value visible in server logs for conditions recording).

The runtime half of the D5-3 check (content_sha256 base-vs-OFF equality) runs
in S8-08's matched window per plan; the dispatch forbids GPU runs in S8-07.

## 3. D5 stance — OWNER-FINAL (2026-12-19 ruling; S8-06C F-01 binding)

Option 3 removes only zero-contribution rows (mask −INF) and keeps the
per-q kernel class unchanged, **but the summation ORDER inside online softmax
follows the gather permutation (`fetch_add`-unordered), so bit-identical is
NOT a design guarantee** — the decode-sha-stable precedent covers
same-code-run reproducibility, not gather-vs-dense order equality. This
paragraph + the gate-site comment in `fattn-sparse.cpp` are the declarative
record of where the residual LSB risk lives (gather permutation summation
order → late near-tie token flips; bounded observation: production decode has
ridden the same machinery with stable sha through S8-03/04). Owner-final
policy (the earlier "採否は TASK 申告" option set is CLOSED):

- **no tolerance declaration** (none is made anywhere in this branch);
- **S8-08 keeps the exact content_sha256 match discipline** (gate arm must
  equal the base arm's greedy sha);
- **a sha mismatch is neither an immediate NO-GO nor an immediate accept**:
  it is adjudicated by the pre-registered S8-08 in-window base-replay control
  (§5-1, F-02), which is the canonical mismatch triage procedure.

## 4. JIT desk estimate (plan S8-07 ②)

New kernel sources 0 → nothing new for AOT; JIT-relevant: the union kernel
(`sparse_fa_union_rows` lambda) has never executed at ≤108k production (prefill
branch gated out by the 132,096 threshold), so it is expected to be absent
from the 398-entry NEO cache ⇒ **+1 new JIT entry** on first ride
(compact/gather/re-dispatched TILE/VEC/Xe2 kernels already executed in
production decode/dense history; runtime widths are not JIT-cache keys).
Absorbed by the pre-registered warm run (§5-②), never in a measured round.

## 5. S8-08 procedure pre-registration (S8-06C items F-02/F-07)

1. **sha-mismatch control (canonical triage, owner-final 2026-12-19)**: a
   gate-arm greedy content_sha256 ≠ base is neither an immediate NO-GO nor an
   immediate accept. Position/judgement procedure: immediately re-run the BASE
   arm (env QMAX unset, same window, same binary) once more as an in-window
   control (S-09 procedure; ≥62k sha is a known unreliable instrument —
   packet-002 S-09 / result-003 注記(i)). Judgment:
   gate sha inside the base run-to-run sha set → instrument-noise report
   (stop-and-escalate, never auto-pass); gate sha outside → true mismatch →
   immediate stop (accuracy is outside adjudication).
2. **40k window head**: W3 starts with one non-measured warm run at 40k
   (absorbs the +1 JIT entry of §4 and first-gather page-in); additionally the
   sensitivity line already excludes the first round (median-primary, D3).
3. **OVERFLOW check ×1**: one short arm run with `GGML_SYCL_SPARSE_FA_DEBUG=1`
   (actual env name; the Challenge text's `GGML_SYCL_DEBUG_SPARSE_FA` is a
   misnomer — extern verified at `fattn-sparse.cpp:12`/`:518`): expect zero
   `OVERFLOW` markers on `[FA-SPARSE]` lines (union ≤ q·2051 + few slack vs
   buffer 8704 leaves ~500 head at q=4).

## 6. F-09 one-liner (branch overlay reading for the speed arms)

`p008-fa` (= campaign tip + this single commit) stays census/probe-free; the
**speed/accuracy measurement arms are cut as `p008-fa-meas` from
`p008-probe`@`9d4a7a986` (census v2 + FA probe lineage) with THIS commit
cherry-picked on top** (expect small conflicts: the probe hook `mark_sparse`
touches the same `fattn-sparse.cpp` and the probe extends `ggml-sycl.cpp`),
so base(env OFF) vs gate arms stay same-build in-window matched (plan D6: the
"p008-fa env OFF arm" is realized as the QMAX-unset arm on that build; census
+ probe OFF was measured neutral at 1.0006/1.0003 in S8-03/04). `p008-fa-meas`
is a measurement-only branch (NEVER MERGE inherits from the probe base).

## 7. Files

| file | role |
|---|---|
| `ggml/src/ggml-sycl/fattn-sparse-gate.hpp` (new) | pure gate/parse/width helpers — CPU-unit-testable, no ggml/sycl includes (S8-02 core-header pattern) |
| `ggml/src/ggml-sycl/fattn-sparse.cpp` | relaxed Q gate + q-scaled gather width + entry fall-through + multi-row union step + debug `q=` field |
| `ggml/src/ggml-sycl/ggml-sycl.cpp` | env global, fail-CLOSED parse in `ggml_check_sycl()`, env dump line |
| `p008_fa/test_s807_gate.cpp`, `p008_fa/build_test.sh` | CPU unit test (compile the exact header) + runner |

Usage: `bash p008_fa/build_test.sh [repo-or-build-dir] [outfile]` (exit 0 =
all checks pass; Arc g++ — this workspace has no C++ compiler, S8-02 lesson).
