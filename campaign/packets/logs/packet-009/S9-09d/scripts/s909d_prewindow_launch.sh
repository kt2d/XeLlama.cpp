#!/bin/bash
# [TAG_P009] S9-09d pre-window: PRE_DECLARATION + snapshot + prod chain + guards + launch W5 batch (Arc; bash).
# Pattern follows s909b_prewindow_launch.sh (W4, proven 2026-12-20). PRE_DECLARATION is written BEFORE
# any GPU work (first artifact of the window).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
XFER=$P002/xfer-s909d
S909=$P002/p009-run/s909d
mkdir -p "$S909"
source "$XFER/s909d_lib.sh"
s909d_setvars

cat > "$S909/PRE_DECLARATION.txt" <<'EOF'
== packet-009 S9-09d / GPU window W5 PRE-DECLARATION (written before any GPU work) ==
Purpose: ablation ceiling fa@108k (PRIMARY GATE arm; S9-09c FIRE decision = canonical run table in
  S9-09c/w5_decision.md §4.2). 2 arms, matched same-window, census-ON both:
  1 W5_b_k108   base census-ON dflash k108   D2 canon 108k HARD (a2433232ff18aa7c..f3df72, all 40 hex,
                S9-07-corrected) + matched-base leg for the ceiling. expect ~1030 s arm wall
                (W3 W3_d_k108 measured ask 1006.9 s / wall 1030 s; prefill ~1004.6 s dominates).
  2 W5_fa_k108  abl  census-ON dflash k108 + P009_ABLATE=fa   PRIMARY ceiling leg; output INVALID by
                design (greedy record only). expect ask ~1007-1012 s (prefill unchanged under ablation:
                pre-B1 rows unskippable + acceptance collapse shortens spans; W4 ablate<=base pattern).
  OFF arm NOT run: inertness closed in W4 on the SAME bin (ZERO code change since; w5_decision §4.2).
Instrument: Arc p009-ablate@98dc8b9aed54 (NEVER MERGE; p009-probe lineage; CR-S9-09C verdict=PASS;
  Arc-only, NEVER MERGE, no local ref). bin identity = 5-sha set (llama-server 3a4266ff../ libllama
  c5a7e9eb../ libllama-common c7b7508a../ libggml e9e8ebd4../ libggml-sycl f7cc82b0c2be..62e85);
  --version 12991@2449a2a23 NON-discriminating (corroboration only). Re-hashed at window head, every
  arm head, window tail; MISMATCH = immediate stop.
Fixture: s701-108k.txt sha a2324a90c3bb..ebcd02; npred=32 (S7-03/S9-07 verbatim); ask.py sha verified.
Env: env9 production premise (QMAX=4 etc.) per-command only (C7; ENVU tripwire unsets
  P009_CPY_SPLIT/P009_SKIP/P007_ABLATE/P007_MEAS_MODE/P009_ABLATE); census path NEW per run;
  P009_SKIP removed BY NAME (advisory C2); no P009_SKIP arm in the table.
Expected LONGEST SILENCE ~17 min (108k prefill; W3 real 1006.9 s = 16m47s inside census-ON ask).
  monitor() writes census rows + L0 lines every 30 s INSIDE each ask (+ 5 s vram poller) -> bounded
  epoch gap in evidence (R2 in-run health check; harness caps census-stall 600 s / silence alert
  1800 s / hard kill 2700 s, S9-07 proven values, none fired in W3).
Per-arm caps (R3 retreat protocol): ask-phase hard cap ASK_CAP_K108=1200 s via timeout (observed W3
  ask 1007 s + margin; honest-report if hit). LOAD phase cap = 720x2 s health loop (observed 14-16 s);
  LOAD death = model contradiction = immediate window STOP (localize via census row count vs W3 canon
  17,628 rows for this dflash shape). Mid-request cap hit on the ablate arm = rc=4 retreat (artifacts
  kept, window continues); on the base arm = rc=2 window STOP. idx_topk/copy/gdn_conv/small are NOT
  maskable on this instrument (fail-CLOSED rc=134) -> the two S7-06 R3 death modes are structurally
  unreachable; fa survival = S7-06/S9-09b field-proven + B1-gated strict subset.
Band-straddle procedure (plan S9-09 acceptance / R4 precedent; S9-09b precedent handling):
  - fa@108k is the GATE arm: if its ceiling median pair straddles 5% +/- 0.5pp, the measurement
    completes, then STOP further conclusions -> session report -> owner-wait. If clearly outside the
    band, state the verdict explicitly (above/below).
  - Expected residence (S9-09c scale estimate, declared BEFORE the window): ~13-20% territory
    (over-attribution-corrected U_prod prediction ~16%; raw share x 0.651 = 13.31%; W4 measured
    gradient 5.04 short -> 15.23 40k). Far from 5% on every basis in w5_decision §4.
Firing audit (CR-S9-09C advisory C1 AND-formula; banner alone is NEVER evidence) - computed TWICE:
  in-run (firing_signature.txt, python from raw TSV) + post-window INDEPENDENT recompute
  (s909d_ceiling.py section 2). Per ablate arm: ask rc=0 AND census file exists AND >=1 row
  (abl_mask=32 AND abl_skip_fa>0) AND arming audit (every row before the first n_idx_topk>0 row has
  abl_skip_fa=0; first idx row row_kind=target seq>=12) AND cov_gap=0 all rows AND foreign skip
  classes zero. Armed banner "armed: mask=fa" exactly once = corroboration only.
Base arm: census 53-col header == W2 canon BYTES (cmp vs canon53 sha 6c45b1f2..04737) + zero armed
  banner (instrument OFF inertness, in-window) + greedy D2 HARD MATCH (mismatch = STOP, retain).
C4: production disk-bin re-hash remains permission-walled -> OWNER-REPORT GRADE + measurement-side
  mechanical chain (instrument 5-sha + greedy D2), re-disclosed at window head.
JIT: baseline 400/734272 files/KiB (re-verified at dispatch pre-check; CR §4-5). Run-pair JIT deltas
  are recorded with the note "kernel-cache compilation, NOT binary drift" (identity is the 5-sha set,
  checked per arm). Emergency JIT pre-warm arm NOT planned (W4 ran the same bin short/40k with zero
  delta; if a >12 min post-load stall appeared we stop and report rather than silently extend).
Production: llama-server INACTIVE (owner ruling: continuous release; no stop request needed);
  window never touches it; guards() read-only at pre, per-arm, post.
Analysis (desk, post-window): ceiling = s706/s909b algorithm VERBATIM (round span median, per device,
  NEVER summed, matched census-ON same window; median primary + drop-first-span sensitivity + mean;
  raw recount law; round normalization = row_kind target AND n_gdn==1 AND n_gdn_replay==1 AND
  gdn_tokens_max<=4). Rows with abl_skip_fa>0 read as non-FA (host_us_fa drop IS the ablated cost).
  Result cross-checked against the S9-09c scale estimate (~13-20% region) and the fa gradient
  short 5.04 -> 40k 15.23 -> 108k (this window). VRAM: vram_poll 5 s + postload MOD lines (W3 verify
  peak 35,165.8 MiB sum, A770 min headroom 2.29 GiB = S8-04 band floor - watch, not a gate).
Window ledger: declared occupancy 35-55 min (plan W5 band; evidence-based center ~37-41 min:
  2 arms x ~17.2 min + pre/post + inter-arm 2-3 min). Envelope cumulative ~142.8 (W1 ~46 + W2 18.4 +
  W3 ~62.2 + W4 16.2) + W5 +35-55 -> 177.8-197.8 <= 200 fixed envelope (255 approval NOT reached,
  NOT needed). If actuals trend above the band mid-window -> honest report; a projected overrun of
  200 would STOP the window before launching the next arm.
EOF

say "pre-window snapshot"
{
  echo "== W5 pre-window snapshot utc=$(date -u +%FT%TZ) =="
  echo "svc=$(systemctl is-active llama-server.service 2>/dev/null) pgrep=$(pgrep -xc llama-server 2>/dev/null || echo 0) fuser=[$(fuser /dev/dri/* 2>/dev/null)]"
  echo "L0=$(python3 $L0TOOL 2>/dev/null | tail -1)"
  echo "instrument 5-sha (window head):"
  for f in llama-server libllama.so.1.1.0 libllama-common.so.1.1.0 libggml.so.1.1.1 libggml-sycl.so.1.1.1; do sha256sum "$BINDIR/$f"; done
  echo "canon53_header_sha=$(sha256sum "$CANON53" | cut -d' ' -f1)"
  echo "jit=$(neo_snap)"
} > "$S909/pre_window_snapshot.txt"
cat "$S909/pre_window_snapshot.txt"
prod_chain_evidence "$S909"
guards
bin_check
[ -f "$CANON53" ] || { echo "FATAL canon53 missing"; exit 1; }
echo "$(date -u +%FT%TZ) S909d pre-window guards GREEN, launching W5 batch" >> "$TL"
echo "== launching batch (nohup) =="
cd "$XFER"
nohup bash "$XFER/s909d_batch_w5.sh" > "$S909/w5_master.log" 2>&1 &
echo "batch_pid=$! log=$S909/w5_master.log utc=$(date -u +%FT%TZ)"
