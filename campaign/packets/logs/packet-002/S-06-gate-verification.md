# S-06 gate verification — packet-002 adoption gates (offline log audit)

- 実施: 2026-12-15 / S-06（Test Agent、`.workflow_doc/10_plan.md` §Task Breakdown S-06 行）
- 方式: read-only log audit of `campaign/packets/logs/packet-002/S-05-run/` + repo
  refs only. No GPU, no Arc host, no re-runs, production untouched. All counters
  below were **independently re-extracted** from the bundled raw logs (commands
  attached), not trusted from the harness verdict.
- Scope note: packet-002 adoption gates are 3 items (正確性一致 / CPU
  フォールバック消滅 / セッション総時間非悪化). Capacity/assert/etc. are S-05
  bundle-completeness items, reported as supplementary.

## Verdict summary

| # | Adoption gate (packet-002) | Verdict | Basis |
|---|---|---|---|
| 1 | 正確性一致 (greedy + needle 3腕) | **PASS** | 6/6 IDs byte-identical content sha256 across arms; needle code found in all 3 arms on both arms |
| 2 | CPU フォールバックが消えている | **PASS** (adjudicated — see §Gate 2) | fallback counters 320→0 (`supports_op ... -> false`), load warnings 2→0, fused SYCL executions 0→1664. compare.py's FAIL is a proxy-metric artifact, not counter-evidence |
| 3 | セッション総時間が悪化していない | **PASS** | 739.639 s → 718.780 s = −2.82% (limit +2.0%), incremental prefills included, acceptance/mean len recorded both arms |

All three gates determinable from the bundle; **no re-run window needed**.

---

## Gate 1 — accuracy agreement: PASS

- Greedy corpus (temp 0 — `ask.py` hardcodes `"temperature": 0`,
  `S-05-run/run/tools/ask.py:9,18`): 3/3 IDs identical full-length sha256.
- Needle 3 arms (early-short 4,119 / late-long 33,989 / early-long 33,989 =
  anomaly zone): both-arms agreement per packet wording (anomaly arm judged by
  agreement, not must-PASS — 10_plan R1). All 3 return exactly `KX-7391-QZ`
  (10 tokens), `needle_code_found=true` on both arms. (The 3 arms sharing one
  sha is expected: the completion is the needle code itself.)
- Mid-window checkpoint agrees: `window.out:36-42`
  `CHECK n_ids=6 diverging=0` → `ACCURACY CHECKPOINT PASS`.

Rationale log lines:
- `run/baseline/accuracy/summary.txt` + `run/after/accuracy/summary.txt` (6 RESULT lines each)
- `run/compare/verdict.txt:1-11` (6× AGREE, code presence 3× True/True)
- `window.out:36-43`

Re-extraction:
```sh
cd campaign/packets/logs/packet-002/S-05-run
grep -h RESULT run/*/accuracy/summary.txt            # 12 lines, sha per id
diff <(grep -ho 'sha=[0-9a-f]*' run/baseline/accuracy/summary.txt) \
     <(grep -ho 'sha=[0-9a-f]*' run/after/accuracy/summary.txt)   # empty = identical
grep -c '"needle_code_found": true' run/*/accuracy/requests.jsonl  # 3 and 3
```

## Gate 2 — CPU fallback gone: PASS (adjudication over compare.py's FAIL)

**Wording under adjudication.** packet-002 機序: "CPU フォールバック op 回数
before/after (`GGML_SYCL_DEBUG=1` の graph dump 等)"; 採用ゲート: "CPU
フォールバックが消えている"; 10_plan S-05 受理条件: "フォールバック回数
before>0→after=0". The gate asks about **CPU fallback events**, not about a
grep line count.

**Raw counters** (re-extracted by S-06 from the bundled raw `server.log.gz`;
identical to `run/mechanism_evidence.md`):

| metric | baseline | after |
|---|---|---|
| `op->op=TOP_K_MASK ... -> false` (supports-op probe FALSE = op not on SYCL = CPU fallback) | 320 | **0** |
| `op->op=TOP_K_MASK ... -> true` | 0 | 832 |
| `[SYCL][OP] call ggml_sycl_op_top_k_mask` (fused kernel executions) | 0 | 1664 |
| `resolve_fused_ops` warnings (`fused top-k mask not supported, set to disabled` + `assigned to device CPU (usually due to missing support)`) | 2 | 0 |

Semantics confirmed at source: `ggml_backend_sycl_device_supports_op` prints
`op->op=%s ... -> %s` per probe under `GGML_SYCL_DEBUG=1`
(`ggml/src/ggml-sycl/ggml-sycl.cpp:7773-7778`); `false` = scheduler runs the op
off-device. So **320 → 0 fallback events = exactly the gate wording
(before>0 → after=0)**, and the positive side is live: 1664 fused SYCL
executions where the baseline had none.

Workload identity of the two fallback runs (required for before/after to mean
anything): identical requests (`fb-short` pp 3,818 + `fb-append` pp 11,358,
seed 1234, `cache_prompt=false`, byte-identical outputs sha `8fa802daa868…`),
identical conditions headers except binary; core matmul histogram identical
(`ggml_sycl_mul_mat`=59496, `ggml_sycl_op_mul_mat`=30010,
`ggml_sycl_op_mul_mat_sycl`=17096 — `run/*/fallback/op_histogram.txt`).

**Why compare.py FAILs and why that does not counter-evidence the gate.**
The harness computes `topk_hits` as `grep -c 'top_k_mask|TOP_K_MASK'`
(`run-topk-mask-v3.sh:71,799` — FB_GREP = *any* TOP_K_MASK-related line) and
compare.py's mechanism gate is `hits1 == 0 and hits2 > 0`
(`run/tools/compare.py:89-94`). Line decomposition (S-06 zgrep):

- baseline 320 = 320× the `-> false` **decision** lines + 0 executions.
- after 3328 = 1664 execution lines + 832 `-> true` decision lines + 832
  `ggml_sycl_compute_forward: dst=indexer_sel-*, op=TOP_K_MASK` lines.

The predicate `hits1 == 0` is **unsatisfiable by construction on a correct
baseline**: under `GGML_SYCL_DEBUG=1`, an actually-falling-back op necessarily
emits `-> false` probe lines, so a working baseline always has hits1 > 0.
compare.py's own label ("SYCL top_k_mask op executions baseline=320")
misdescribes the counter — the execution count is 0 (op absent from the
`[SYCL][OP] call` histogram; `top_k_mask` appears only in after). The FAIL is a
wording artifact of the proxy metric; the packet gate wording is evidenced
PASS by the counters above. Cross-check of internal consistency: net
`[SYCL][OP]` drop 298788−260516 = 38272 = Σ aux-op reductions (39936) − 1664
fused additions, all aux deltas exact multiples of 1664
(`run/mechanism_evidence.md` vs both `op_histogram.txt` — verified row by row).

**Adjudication: gate 2 = PASS.** The harness proxy (compare.py mechanism
predicate) is mis-specified and should be corrected before any harness reuse
— suggested fix in Notes. The pinned evidence bundle and the canonical
`campaign/run-topk-mask-v3.sh` (sha256 `84104ed0…`, verified equal to the
bundle copy) are left untouched by S-06.

Re-extraction:
```sh
cd campaign/packets/logs/packet-002/S-05-run/run
for arm in baseline after; do
  zgrep -c 'op->op=TOP_K_MASK.*-> *false' $arm/fallback/server.log.gz  # 320 / 0
  zgrep -c '\[SYCL\]\[OP\] call ggml_sycl_op_top_k_mask' $arm/fallback/server.log.gz  # 0 / 1664
  zgrep -c 'resolve_fused_ops' $arm/fallback/server.log.gz             # 2 / 0
done
grep top_k_mask */fallback/op_histogram.txt                            # absent / 1664
```

## Gate 3 — session total time not worse: PASS

- `run/baseline/session/session_summary.txt:6` `TOTAL_SESSION wall_s=739.639 n_requests=4`
- `run/after/session/session_summary.txt:6` `TOTAL_SESSION wall_s=718.780 n_requests=4`
- Δ = −2.82% against the +2.0% worse-limit (verdict.txt:15) — improvement, not
  regression. Session = initial prefill (61,961 tok, cache_n=0) + 3 incremental
  appends (cache_n 59,909/75,426/90,906 — incremental prefill evidence) + decode.
- acceptance / mean len recorded both arms (premise-sheet hard gate 3 / 既知事実
  "tok/s 比較は無効" rule satisfied), raw `acceptance_lines.txt`:
  baseline 0.59259/0.66667/0.79167/0.62963, mean len 2.74/3.00/3.38/2.89;
  after 0.61654/0.66667/0.95238/0.79167, mean len 2.82/3.00/3.86/3.38.
- Confounding direction (hand-off to S-07, not a gate issue): after-arm
  acceptance ≥ baseline on every step (139 accepted/205 generated vs
  134/213), and decodes are short (128+27×3 tok). The confounder favors the
  after arm, but the gate is one-sided ("not worse"): step0 alone (prefill-
  dominated, 351.3→342.8 s) already contributes −8.4 s of the −20.9 s total,
  so the non-worse verdict stands even if all acceptance luck were discounted
  from decode. S-07 owns the quantitative attribution (R2).

Re-extraction:
```sh
grep TOTAL_SESSION run/*/session/session_summary.txt
python3 -c 'print((718.780-739.639)/739.639*100)'  # -2.8204...
cat run/*/session/acceptance_lines.txt
```

## Supplementary (S-05 bundle completeness — not adoption gates)

- **Capacity**: slopes 17.0736/10.8080/1.0299 (baseline) vs 17.0740/10.8078/
  1.0304 (after) KiB/token at ub2048/1024/512 → unchanged, max |Δ| = 0.0005
  KiB/token (ub512), ~2000× below the 1.0 KiB/token moved-threshold → no
  sel-mask cut-out report triggered ("傾き不変が予想" satisfied). Note: README
  headline says "≤ 0.0002"; actual max is +0.0005 — cosmetic under-report,
  verdict unchanged. Absolute values not comparable to the premise-sheet
  single-B60 42.6/39.7/37.4 (instrument note in README; `vram_l0_audit.txt`
  confirms 2-GPU accounting, R5 load/stop VRAM samples present, VRAM returns
  to ~62 MB after each stop).
- **assert/UR**: 0 in all 12 server logs (`assert_ur.txt`).
- **Conditions headers**: 12/12 present with model, drafter, bin path +
  sha256, build_mode, KV `-ctk q8_0 -ctv q4_0`, `-sm tensor -ts 6,4`,
  `-b 4096 -ub {2048,1024,512}`, ctx 262144, checkpoints, DFlash
  (draft-dflash n-max 3 draft-ubatch 256 SYCL0), env 7 vars — hard gate 3 ✓.
  acceptance/mean len recorded in session phase as required.
- **Build mode**: both arms JIT (`GGML_SYCL_DEVICE_ARCH` unset), explicitly
  because S-01 was blocked; inter-arm comparison valid (D3), production AOT/JIT
  remains unconfirmed (R3) — S-08's 10行判定 must state build mode.
- **Window hygiene**: order D5 honored (baseline→after accuracy, mid-window
  checkpoint, fallback as separate `GGML_SYCL_DEBUG=1` runs per D4); all
  phases rc=0; start gated on "llama-server confirmed not running"
  (`window.out:1`); the two `window.out.failed*` launches are model-file
  permission errors (10:52Z, pre-owner-chmod) — environmental, not harness
  failures. Window 11:13:18Z→12:34:31Z = 81m13s; longest silence ≈ 351 s
  (session step0).

## Notes / handoffs

1. **Harness fix (no evidence touched):** compare.py mechanism gate
   `hits1 == 0` (`run/tools/compare.py:91`) can never pass a correct baseline.
   Replace the metric with `[SYCL][OP] call ggml_sycl_op_top_k_mask`
   execution counts (expected 0→>0), or with the `-> false` fallback count
   (>0→0). Fix in the canonical `campaign/run-topk-mask-v3.sh` only at S-08
   time (bundle and S-04 validation sha stay pinned).
2. `conditions.txt` line `git=campaign-2026-12@8099914ec` is a stale branch
   label (clone-side); 8099914ec..714a139ec differs only in campaign docs
   (`git diff --stat` = result-001 + premise-sheet), so the baseline binary's
   code tree is unaffected; arm identity rests on `bin_sha`
   (baseline 3047c467…, after d9874b05…) + notes (`bbase@714a139ec`,
   `bafter@9b26302a8`) — consistent with S-02/S-03.
3. Production restart after window end (S-05 acceptance tail) is not evidenced
   in the bundle; per dispatch, the production server is currently stopped and
   awaiting its owner. Owner item, no bearing on the 3 gates.
4. S-07 (Challenge) inputs: acceptance/mean len step deltas favor the after
   arm (gate-3 attribution); 320→0 fallback decision-line counts come with an
   asymmetry vs 832 true-probes in after (probe caching; does not affect the
   >0→0 wording); F-01 (supports_op type-only gate, S-03 review) still applies.
5. S-06 re-ran no GPU work and requires none: all 3 adoption gates PASS from
   existing logs. Nothing here schedules or requests a window.
