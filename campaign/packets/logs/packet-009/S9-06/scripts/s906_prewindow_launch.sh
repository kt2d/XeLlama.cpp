#!/bin/bash
# [TAG_P009] S9-06 pre-window: declare + snapshot + launch W2 batch (Arc; bash).
# Pattern follows s905 (W1): pre-window guards recorded to file BEFORE launching.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
XFER=$P002/xfer-s906
S906=$P002/p009-run/s906
mkdir -p "$S906"
source "$XFER/s906_lib.sh"
s906_setvars

cat > "$S906/PRE_DECLARATION.txt" <<'EOF'
== packet-009 S9-06 / GPU window W2 PRE-DECLARATION (written before any GPU work) ==
Purpose: decomposition re-run short/40k x {verify(dflash), decode(nospec)} under QMAX=4 (env9),
         S7-02 arm set verbatim + OFF probes (perturbation-ratio legs) + W1 cross-check.
Arm order (ON/OFF pairs adjacent, short first; 40k arms last):
  1 W2_d_short   base dflash short canon    expect ~55 s   (W1 A0_short 52 s)
  2 OFF_d_short  off  dflash short recorded expect ~30 s
  3 W2_n_short   base nospec  short canon   expect ~35 s
  4 OFF_n_short  off  nospec  short recorded expect ~30 s
  5 W2_d_k40     base dflash k40 canon      expect ~335 s  (W1 A0_k40 324 s)
  6 OFF_d_k40    off  dflash k40 recorded   expect ~220 s  (S7-02 OFF wall 206 s)
  7 W2_n_k40     base nospec  k40 canon     expect ~320 s  (W1 K5A_nov_40k 311 s)
Expected total: GPU-measured part ~19-21 min; window occupancy (declare..post-snapshot) 22-28 min
  (plan W2 estimate 15-30 min; W1 used ~46 min of 115-200 envelope; cumulative after W2 <= 76 min).
Expected longest silence: ~5.0-5.5 min (40k ON-arm ask; W1 measurements 302/301 s), cap 6 min;
  OFF_d_k40 ~206 s is the second-longest. Any single silence > 6 min or total > 35 min = honest
  over-run report (no abort mid-arm unless guards trip).
Hang-class arms: NONE in W2 (no P009_SKIP, no probe/skip gate; trial budget n/a - unused).
D2 chain rule: greedy content sha MUST equal S7 genealogy on all 4 canon arms (short ae691a6e..,
  k40 d17ff43c..); any mismatch = HARD STOP of the batch, artifacts retained, no re-run before
  base-replay control triage, report to Row (D2/R4).
C2: no P009_SKIP on any arm (census-only measurement arms; declared in every conditions.txt).
C7: env per-command only; ENVU tripwires unset P009_CPY_SPLIT/P009_SKIP/P007_ABLATE/P007_MEAS_MODE
  on every launch; census path NEW per run.
C4: production disk-bin re-hash blocked by /home/kent permission wall (re-confirmed at W1 window
  head) -> OWNER-REPORT GRADE + measurement-side mechanical chain (instrument 5-sha + greedy D2).
Instrument identity discriminator = 5-sha set (7950c058/1dca5740/6e0e9609/4694aba6/3b28d033...),
  re-hashed at window head, every arm head, window tail. --version corroboration only.
EOF

say "pre-window snapshot"
{
  echo "== W2 pre-window snapshot utc=$(date -u +%FT%TZ) =="
  echo "svc=$(systemctl is-active llama-server.service 2>/dev/null) pgrep=$(pgrep -xc llama-server 2>/dev/null || echo 0) fuser=[$(fuser /dev/dri/* 2>/dev/null)]"
  echo "L0=$(python3 $L0TOOL 2>/dev/null | tail -1)"
} > "$S906/pre_window_snapshot.txt"
cat "$S906/pre_window_snapshot.txt"
prod_chain_evidence "$S906"
guards
modules
bin_check
ask_check
fixture_check "$FIXSHORT" "$FIXSHORT_SHA_EXPECT" >/dev/null && echo "fixture short OK"
fixture_check "$FIX40" "$FIX40_SHA_EXPECT" >/dev/null && echo "fixture k40 OK"
echo "$(date -u +%FT%TZ) S906 pre-window guards GREEN, launching batch" >> "$S906/timeline.txt"
nohup bash "$XFER/s906_batch_w2.sh" > "$S906/w2_master.log" 2>&1 &
echo "batch launched pid=$! -> $S906/w2_master.log"
