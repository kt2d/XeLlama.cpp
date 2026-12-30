#!/bin/bash
# [TAG_P009] S9-09b pre-window: PRE_DECLARATION + snapshot + prod chain + guards + launch W4 batch (Arc; bash).
# Pattern follows s905/s906 (W1/W2, proven). PRE_DECLARATION is written BEFORE any GPU work.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
XFER=$P002/xfer-s909b
S909=$P002/p009-run/s909b
mkdir -p "$S909"
source "$XFER/s909b_lib.sh"
s909b_setvars

cat > "$S909/PRE_DECLARATION.txt" <<'EOF'
== packet-009 S9-09b / GPU window W4 PRE-DECLARATION (written before any GPU work) ==
Purpose: ablation ceiling fa@40k (PRIMARY; S9-08 selection, desk U_prod 23.4% >= 5%) + fa@short
  (REFERENCE arm; transcribed 5.15% keep per S9-08 §2 remains the operative reading, no gate rides
  on this arm) + base arms re-prove D2 canon (short ae691a6e.. / 40k d17ff43c..) + OFF inertness.
Instrument: Arc p009-ablate@98dc8b9aed54 (NEVER MERGE; p009-probe lineage; CR-S9-09C verdict=PASS).
  bin identity = 5-sha set (libggml-sycl f7cc82b0c2be..62e85); --version 12991@2449a2a23 NON-discriminating.
Arm order (base<->ablate pairs adjacent; short block first; 40k last):
  1 W4_b_short   base census-ON dflash short   expect ~35 s   (W2 W2_d_short wall 33 s)  D2 HARD short
  2 W4_fa_short  abl  census-ON dflash short   expect ~40-70 s (acceptance collapse -> more rounds)
  3 W4_off_short off  (no census) dflash short expect ~30 s   (inertness probe: no file, zero banner)
  4 W4_b_k40     base census-ON dflash k40     expect ~325 s  (W2 W2_d_k40 wall 323 s / ask 302 s) D2 HARD k40
  5 W4_fa_k40    abl  census-ON dflash k40     expect ~310-450 s (prefill unchanged ~290 s; rounds x~2.7,
                 shorter spans; PRIMARY ceiling leg)
Expected measured part ~15-17 min; window occupancy (declare..post-snapshot) 22-35 min
  (plan W4 band 25-50 min; window ledger cumulative 126.6 min + this <= ~35 -> ~162/115-200 min envelope).
Expected LONGEST SILENCE: ~5.0-6.0 min, inside the 40k ask segments (W2 measurement: 302 s base ask;
  fa arms add rounds but keep spans <= base). Declared cap 6 min per plan W4 row; an ask > 360 s is
  reported honestly as an over-run (R2 honest-report clause), NOT aborted mid-arm. In-run health check:
  monitor poller writes device-alive + L0 lines every 30 s INSIDE each ask (bounded epoch gap).
Per-arm caps (R3 retreat protocol): ask-phase hard caps short 300 s / 40k 720 s via timeout; LOAD phase
  cap = 360x2 s health loop. LOAD death = model contradiction = immediate window STOP (localize via
  census row count vs W2 canon). Mid-request cap hit on an ablate arm = rc=4 retreat (artifacts kept,
  window continues); on base/off arms = rc=2 window STOP. idx_topk/copy/gdn_conv/small are NOT maskable
  on this instrument (fail-CLOSED rc=134 by design) -> the two S7-06 R3 death modes are structurally
  unreachable here; fa survival = S7-06 field-proven ungated + B1-gated strict subset.
Band-straddle procedure (plan S9-09 acceptance / R4 precedent):
  - fa@40k is the GATE arm: if its ceiling median pair straddles 5% +/- 0.5pp, the measurement completes,
    then STOP further conclusions -> session report -> owner-wait.
  - fa@short is REFERENCE ONLY (pre-declared here): 5.15% transcribed keep remains operative; a straddle
    reading is relayed as a note, it does not gate or stop anything.
Firing audit (CR-S9-09C advisory C1 AND-formula; banner alone is NEVER evidence):
  per ablate arm: ask rc=0 AND census file exists AND >=1 row (abl_mask=32 AND abl_skip_fa>0)
  AND arming audit (every row before the first n_idx_topk>0 row has abl_skip_fa=0; first idx row
  row_kind=target seq>=12) AND cov_gap=0 all rows AND foreign skip classes zero.
  Armed banner "armed: mask=fa" exactly once = corroboration only.
C2 (advisory): P009_SKIP removed BY NAME on every launch (-u P009_SKIP); interlock also refuses co-mount.
C7: env per-command only; ENVU unsets P009_CPY_SPLIT/P009_SKIP/P007_ABLATE/P007_MEAS_MODE/P009_ABLATE;
  census path NEW per run (append-startup countermeasure). P007_* tripwire inherited (rc=134).
C4: production disk-bin re-hash remains permission-walled -> OWNER-REPORT GRADE + measurement-side
  mechanical chain (instrument 5-sha + greedy D2), re-disclosed at window head.
JIT: baseline 400/734272 files/KiB (CR §4-5). Run-pair JIT deltas are recorded with the note
  "kernel-cache compilation, NOT binary drift" (identity is the 5-sha set, checked per arm).
Production: llama-server INACTIVE (owner ruling: continuous release; no stop request needed);
  window never touches it; guards() read-only at pre, per-arm, post.
Analysis (desk, post-window): S7-06-compatible ceiling (round span median, per device, matched
  census-ON same window); rows with abl_skip_fa>0 read as non-FA; raw recount law; round
  normalization = row_kind target AND n_gdn==1 fingerprint over n_gdn>0 & n_gdn_replay>0 48-alignment.
EOF

say "pre-window snapshot"
{
  echo "== W4 pre-window snapshot utc=$(date -u +%FT%TZ) =="
  echo "svc=$(systemctl is-active llama-server.service 2>/dev/null) pgrep=$(pgrep -xc llama-server 2>/dev/null || echo 0) fuser=[$(fuser /dev/dri/* 2>/dev/null)]"
  echo "L0=$(python3 $L0TOOL 2>/dev/null | tail -1)"
  echo "instrument 5-sha (window head):"
  for f in llama-server libllama.so.1.1.0 libllama-common.so.1.1.0 libggml.so.1.1.1 libggml-sycl.so.1.1.1; do sha256sum "$BINDIR/$f"; done
  echo "canon53_header_sha=$(sha256sum "$CANON53" | cut -d' ' -f1)"
} > "$S909/pre_window_snapshot.txt"
cat "$S909/pre_window_snapshot.txt"
prod_chain_evidence "$S909"
guards
bin_check
[ -f "$CANON53" ] || { echo "FATAL canon53 missing"; exit 1; }
echo "$(date -u +%FT%TZ) S909b pre-window guards GREEN, launching W4 batch" >> "$TL"
echo "== launching batch (nohup) =="
cd "$XFER"
nohup bash "$XFER/s909b_batch_w4.sh" > "$S909/w4_master.log" 2>&1 &
echo "batch_pid=$! log=$S909/w4_master.log utc=$(date -u +%FT%TZ)"
