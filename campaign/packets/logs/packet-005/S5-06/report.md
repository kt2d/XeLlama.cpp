# S5-06 — Row dispatch: stage2 cherry-pick of upstream #32730 + full build (p005s2)

- Date: 2026-12-17 (UTC) | Executor: Implement Agent (S5-06, packet-005 step S5-06)
- Machine: Arc nest clone `/mnt/nvme/XeLlama.cpp/.packet002/repo` (branch `p005-xmx`)
- Inputs: stage1 tip `d54627ec77cd28559501e154f2e8a97f0add906c`; upstream `6e782a1e679bc9dcc1d9ea65b0f97baa97666008` (#32730)
- **Product commit (stage2 tip): `e2a32859139e80a43042838fe6f9cc8f7fdb6062`** — parent d54627ec7,
  `-x` trailer intact (cherry_pick_commit_msg.txt), 15 files +2145/−456; workspace `p005-xmx`
  fast-forward synced (workspace_sync.txt)
- GPU run: none (`--version` once, cwd=/home/opencode). Production llama-server inactive before/after
  (systemctl=inactive, pgrep=0). Shared tree HEAD 431b7ccf4 before/after (git read-only).
- Recovery incidents (add -A taint, untracked layout.hpp, link fail) — see recovery_log.txt.

## 1. Acceptance criteria measured (10_plan.md L232)

| # | Criterion | Result |
|---|---|---|
| 1 | cherry-pick `-x` of 6e782a1e6; IQ convert/mmvq/tests keep deletions (14-type revival = 0) | PASS — trailer in cherry_pick_commit_msg.txt; revival greps 0 (postpick_checks.txt): dropped-12 INSTANCE revival 0, trait-entry revival 0, convert.cpp IQ1/IQ2 case additions 0, mmvq main-switch IQ1/IQ2 cases 0, deleted-OP greps 0 |
| 2 | fused-gemm-esimd.cpp per design-memo ⑤ (no per-arch 1-TU split; A770 NW=8 kept) | PASS — `_ESIMD_NW` 0 tree-wide, fused-gemm-esimd-xe2.cpp absent; nm: NW16=2/NW8=2 for all 13 named type rows incl. half+bfloat16 (nm_stage2.txt) |
| 3 | Full build exit 0 (new dir p005s2) | PASS — attempt 2 after trait fix: exit 0 in 246 s, 0 errors, 15770 warnings (esimd.hpp 710 stable, xmx-compat.hpp 0, layout.hpp/fused-gemm* 0). Attempt 1 link-fail preserved (linkfail_attempt1*). JIT GGML_SYCL_DEVICE_ARCH=[<unset>], AOT-SG grep 0 |
| 4 | Bin identity | `--version`: `1.1.0-dev (build 12979, commit e2a328591)` (version.txt — build number matches rev-list 12979, graft healthy); libllama.so sha256 `7d2b269fa327252097566f8ff89f93e6e2089c4b547efa9b7ac4816967674aef`; libggml-sycl.so `48182c7a84ff…`; llama-server `27670ff0a9…` (bin_identity_build.txt) |
| 5 | nm evidence NW8/NW16 survival | PASS — grouped_gemm total 6127 (baseline/stage1 = 4409; growth from 3 adopted INSTANCE lines); mul_mat_vec_q_xmx=6 (CR-05-01 probe), mul_mat_vec_q_sg8=0, fattn sg8=48 (=stage1), reorder_q=982 (stage1 680), compile_commands XMX-TU=65 (CR-05-02) |

## 2. Review S5-05 ④ six carry items compliance

1. **Graft detector**: ran `git rev-list --count HEAD` immediately after the by-sha `--depth=2`
   fetch: 12978/0 boundaries → **no cut, no repair needed** (graft_check.txt). Post-commit and
   post-ref-cleanup counts 12979/0; build number 12979 confirms end-to-end.
2. **Deletion basis = upstream added INSTANCE lines** (not 論点D name list): measured 15 added
   lines at `:1765–:1779`; **dropped 12 / adopted 3** (q4_0, sycl::half, sycl::ext::oneapi::bfloat16).
   F-09's window (`:1765–:1778`) missed the bf16 line at `:1779` — adopted per 論点D survival set;
   match table in postpick_checks.txt.
3. **ggml-sycl.cpp hunk same policy as stage1**: single conflict block in the type-support switch;
   kept our surviving `case GGML_TYPE_IQ4_XS:` line, dropped added IQ2_XXS/XS/S + MXFP4 labels
   (conflict_raw.txt, applied_ggml-sycl.cpp.diff). F-08 re-measurement: conflicts were convert.cpp
   1 + mmvq.cpp 1 + tests 2 + ggml-sycl.cpp 1; **fused-gemm-esimd.cpp auto-merged clean** (F-08
   had predicted esimd.cpp hunks); one extra auto-merged tests line (IQ2_XXS in ragged-expert loop)
   was reverted to ours → tests file byte-identical to stage1 (diff 0 lines).
4. **nm probes fixed per CR-05-01/02**: `mul_mat_vec_q_xmx` = 6; NO find-based TU probe —
   compile_commands.json `-DGGML_SYCL_SUPPORT_XMX` count = 65; grouped_gemm kept as continuing
   counter (4409 → 6127).
5. **Stage2 bin handoff for S5-10**: p005s2 libllama.so sha256 `7d2b269f…4aef`
   (path `/mnt/nvme/XeLlama.cpp/.packet002/repo/p005s2/bin/libllama.so`), recorded in
   bin_identity_build.txt; predecessor shas unchanged (p005base `2e06be6a…daa13`,
   p005s1 `398088a0…cb037` — assets-after.txt re-verified after build).
6. **F-02 scope note for S5-07**: postpick_checks.txt lists per-file added-line mentions of dropped
   type names (dequantize.hpp 15, layout.hpp 39, fused-gemm.cpp 56, fused-gemm.hpp 19, etc.).
   These are inert upstream-shape template code (specializations/layouts for dropped types with no
   INSTANCE, no has<>-trait entry, no dispatch case in deleted-op switches). S5-07 should classify
   them as "inert adoption", not revival; runtime dispatch for dropped types is unchanged from
   stage1 (esimd gate now false → falls to the same non-esimd paths stage1 already took).

## 3. Graft/incident-free state facts

fetch.txt shows tag `b13093` was auto-followed by the fetch; deleted after the run (tag hygiene,
same as refs/research/p005-32730 deletion). research refs 0; tags back to 8843 (pre-existing).

## 4. Design arbitration (deviation from dry-run plan)

**has<>-trait drop (Phase A3)** — new, forced by linking. design-memo ⑤'s deletion side "INSTANCE
lines of dropped types don't return"; attempt 1 showed the same 12 types are *referenced* through
`ggml_sycl_grouped_gemm_esimd_has<>` (fused-gemm-esimd.hpp, auto-merged hunk adding exactly the
same 15 types) at fused-gemm.cpp:1170-1173/:1293. The trait is part of the same dispatch surface,
so the identical drop set was applied (12 dropped / 3 adopted; trait_after_fix.txt shows surviving
`:23-25`). `if constexpr` elides esimd calls for dropped types; `covered = has<type>` at :1293
reports them uncovered → joint_matrix fallback (behavior unchanged from stage1). Build is the
compile adjudicator: exit 0. Cherry-pick commit amended (message/-x trailer preserved);
980f9bbe→e2a328591; superseded commits unreachable.

Dry-run limitation lesson: a conflict-shape-only dry run cannot catch link-surface coupling;
stage2-style picks that wholesale-adopt auto-merged files need at least a link check before being
declared clean.

## 5. Environment / hygiene

- Build dir **p005s2 NEW**; p005s1/p005base untouched (asset sha guards in assets-after.txt match
  S5-04 handoffs exactly); no re-configure of old dirs.
- `set +u` guard around setvars.sh; JIT-only confirmed; service and shared tree untouched.
- Scripts archived in this directory (s506_phaseA.sh / A2 / A3 / B; A2 stored post-correction with
  path-scoped `git add` + 15-file guard comments).
