# src16 — RECORD #16 campaign scripts (C-R3, 47_ 16.3)

Scripts used for the 2026-12-12 record-#16 re-issue campaign on ryzen-5600.
- `common16.sh` — window library: P-B7 attest/identity/idle-baseline blocks,
  journal with `samplers=` + monotonic stamps, C-R3 per-leg sampler lifecycle
  (pre-start zero-count gate, spawn-before-bracket-stamp, EXIT-clean-stop with
  TERM->KILL escalation, /proc attribution face, accounting tail parse, budget
  B=0.17 % with one-advance ladder 100/5 -> 200/10 -> 500/25, EXIT-trap
  containment). No window vars clobbered at source time (record-#14 lesson).
- `crl3_verify.py` — deterministic window-close verifier (booleans prepost /
  journal / accounting / face / containment; envelope-core journal rule).
- `wh1_16.sh` (W1-W3, EXECUTED, valid=1 x3), `w7_16.sh`, `w8_16.sh` (NEVER
  EXECUTED - campaign stopped at W4).
- `wh3_16.sh.as_executed` — EXACT script executed for W4. Its close-guard line
  51 contained an executor defect: drift.py was invoked with path
  `${W}_anchor_tg131.json` (nonexistent; correct name
  `${W}_anchor_head_tg131.json`), so drift.py exited non-zero and the
  pre-registered guard (`|| window_abort_invalid anchor-drift`) fired without
  evaluating. Recorded close stands (valid=0); see 47_ record-#16 MEASUREMENT.
- `wh3_16.sh.fixed` — post-close one-word fix; NOT re-executed (no-replacement
  dispatch rule); copied post-fix for w7/w8 which were never executed.
- `dryrun16.sh` + `dryrun_output.txt` — pre-declaration non-slot dry run
  (scratch tree /tmp/opencode/task-b005/dry16): verify booleans all 1, legs
  0.0795-0.0833 % at face 100/5, W1 leak class reproduced and REFUSED
  (pre-start gate rc=40), containment cleared to 0.
- `r16_report.py` — read-only reporting-face extractor (anchor drift/
  cross-window comparison; no re-adjudication).
