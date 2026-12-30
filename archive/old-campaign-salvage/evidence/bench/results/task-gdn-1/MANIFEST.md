# TASK-B-GDN-1 evidence manifest — M0 authoring stage (will be superseded at close)

Mirror face: every file below is byte-identical at `/mnt/nvme/.task003/gdn1/`
(`src/`→src, `scripts/`→scripts, `evidence/`→evidence; verified this dispatch by
`sha256sum` on both sides).

## SHA256SUMS (workspace canonical)

    7bc9261d4eb34f635f525352886bb8eb9996cb19b43204f0fded2c0b7a80a7aa  evidence/gdn1-shapes-v1.md
    e91f9e7d1dcc25aab9584c61ad8b6a0d85fa2ea12aae726358c233e45854bb95  src/gdn_micro.cpp
    37231c7f1fd3ec143edd295470ac7ec65c39616446785d7ccbc62ecbc29c6ad5  src/gated_delta_net.cpp
    a8d00d9fa6b9274563c27ccd9619fc783f1b464a5557b01e6d261ce612f9d768  src/build_gdn1.sh
    dc7d9fbf8f647e7553fa24d16379b84176f44a9608b56cee911140e4fba34368  scripts/commonG.sh
    a7ce85a220d5c6e55387ad78abf71b2bc81077a38970acc5b81dde35be0dd10a  scripts/bw_sweep.sh
    d6e81fcae6facd8f24e43510acb2831c1d0eb57be25323a1a3adf4e14913dba4  scripts/paths.inc
    a8f1cc3d9432743a2608c943669a9de38609e62104fbdea6e91ae5968d44f256  scripts/s1_smoke.sh
    610a30fd976334cb43193232dcfdf94308aef65c77426c84af6fa3ec867fa0c7  scripts/w1_main.sh
    e8a4315d4a8e2e6f09ee66edd223d02663cde6cd1a6d8ec754370d2268dfcbac  scripts/w2_main.sh
    0689226e68ef3e0f5db655b323d4df28be6956ad0b32e2cc436b0a0efe9fed98  scripts/verdict_faces.py
    e4882076413cca042af06ba37691eba8aa08ef596ebcc59c15a84549483b5e0a  scripts/crl3_verify.py

Notes:
- `src/gated_delta_net.cpp` — PIN copy, byte-identical to the §2 anchor
  (`37231c7f…`, re-measured from the pin clone this dispatch at both ends); the
  compile-in unit per packet §5.2. NOT authored code.
- `scripts/crl3_verify.py` — copied UNMODIFIED from the record-#16 canonical face
  (`task-b-005/src16/crl3_verify.py`); cited tool, sha recorded here.
- Host-only artifacts (mirror): `tools/sysman_sampler.cpp`
  (`e5d852b0…` = canonical b005 source sha) + rebuilt `tools/sysman_sampler`
  (`99bee555…` = RECORDED face, bit-identical per `47_` §12.1 precedent,
  `BUILD_RC=0` line in this dispatch's record).

## Self-check — Code Review points mapping (§5.4)

| §5.4 point | where satisfied |
|---|---|
| (a) compiled GDN source byte-identical to pin | `src/gated_delta_net.cpp` sha above; `#include`-in in `src/gdn_micro.cpp` header; build re-check in `src/build_gdn1.sh` (checks clone face AND copy face vs `37231c7f…`) |
| (b) no other pin/production source touched; no production linkage | only the pin copy taken (read-only); `build_gdn1.sh` links only `$G/build/ggml/` scratch libs + `ldd` proof recorded at build; `/mnt/nvme/llama.cpp` appears in NO compile/link line |
| (c) harness writes only under `gdn1/` + confined evidence | `gdn_micro.cpp` opens only `--out` (scripts pass `$E/…_micro.csv`); scripts write `$G` + `$E` only |
| (d) instruments honestly implement claimed footprints/mixes | §bw_copy rule mirrored exactly in `run_bwcopy` (region split + FMA consumption) and re-implemented identically in `verdict_faces.py:bw_rounded`; `flops_ref` naive dot kernel, `F=2N³` exact |
| (e) frozen shape set/instantiation match M0 observation | `evidence/gdn1-shapes-v1.md` (sha `800203fe…`, re-checked by `identity_block` in every window) |
| (f) no GPU-command side effects outside declared windows | this dispatch ran NO GPU command (attestation in the draft §7); harness/instruments execute only inside window legs |

## Judgment-call disclosures (DECFA-1 §6 honesty precedent)

1. **Stride face**: harness reproduces the production non-contiguous v view
   (`sv2=10240` from `conv_qkv_mix`, `ggml_cont_*` commented out at pin
   `qwen35.cpp:466–468`) rather than a convenient contiguous v. Same unique-byte
   footprint, production DRAM-touch pattern. q/k ARE contiguous (rms_norm output).
2. **Timing method**: synchronized wall per rep (queue-sync), not device-event
   pairs — documented in shapes-v1 §3; host launch overhead inside the span
   uniformly across all cells and instruments.
3. **`ggml_sycl_info()` TLS device index**: the pinned launch reads warp_size via
   the backend TLS index (default 0 in a standalone process). 32 on BOTH devices,
   so launch math is identical either way; disclosed in `gdn_micro.cpp` comment.
4. **bw instrument write mix at 0.40** for all sweep sizes (vs per-shape 37.8–49.9 %):
   max deviation 9.9 pp ≤ ±10 pp rule; c1 (decode, 49.9 %) is the tight case and is
   report-only, never gated. Rule pre-declared in shapes-v1.
5. **K=1 face adopted for gating** (frozen §6.1 state term + recorded `n_rs_seq=0`
   campaign faces). The MTP server face (K=5, keep_rs=true) is disclosed in
   shapes-v1 §1 as a NOT-gated face; adopting it would be an owner act.
6. **Shared-library interposition** (linkage): the harness TU and `libggml-sycl.so`
   both define the pin's non-static entry points (byte-identical bodies from the
   same source); the measured `static` launch in the harness TU is not exported and
   cannot be interposed. Build script notes it for the reviewer.
7. **Shape-sweep order permutation** `(512,1,2048,128,32)` is fixed by the W-1
   header declaration (not cryptographically rolled); reversal for W-2 stated.
8. **Fused-cache state face (pre-CR self-review refinement)**: initial authoring
   assumed the dst-tail state face (`cache == nullptr`); source observation during
   self-review established that graph fusion MATCHES at the campaign K=1 face
   (`delta-net-base.cpp:35–53,110–118` + `ggml-sycl.cpp:6631–6697` +
   `n_embd_s = ssm_d_state·ssm_d_inner = 786,432`, `llama-hparams.cpp:271`), so
   the harness was switched to the production fused face (dedicated state-row
   buffer, `slot_stride=0`; `stateface=fused_cache` stamped in every leg CSV
   header). Byte counts unchanged ⇒ frozen B(s)/F(s) tables unchanged. The full
   chain is frozen in `gdn1-shapes-v1.md` [U-7] (revision sha `7bc9261d…`).
   Reviewer note: if a future pin removes the fusion matcher, the fallback face
   is byte-identical except the state-write base — re-observe at that pin.

---

## Erratum — CR-GDN1-01 (dated 2026-12-14, record #33 build-act dispatch; CR-authorized documentation write)

- CR-GDN1-01 (MINOR, `40_code_review.md` GDN-1 round, record #32): the §5.4e
  table row (L41) cites the frozen shapes-doc sha as `800203fe…` — INCORRECT.
  The frozen face is `7bc9261d4eb34f635f525352886bb8eb9996cb19b43204f0fded2c0b7a80a7aa`
  — as stated by THIS file's own SHA256SUMS (L9), its revision line (L76),
  `scripts/commonG.sh:27` (`FROZEN_SHAS`), and the host+mirror file hashes
  re-measured at record #33 PRE-VERIFY. L41 is deliberately left UNEDITED
  (append-only audit trail); this note is the disposition CR recommended.
- This append changes MANIFEST sha from the CR re-echo face `513a06ba…`;
  the post-erratum sha is recorded in `30_implement/TASK-B-GDN-1.md` §8.5.
- Same-dispatch build-act face: `src/build_gdn1.sh` was executed as authored
  and FAILED at the harness compile step (build-script include/link path
  defect — sources untouched, verbatim record in the GB report §8.2); the
  §5.4 mapping rows above otherwise stand unchanged.

## Erratum — SHA256SUMS staleness note (dated 2026-12-14, record #33 continuation fix act)

- Two table rows above are now STALE (rows left UNEDITED — append-only):
    src/build_gdn1.sh   table face a8d00d9f… -> current 449695a4a756a413698a0a53bef0cc4e4a966dff67cbe09d54e70b0397e3e85b
    scripts/commonG.sh  table face dc7d9fbf… -> current 1b664b4db36a107f6d570d634a5c78d9bdb1b1efa6433294f6625ec97e580671
- Reason: build-invocation script fixes D-a/D-b/D-c + rc-pipefail after the
  Stage-B build failure (defect record draft §8.2; diffs + rationale §9). These
  two script faces are PENDING CR RE-LOOK; nothing was rebuilt in that act.
- All other table rows remain CURRENT (host+mirror byte-identical re-verified
  after the fix act); no source/kernel/shapes/window-semantics file changed.

## Staleness note 2 (2026-12-14, fix act 2, record #33 lineage, pre-CR-round-4)

The SHA256SUMS rows above for exactly these two files are stale BY DESIGN (rows
left unedited for auditability; full diffs + per-defect rationale in draft §11):
- src/build_gdn1.sh: 449695a4a756a413698a0a53bef0cc4e4a966dff67cbe09d54e70b0397e3e85b -> 00ed312accd4d2287a246f77c0524264c0ed8da72d0c13e5016e0a093ba42949 (D-e: harness compile-line -D definitions mirror + -isystem $MKLROOT/include; build-invocation only)
- src/gdn_micro.cpp: e91f9e7d1dcc25aab9584c61ad8b6a0d85fa2ea12aae726358c233e45854bb95 -> ec985411a56984773b3646b1dfa4f39823893c320f3cb5c2adee6f2d8bb8f93b (D-f: file-scope 16 B float4 type + two static_asserts ONLY; timed-region lines byte-unchanged; full-file re-review required at CR round 4)
All other rows remain accurate (re-echoed this act). Superseded-by: the post-CR-round-4
build re-echo will record the authoritative post-PASS faces.

## Note 3 — CR-GDN1-09 reference erratum (dated 2026-12-14, record #33 lineage, re-run-3 act; CR-ordered documentation write)

Row-annotation by reference ONLY (no SHA256SUMS row above edited or re-hashed):
- `evidence/gdn1-shapes-v1.md`: the frozen observation "(32,2,1)" (launch block) is SUPERSEDED — the ggml production launch face is (16,2,1) (compile-time GGML_SYCL_WARP_SIZE=16; runtime field written `= WARP_SIZE` only, ggml-sycl.cpp:258; cmake =32 arm dead on GGML_SYCL_TARGET=INTEL). THE FILE ITSELF IS BYTE-UNTOUCHED (7bc9261d4eb34f63... re-echoed this act); the dated erratum text lives in draft section 12.4.
- Also on this act: `logs/build_rerun3.log` sha256 26d7f3359ebc0b565aee2abec5829f81aeea737c4257422a29b2f96194df26ce (3rd compile failure, D-g; STOP-verbatim; draft section 12).
No file face in the SHA256SUMS list changed on this act.

## Staleness note 4 (2026-12-14, act 3 D-g fix, record #33 lineage, pre-CR-round-5)

The SHA256SUMS row for exactly ONE file is stale BY DESIGN (rows unedited; full
diff + determinism analysis in draft section 13; owner-bounded continue approval,
map record #36 lineage):
- src/gdn_micro.cpp: listed e91f9e7d1dcc25aa...; interim face (fix act 2, see note 2) ec985411a5698477...; ACT-3 face 424f3636f32ee3228aa449a783f138947fa01c7872c922d1a5462ea67ca806e0 (D-g group-reduce fix, bw_copy once() region only; reverse-reconstruction proof: stripping the recorded diff restores ec985411... exactly).
All other rows accurate (re-echoed this act). Superseded-by: post-CR-round-5 build re-echo.

## Staleness note 5 (2026-12-14, fix 5 + re-run 5 SUCCESS, record #33 lineage, CR round 6 ratified)

The SHA256SUMS row for exactly ONE listed file is stale BY DESIGN (rows unedited;
draft section 15; CR round 6 = map record #38):
- src/build_gdn1.sh: listed e91f9e7d1dcc25aa...; interim faces (fix act 2 note 2): 00ed312a...; FIX-5 face a54e29917d530eaae3651552ef6c72b3e410af2c7f5fbf6dd9d687cd16ce30c0 (ONE token added to the link line: '-l:libggml-base.so' immediately after '-l:libggml.so'; 90 ln; reviewer-ratified sha EXACT; one-line diff = sole change, reverse-strip proven at CR round 6).
SUCCESS-BUILD artifact faces (new files, not listed rows; full log logs/build_rerun5.log 145 ln sha c03875cfa0f4933728ad8cc75f1718e238ca6585af1b287c273b151386c35e81; script tee-record build/BUILD_RECORD.txt sha 5cc3bf26f1688cd862c0ed5d6f77f02993457152848b3342982c956c867600c2):
- build/gdn_micro 51da6d074a32cbf3b34aecccf292f190bf624142cb436e322f968798a5cbf9c8
- build/ggml/bin/libggml-base.so.1.0.0 81dcb145ccfe22275542cb94c4db7d06fbfbad80e313f2c9fe9e53dfad1b9671 (CR round 6 advisory A1 hand-record)
- build/ggml/bin/libggml-sycl.so fda92ca1e8c98b1bb2529fddf264c2ae17cc7473aa34a2cd75afae84f53e8e7e (cached from stage B1; unchanged)
- build/BUILD_RECORD.stageB1.txt 77238b4d... INTACT (re-echoed pre-run).
src/gdn_micro.cpp remains 424f3636... (note 4 face = CR round 5 ratified; unchanged this act). All other rows accurate (re-echoed this act). Superseded-by: final GC-evidence close-out.

## Note 6 (2026-12-14, GC-RUN S-1 STOP, record #33 lineage; owner GC grant active)

GC window faces (append-only; no listed row edited):
- binary RUN face: build/gdn_micro 51da6d074a32cbf3b34aecccf292f190bf624142cb436e322f968798a5cbf9c8 (executed under S-1; scripts unchanged, all faces re-verified pre-flight)
- S-1 (s1-smoke-gdn1): launched 2026-12-14T23:23:24Z, window close 23:23:41Z, elapsed 16 s (cap 1800 s), **valid=0 — leg d1-bw rc=134: sycl::exception "Required aspect fp64 is not supported on the device" (A770; bw_copy f64-atomic instrument UNOBTAINABLE on A770)** => owner-mandated STOP; W-1/W-2 NOT executed. Envelope consumed 16 s (~0.27 min) of 150.
- logs/s1_run.log 3112a76024e7b7421750fe2cd0513066b7478e4e69f8f271ad11beb93ce88090 (47 ln)
- evidence/window_s1-smoke-gdn1.log 1a20fd3bab5e70444bbc05caa711caf34acb53065ed6868eb911a43eeb5a7304 (221 ln; DETERMINISM d0 dev=0.0483 PASS / d1 0.0080 PASS; CRL3_VERIFY overall=1 all-9-legs; CRL3_FINAL samplers=0)
- evidence tree (40 files incl. truncated d1-bw_micro.csv e3b0c442(EMPTY=abort face)) + legs/: per-file sha list at workspace evidence/GC_S1_FILE_HASHES.txt; full mirror tar sha 7c04d0a29cf10078dd62022aeac1471f496fd9b0d4f48ffa897271fc9268ffa6 (workspace-verified byte-identical, 50/50)
Full STOP-report: draft section 16. Next actor: OWNER (S-1 STOP-and-ask).

## Staleness note 7 (2026-12-15, INSTRUMENT-CHANGE act I-1 (f32 accumulator), record #33 lineage)

Owner act 2026-12-15 option (c) approved (instrument fix + CPU-only verification
ONLY; GPU re-entry = separate owner decision; GC residual budget 149.73 GPU-min,
deadline 2026-12-16T23:23Z UNconsumed by this act). SHA256SUMS rows stale BY
DESIGN for exactly ONE listed file (rows unedited; full faces draft section 17):
- src/gdn_micro.cpp: listed e91f9e7d...; history (notes 2/4): ec985411... then 424f3636... (CR round 5 ratified face); I-1 FACE 10fbf7e5e51dec4ba3c082de2060466f9cbf25e28407cc9a8534cc0e593424f9 (bw_copy accumulator double->float at 5 sites + comments; reverse-strip PROVEN: removing the recorded I-1 diff reconstructs 424f3636... EXACTLY; traffic/timings/structure UNCHANGED).
Post-I-1 CPU-only BUILD artifacts (compiled+linked, NEVER EXECUTED):
- build/gdn_micro a03e09841e5d1d9526a7d650ade8e8d4db2bf2c84a1f28ca8c32c9aaa8d40c5b (SUPERSEDES 51da6d07... which was the last S-1-RUN face; the new binary has ZERO execution history — GPU re-entry pending owner decision)
-- logs/build_instr_f32.log 1c98bc5cece0665e491f76407bb222249efc700c13208c8d0023b2bbc2ec5e43 (145 ln; MICRO_BUILD_RC=0/SCRIPT_RC=0; wall 12 s)
- build/probe_f32/: compile-only probe TU 40e4f26739ae2a193cd14a1811e19a091d05a4e43b980961f25098bf3ef52007, object 7715819093eea4fd784aa372da650a55c194fbdd92e8227b2140a0816be46e07 (never linked, never run; __spirv_AtomicFAddEXT face recorded)
build_gdn1.sh remains a54e2991... (UNCHANGED — I-1 forced no link-line change); window scripts/sampler/shapes ALL unchanged (re-echoed). Distinction recorded per owner order: A770 status = MEASUREMENT-NOT-YET-ESTABLISHED (instrument fp64 dependency), NOT a GDN-performance NO-GO.

## Note 8 (2026-12-15, GC-RUN-2 COMPLETE — owner GC RE-ENTRY grant, record #33 lineage; verdict RECORDED-NOT-GO)

GC re-entry executed on the CR-round-7-ratified instrument (harness `10fbf7e5…`,
binary `a03e0984…` RUN face, `build_gdn1.sh a54e2991…`; PRE-VERIFY all 17 faces
exact both sides; zero drift). ALL THREE WINDOWS PASSED as authored —
S-1 redo `valid=1` 14 s (d1-bw float-atomic-on-A770 **REAL**: `res=1.21311e-30`,
named residual CLOSED; DETERMINISM d0 0.0133 / d1 0.0166 PASS; CRL3 overall=1
10 legs); W-1 `valid=1` 22 s (14 legs CRL3 overall=1); W-2 `valid=1` 21 s
(14 legs CRL3 overall=1, `--pair w1` stability run). Verdict-tool faces:
median H* **B60 0.0447 / A770 0.1289** (s*=T2048, both floors compute-dominant)
=> **RECORDED-NOT-GO (NO-GO-first)**; share_ctx 0.0526/0.1297, weighted-7:3
0.0757 < 0.15 => ATTENTION-FLAG recorded. Full faces + H* arithmetic: draft
section 18. Envelope: this act 57 s (0.95 min); cumulative **1.22/150 GPU-min**;
period expires 2026-12-16T23:23Z — campaign concluded inside period, no overrun.
OBS-1 PRE-ENTRY NOTE acknowledged in-force (declared-convention GB/s vs carried
copy-BW ~4x gap = EXPECTED; no STOP taken on it).
New evidence files (not listed rows; per-file sha list `evidence/GC_RUN2_FILE_HASHES.txt`
`8a1efd5ba8358b7a79edbc8ce1bb0390cbe5038b74b526187019fb7d9e9280bc`, 226 files;
bundle `gc_run2_evidence.tgz` `9f5d6d2ed6638f5badfcc579d75b79ec1b1d0d9fece7288669cc03a4c94de925`
host + workspace sha-tied): logs `s1_run2.log f28ec1f5…` (28 ln), `w1_run.log
7b972aba…` (44 ln), `w2_run.log b84b627a…` (44 ln); window logs `0ebb1928…`
(241 ln) / `99d14f5c…` (323 ln) / `c3397bef…` (348 ln). NOTE: this re-enactment
re-inited the `s1-smoke-gdn1` evidence files IN PLACE (owner-directed S-1 re-run);
the 2026-12-14 STOP faces remain recorded history (note 6 + bundle `7c04d0a2…`).
Scripts/binary/libs/shapes ALL unchanged (re-echoed pre-flight); listed rows
untouched. Superseded-by: final GC-evidence close-out.
