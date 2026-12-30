# S8-02 evidence — p008-probe build + acceptance arms (Arc)

**MEASUREMENT ONLY — NEVER MERGE — NEVER DEPLOY.** Evidence for the implementation of
packet-008 S8-02 on branch `p008-probe` (commit `9d4a7a986`, parent `p007-census2`@`54dfcb425`).

Layout:

* `arc_evidence/evid-B/` — build phase: `configure.log`, `build.log.gz` (raw 28 MB stays on
  Arc, see RAW-LOG-LOCATIONS), `version.txt` (`--version` under setvars, cwd=/home/opencode),
  `bin_identity_build.txt` (sha256: llama-server + libllama.so.1.1.0 + libggml-sycl.so.1.1.1),
  `neo_files_prebuild.txt`, `guard_server_running.txt` (production server procs = 0).
* `arc_evidence/evid-C/` — acceptance arms: `arms.log` (per-arm rc + NEO snapshots),
  per-arm stdout/stderr (`off1/2`, `bad3`, `bad4`, `ctrl5`, `on1`, `on2`, `onc0`), census
  TSVs (`ctrl53.tsv`, `on164.tsv`, `on264.tsv`), guards.
* `arc_evidence/unit-test-out.txt` — CPU offline core unit test on Arc (53 checks, PASS).
* `arc_evidence/golden-h53.txt` — census v2 header golden (from S7-03 `k108_decode_on.tsv`,
  produced by the p007census2 build 12988).
* `arc_evidence/phase{A,A2,B,B2,B3,B4,C,C2}-out.txt` — full transcripts of each Arc phase
  (final acceptance = B4 build + C2 arm suite, FAIL=0; earlier phases show the iterations).
* `scripts/s802_phase*.sh` — the exact Arc-side scripts executed (A was superseded by A2
  after the `cinttypes.h` include fix; B superseded by B2/B3 after the probe tensor-dim fix —
  all rotations are visible in the transcripts).

Key results (all PASS — see TASK-S8-02.md for the criterion-by-criterion mapping):

* ON header cols 1–53 byte-identical to golden; probe-OFF control header byte-identical;
  OFF arms emit zero census/probe output.
* fail-CLOSED: `GGML_SYCL_FA_PROBE=3|abc` → CONFIG ERROR + abort (rc=134) before any census
  file exists.
* NEO JIT cache 398 files / 731,680 kB invariant across build + ALL arms (zero new kernels).
* ON1: row1 TILE(9) dense, row2 sparse→DPAS-Xe2(1), n_kv_eff 2560 < n_kv 6000, sel_cap 2051,
  distinct digests, anom=0. ON2: mask rows 2/84/0 and 1/2051/0 exactly as predicted.
* bin identity (3 builds of the final source, `fbb62f8f6`/`52738b28a`/`9d4a7a986`):
  `1.1.0-dev (build 12989, commit <sha>)`;
  libllama.so.1.1.0 sha `f92408eef76f9441…c8910ff1` byte-identical across all three
  (amends touched only `p008_probe/` docs/probe, outside the compiled libs).

Reproduce: scripts in `scripts/` run against `/mnt/nvme/XeLlama.cpp/.packet002` on the Arc
host; the branch itself lives only in the nest repo worktree `wt-p008probe`.
