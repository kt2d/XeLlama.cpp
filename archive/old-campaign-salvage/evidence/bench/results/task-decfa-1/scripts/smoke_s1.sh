#!/bin/bash
# TASK-B-DECFA-1 / S-1 — declared smoke window (packet §6 M1.0-3/-4). Cap
# 1800 s. PRE-DECLARED (this file, before start): smoke runs as a SEPARATE
# <=30-min window, NOT inside W-1's budget (packet §6 M1.0-4 parenthetical —
# reading chosen: separate; reason: keeps every W-1 second on timed legs).
# Legs (all C-R3 lifecycle, all attest-gated):
#  s0-4k-off   b005_decode 4096/0/64/seed20261212 knob-OFF + FA_DEBUG=1 ->
#              token SHA vs W0b-ref (0572e231...c346) + [FA-DISP] dispatch
#              face at 4K (KNAME mix, n_kv, V_ne1) [U-1].
#  s1-4k-on    same face, XELLAMA_FA_QDEC_TILE=1 (inside function; structure
#              check: A770 flips VEC->TILE; B60 kernel names unchanged).
#  s2-4k-off2  OFF repeat — determinism twice (token SHA equality).
#  s3-131k-dump b005_decode 131072/0/2/seed20261212 knob-OFF + FA_DEBUG=1 ->
#              131K-face graph observation (M1.0-3 substitute per R2:
#              per-FA-call observation replaces graph-dump API): FA calls per
#              decode step, n_kv sequence, KNAME per call ([U-3] placement by
#              arch signature: B60=TILE-forced, A770=VEC at knob-OFF), K/V
#              ne faces; sampler CSV carries per-device VRAM (F16 scratch
#              visibility, fattn.cpp:437-493 reservation).
# Any REFUSE / device error / token mismatch (OFF legs) => STOP (window
# INVALID, §6 M1.0-4/-5). ON-leg token face recorded but non-adjudicating
# (M1.2 owns correctness; here only structure).
D=/mnt/nvme/.task003/decfa1
source $D/scripts/commonD.sh
env_setup
W="s1-smoke-decfa1-20261214"
window_init "$W" 1800 "S-1 smoke (DECFA-1 M1.0): 4K det legs OFF/ON/OFF (W0b face 4096/0/64/seed20261212, FA_DEBUG=1, token SHA vs W0b-ref) + 131K observation leg 131072/0/2/seed20261212 OFF FA_DEBUG=1. Untimed-for-verdict. Declared need-arithmetic: s0 180 + s1 180 + s2 180 + s3 560 = 1100 <= cap 1800."
attest pre || window_abort_invalid attest-pre
idle_baseline_ok || window_abort_invalid idle-baseline
identity_block || window_abort_invalid identity-face
journal_start

s0() {
  GGML_SYCL_MKL_FA_DEBUG=1 LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 280 $HARN --model $MODEL --ts 7/3 \
    --depth 4096 --warmup 0 --measure 64 --seed 20261212 --tokens-out "$E/${W}_s0_tokens.txt" \
    > "$E/${W}_s0.timeline" 2> "$E/${W}_s0.log"
}
cell s0-4k-off 180 -- s0; S0RC=$?
REF=$(cat "$E/w0b_ref.sha")
GOT=$(sha256sum "$E/${W}_s0_tokens.txt" 2>/dev/null | awk '{print $1}')
echo "S0 rc=$S0RC ref=$REF got=$GOT $([ "$REF" = "$GOT" ] && echo TOKEN_MATCH || echo TOKEN_MISMATCH) $(ts)" >> "$LOG"
if [ $S0RC -ne 0 ] || [ "$REF" != "$GOT" ]; then
  grep -aiqE "device lost|DEVICE_LOST|UR-20" "$E/${W}_s0.log" && window_abort_invalid device-lost-s0
  window_abort_invalid s0-$([ $S0RC -ne 0 ] && echo rc$S0RC || echo token-mismatch)
fi

s1() {
  XELLAMA_FA_QDEC_TILE=1 GGML_SYCL_MKL_FA_DEBUG=1 LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 280 $HARN --model $MODEL --ts 7/3 \
    --depth 4096 --warmup 0 --measure 64 --seed 20261212 --tokens-out "$E/${W}_s1_tokens.txt" \
    > "$E/${W}_s1.timeline" 2> "$E/${W}_s1.log"
}
cell s1-4k-on 180 -- s1; S1RC=$?
GOT1=$(sha256sum "$E/${W}_s1_tokens.txt" 2>/dev/null | awk '{print $1}')
echo "S1 rc=$S1RC tok_sha=$GOT1 match_ref=$([ "$REF" = "$GOT1" ] && echo yes || echo no) (structure-check leg; token face non-adjudicating) $(ts)" >> "$LOG"
if [ $S1RC -ne 0 ]; then
  grep -aiqE "device lost|DEVICE_LOST|UR-20|out of memory|REFUSE" "$E/${W}_s1.log" && window_abort_invalid "device-refuse-s1"
  window_abort_invalid s1-rc$S1RC
fi

s2() {
  GGML_SYCL_MKL_FA_DEBUG=1 LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 280 $HARN --model $MODEL --ts 7/3 \
    --depth 4096 --warmup 0 --measure 64 --seed 20261212 --tokens-out "$E/${W}_s2_tokens.txt" \
    > "$E/${W}_s2.timeline" 2> "$E/${W}_s2.log"
}
cell s2-4k-off2 180 -- s2; S2RC=$?
GOT2=$(sha256sum "$E/${W}_s2_tokens.txt" 2>/dev/null | awk '{print $1}')
echo "S2 rc=$S2RC ref=$REF got=$GOT2 $([ "$REF" = "$GOT2" ] && echo TOKEN_MATCH || echo TOKEN_MISMATCH) $(ts)" >> "$LOG"
if [ $S2RC -ne 0 ] || [ "$REF" != "$GOT2" ]; then window_abort_invalid s2-$([ $S2RC -ne 0 ] && echo rc$S2RC || echo token-mismatch); fi

s3() {
  GGML_SYCL_MKL_FA_DEBUG=1 LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 540 $HARN --model $MODEL --ts 7/3 \
    --depth 131072 --warmup 0 --measure 2 --seed 20261212 --tokens-out "$E/${W}_s3_tokens.txt" \
    > "$E/${W}_s3.timeline" 2> "$E/${W}_s3.log"
}
cell s3-131k-dump 560 -- s3; S3RC=$?
echo "S3 rc=$S3RC $(ts)" >> "$LOG"
if [ $S3RC -ne 0 ]; then
  grep -aiqE "device lost|DEVICE_LOST|UR-20|out of memory" "$E/${W}_s3.log" && window_abort_invalid device-refuse-s3
  window_abort_invalid s3-rc$S3RC
fi

journal_stop
attest post || window_abort_invalid attest-post
window_close 1 ok
echo SMOKE_S1_DONE
tail -14 "$LOG"
