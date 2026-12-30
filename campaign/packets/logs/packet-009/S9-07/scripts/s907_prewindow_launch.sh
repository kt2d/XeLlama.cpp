#!/bin/bash
# [TAG_P009] S9-07 pre-window: declare + snapshot + launch W3 batch (Arc; bash).
# Pattern follows s906/s905 (proven): pre-window guards recorded to file BEFORE launching.
# LESSON APPLIED (W2 blemish): every ssh-invoked step here is a FILE executed via `bash path.sh`
#   (no inline multi-line remote commands -> no dash variable-expansion failures).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
XFER=$P002/xfer-s907
S907=$P002/p009-run/s907
mkdir -p "$S907"
source "$XFER/s907_lib.sh"
s907_setvars

cat > "$S907/PRE_DECLARATION.txt" <<'EOF'
== packet-009 S9-07 / GPU window W3 PRE-DECLARATION (written before any GPU work) ==
Purpose: decomposition re-run 108k (fixture s701-108k.txt, 109,158 tok) under QMAX=4 (env9).
         S7-03 arm set verbatim: warm (NON-measurement) -> verify(dflash) -> decode(nospec)
         -> verify OFF (perturbation-ratio leg + 3rd inertness probe). 108k base genealogy is
         closed with the two census-ON canon arms (D2 chain extends to 108k this window).
Arm order (S7-03 verbatim; canon arms before the OFF arm so a mismatch stops before OFF cost):
  1 W3_warm     warm dflash census-OFF recorded   expect ~680 s  (S7-03 wall 663.1 s + load ~16 s)
  2 W3_d_k108   base dflash census-ON  canon      expect ~1030 s (S7-03 wall 1012.1 s + load)
  3 W3_n_k108   base nospec census-ON  canon      expect ~1000 s (S7-03 wall 980.4 s + load)
  4 OFF_d_k108  off  dflash census-OFF recorded   expect ~680 s  (S7-03 wall 663.2 s + load)
Expected total: GPU-measured part ~55-57 min; window occupancy (declare..post-snapshot) 56-70 min
  (plan W3 estimate 45-70 min; W1 ~46 + W2 ~18.4 used of 115-200 envelope; cumulative after W3
   ~120-133 min - within envelope. Any projected total > 200 min cumulative = STOP before launch).
Expected longest silence: ~16.9-17.2 min (census-ON 108k prefill request; S7-03 measured 1012.1 s
  and 980.4 s; prefill is QMAX-independent per S9-02 S6), declared cap 17.5 min.
  Any single silence > 17.5 min or window occupancy > 75 min = honest over-run report.
In-run abort rules (harness, unchanged from S7-03): census-ON rows-stalled 600 s kill / silence
  alert 1800 s (diagnostics, continue) / hard kill 2700 s. Expected: NONE fire.
Hang-class arms: NONE in W3 (no P009_SKIP, no probe/skip gate; trial budget n/a - unused).
D2 chain rule: greedy content sha MUST equal S7-03 108k genealogy a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72
  on both canon arms (W3_d_k108, W3_n_k108); any mismatch = HARD STOP of the batch, artifacts
  retained, no re-run before base-replay control triage, report to Row (D2/R4).
VRAM/load acceptance inputs (plan S9-07): per-arm load_s (timeline), 5 s VRAM poller per arm
  (vram_poll.tsv incl. per-card MOD lines), page cache before/mid/after, vram_postload.txt;
  desk-side cross-check vs S7-03 (peak 35.2 GiB/40 GB, headroom 2.3 GiB/card) and S8-04 band
  (2.29-2.35 GiB headroom).
C2: no P009_SKIP on any arm (census-only measurement arms; declared in every conditions.txt).
C7: env per-command only; ENVU tripwires unset P009_CPY_SPLIT/P009_SKIP/P007_ABLATE/P007_MEAS_MODE
  on every launch; census path NEW per run.
C4: production disk-bin re-hash blocked by /home/kent permission wall (re-confirmed W1/W2) ->
  OWNER-REPORT GRADE + measurement-side mechanical chain (instrument 5-sha + greedy D2).
Instrument identity discriminator = 5-sha set (7950c058/1dca5740/6e0e9609/4694aba6/3b28d033...),
  re-hashed at window head, every arm head, window tail. --version corroboration only.
EOF

say "pre-window snapshot"
{
  echo "== W3 pre-window snapshot utc=$(date -u +%FT%TZ) =="
  echo "svc=$(systemctl is-active llama-server.service 2>/dev/null) pgrep=$(pgrep -xc llama-server 2>/dev/null || echo 0) fuser=[$(fuser /dev/dri/* 2>/dev/null)]"
  echo "L0=$(python3 $L0TOOL 2>/dev/null | tail -1)"
} > "$S907/pre_window_snapshot.txt"
cat "$S907/pre_window_snapshot.txt"
prod_chain_evidence "$S907"
guards
modules
bin_check
ask_check
fixture_check "$FIX108" "$FIX108_SHA_EXPECT" >/dev/null && echo "fixture k108 OK"
echo "$(date -u +%FT%TZ) S907 pre-window guards GREEN, launching batch" >> "$S907/timeline.txt"
nohup bash "$XFER/s907_batch_w3.sh" > "$S907/w3_master.log" 2>&1 &
echo "batch launched pid=$! -> $S907/w3_master.log"
