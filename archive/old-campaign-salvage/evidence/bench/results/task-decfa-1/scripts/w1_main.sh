#!/bin/bash
# TASK-B-DECFA-1 / W-1 — attribution window (packet 6 M1.1). Cap 5400 s
# (<= 90 min GPU). PRE-REGISTERED in this file BEFORE start (owner R3):
#
# Denominator: D_131 = same-window median of tg131 (-r 2) reciprocals from
# the head+tail anchors, band-checked (drift.py; 1.0 % pp / 0.5 % tg).
#
# delta-face declaration (method, pre-declared per grade rule): the packet's
# natural experiment (a) as literally worded — per-step VEC/TILE class
# alternation via row-8 fall-through at fixed depth — was OBSERVED ABSENT at
# S-1 smoke: the KV cache pads n_kv to multiples of 256 on every decode step
# (llama-kv-cache-iswa.cpp:73; S-1 face n_kv=4352 const, D=256), so
# can_use_vector_kernel holds on every step and the class cannot alternate.
# Declared delta face = "equivalently measured device face": same-window,
# same-binary, matched-face A/B at 131K with the knob (ab-131k-off vs
# ab-131k-on; per-step wall medians over 200 measured steps; matched seed /
# warmup / threads / FA_DEBUG). delta = 1 - w_ON/w_OFF (measured, not
# estimate-grade). The 48_ 4B.0/B.4 amplification arithmetic is reported as
# corroboration ONLY (estimate-grade; can never produce GO).
#
# f_P (FA-class proportional share) from 3-point depth slope on the SAME
# b005_decode face (medians at 16K/65K/131K, knob-OFF): fit w(d)=a+c*d;
# f_P = c*131072 / w(131072). Reported alongside (never mixed into delta).
# Separation per R3: f_P, delta, and the direct A/B step-delta are three
# reported quantities; the gate uses the measured A/B delta over D_131:
#   O = (med_off - med_on) / med_off at 131K  [step-time share; equals the
#   end-to-end share since both arms share the same denominator face]
# Gates (packet, verbatim thresholds): GO iff condition (i) identity holds on
# >=1 validated device at measured depths AND O >= 20 %; 5-<20 % GRAY STOP;
# <5 % or (i) fails => RECORDED-NOT-GO (mid-window close on (i) fail).
#
# need-arithmetic (NOTE-3), declared BEFORE start: anchors pp 1120 x2 + tg
# 650 x2 (recorded walls 1085/615 s), det 150, slopes 200+320, ab legs 540
# x2 (recorded 131K fill 345 s + load 70 s + 216 steps x ~0.194 s) =
# 5290 <= cap 5400. Overrun => partial close + 8-report (no extension).
#
# FA_DEBUG on the ab/slope legs (both arms symmetric) provides the identity
# observation at the measured depths (packet M1.1 Work); print cost is
# symmetric and medians are burst-robust. det-leg stays quiet (b005 face).
D=/mnt/nvme/.task003/decfa1
source $D/scripts/commonD.sh
env_setup
W="w1-decfa1-attr-20261214"
window_init "$W" 5400 "W-1 attribution (DECFA-1 M1.1): head/tail anchors pp131+tg131 -r 2; det leg (W0b face, quiet); slope legs 16K/65K knob-OFF FA_DEBUG (32 steps each); A/B 131K warmup16+measure200 seed42 OFF/ON FA_DEBUG = declared delta face (see script header). C-R3 per-leg sampler. need-sum 5290 <= 5400."
attest pre || window_abort_invalid attest-pre
idle_baseline_ok || window_abort_invalid idle-baseline
identity_block || window_abort_invalid identity-face
journal_start

# ---- head anchors (b005 record-#16 face)
cell anchor_head_pp131 1120 -- d1cell anchor_head_pp131 7/3 131072 0 0 2 \
  || { rc=$?; window_abort_invalid cell-head-pp131-rc$rc; }
cell anchor_head_tg131 650 -- d1cell anchor_head_tg131 7/3 0 128 131072 2 \
  || { rc=$?; window_abort_invalid cell-head-tg131-rc$rc; }

# ---- determinism leg (engine identity guard; quiet W0b face)
h1_det() {
  LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 300 $HARN --model $MODEL --ts 7/3 \
    --depth 4096 --warmup 0 --measure 64 --seed 20261212 --tokens-out "$E/${W}_det_tokens.txt" \
    > "$E/${W}_det.timeline" 2> "$E/${W}_det.log"
}
cell det-leg 150 -- h1_det; DRC=$?
REF=$(cat "$E/w0b_ref.sha")
GOT=$(sha256sum "$E/${W}_det_tokens.txt" 2>/dev/null | awk '{print $1}')
echo "DET rc=$DRC ref=$REF got=$GOT $([ "$REF" = "$GOT" ] && echo TOKEN_MATCH || echo TOKEN_MISMATCH) $(ts)" >> "$LOG"
if [ $DRC -ne 0 ] || [ "$REF" != "$GOT" ]; then
  window_abort_invalid determinism-$([ $DRC -ne 0 ] && echo rc$DRC || echo token-mismatch)
fi

# ---- slope legs (knob-OFF, identity observation at 16K/65K)
sl16() {
  GGML_SYCL_MKL_FA_DEBUG=1 LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 400 $HARN --model $MODEL --ts 7/3 \
    --depth 16384 --warmup 0 --measure 32 --seed 42 --tokens-out "$E/${W}_sl16_tokens.txt" \
    > "$E/${W}_sl16.timeline" 2> "$E/${W}_sl16.log"
}
cell slope-16k-off 200 -- sl16; SL16RC=$?
echo "SL16 rc=$SL16RC $(ts)" >> "$LOG"
[ $SL16RC -ne 0 ] && window_abort_invalid sl16-rc$SL16RC

sl65() {
  GGML_SYCL_MKL_FA_DEBUG=1 LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 500 $HARN --model $MODEL --ts 7/3 \
    --depth 65536 --warmup 0 --measure 32 --seed 42 --tokens-out "$E/${W}_sl65_tokens.txt" \
    > "$E/${W}_sl65.timeline" 2> "$E/${W}_sl65.log"
}
cell slope-65k-off 320 -- sl65; SL65RC=$?
echo "SL65 rc=$SL65RC $(ts)" >> "$LOG"
[ $SL65RC -ne 0 ] && window_abort_invalid sl65-rc$SL65RC

# ---- A/B 131K (declared delta face; identity observation at 131K both arms)
ab_off() {
  GGML_SYCL_MKL_FA_DEBUG=1 LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 900 $HARN --model $MODEL --ts 7/3 \
    --depth 131072 --warmup 16 --measure 200 --seed 42 --tokens-out "$E/${W}_aboff_tokens.txt" \
    > "$E/${W}_aboff.timeline" 2> "$E/${W}_aboff.log"
}
ab_on() {
  XELLAMA_FA_QDEC_TILE=1 GGML_SYCL_MKL_FA_DEBUG=1 LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 900 $HARN --model $MODEL --ts 7/3 \
    --depth 131072 --warmup 16 --measure 200 --seed 42 --tokens-out "$E/${W}_abon_tokens.txt" \
    > "$E/${W}_abon.timeline" 2> "$E/${W}_abon.log"
}
cell ab-131k-off 540 -- ab_off; ABORC=$?
echo "AB_OFF rc=$ABORC $(ts)" >> "$LOG"
if [ $ABORC -ne 0 ]; then
  grep -aiqE "device lost|DEVICE_LOST|UR-20" "$E/${W}_aboff.log" && window_abort_invalid device-lost-aboff
  window_abort_invalid aboff-rc$ABORC
fi
# (i)-observation gate BEFORE spending the ON legs: OFF trace must show
# VEC-route decode traffic (S-1 showed it at 4K; require at 131K too).
VECN=$(grep -c "FA-DISP.* VEC " "$E/${W}_aboff.log" 2>/dev/null)
echo "I_OBSERVE vec_rows_at_131k=$VECN $(ts)" >> "$LOG"
if [ "$VECN" -lt 100 ]; then
  echo "CONDITION-I FAIL at measured depth -> pre-declared mid-window close (RECORDED-NOT-GO branch)" >> "$LOG"
  journal_stop
  attest post || true
  echo "MIDWINDOW_CLOSE condition-i $(ts)" >> "$LOG"
  window_close 1 midwindow-condition-i
  exit 0
fi
cell ab-131k-on 540 -- ab_on; ABNRC=$?
echo "AB_ON rc=$ABNRC $(ts)" >> "$LOG"
if [ $ABNRC -ne 0 ]; then
  grep -aiqE "device lost|DEVICE_LOST|UR-20|out of memory" "$E/${W}_abon.log" && window_abort_invalid device-refuse-abon
  window_abort_invalid abon-rc$ABNRC
fi

# ---- tail anchors
cell anchor_tail_pp131 1120 -- d1cell anchor_tail_pp131 7/3 131072 0 0 2 \
  || { rc=$?; window_abort_invalid cell-tail-pp131-rc$rc; }
cell anchor_tail_tg131 650 -- d1cell anchor_tail_tg131 7/3 0 128 131072 2 \
  || { rc=$?; window_abort_invalid cell-tail-tg131-rc$rc; }

# ---- close
journal_stop
python3 $D/tools/py/crl3_verify.py "$E" "$W" >> "$LOG" 2>&1; VRC=$?
echo "CRL3_VERIFY rc=$VRC $(ts)" >> "$LOG"
attest post || window_abort_invalid attest-post
python3 $D/tools/py/drift.py "$E/${W}_anchor_head_pp131.json" "$E/${W}_anchor_tail_pp131.json" \
  "$E/${W}_anchor_head_tg131.json" "$E/${W}_anchor_tail_tg131.json" >> "$LOG" 2>&1 \
  || { echo "anchor-drift fired (8.3)" >> "$LOG"; window_abort_invalid anchor-drift; }
[ $VRC -eq 0 ] || window_abort_invalid crl3-verify
window_close 1 ok
echo W1_DONE
tail -10 "$LOG"
