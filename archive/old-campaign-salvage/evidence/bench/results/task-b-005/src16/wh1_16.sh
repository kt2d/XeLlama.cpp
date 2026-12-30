#!/bin/bash
# W1r–W3r — H1 decode-window, RECORD #16 RE-ISSUE under C-R3 (47_ §16.3/§16.5).
# §16.5: the §5-3 sampler A/B pair is REPLACED by C-R3 per-leg lifecycle
# checks — W1 no longer runs an A/B pair (strictly less fixed content).
# args: <W-id 1|2|3> [<cap-s>=4500]
N=$1; CAP=${2:-4500}
source /tmp/opencode/task-b005/src16/common16.sh
env_setup
W="w${N}-h1-131k-r16-20261212"
window_init "$W" "$CAP" "H1 window $N/3 (RE-ISSUE #16, C-R3 face 100/5, B=0.17%, no A/B pair per 16.5): D2 harness decode tg@131K -ts 7/3 (warmup 16 + 300 measured, seed 42, n_threads=6 face) + in-window determinism leg (4096/64/seed20261212) + head/tail same-window anchors pp131+tg131 r2. Every timed leg = C-R3 treatment leg (one owned sampler, pre/post gates, accounting, bracket containment). Mode: S3=DENIED OPTION-1-ONLY (H1 max REJECTED-partial/UNRESOLVED, 5-1 fallback face)."
attest pre || window_abort_invalid attest-pre
idle_baseline_ok || window_abort_invalid idle-baseline
identity_block || window_abort_invalid identity-face
journal_start

# ---- head anchors (§8.3: pp131 then tg131, r2; recorded walls ~1050/614 s)
cell anchor_head_pp131 1150 -- d1cell anchor_head_pp131 7/3 131072 0 0 2 \
  || { rc=$?; window_abort_invalid cell-head-pp131-rc$rc; }
cell anchor_head_tg131 680 -- d1cell anchor_head_tg131 7/3 0 128 131072 2 \
  || { rc=$?; window_abort_invalid cell-head-tg131-rc$rc; }

# ---- determinism leg (§10 engine-identity guard; W0b ref CITED, not re-captured)
h1_det() {
  LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 400 $R/bin/b005_decode --model $MODEL --ts 7/3 \
    --depth 4096 --warmup 0 --measure 64 --seed 20261212 --tokens-out "$E/${W}_det_tokens.txt" \
    > "$E/${W}_det.timeline" 2> "$E/${W}_det.log"
}
cell det-leg 300 -- h1_det; DRC=$?
REF=$(cat "$E/w0b_ref.sha" 2>/dev/null)
GOT=$(sha256sum "$E/${W}_det_tokens.txt" 2>/dev/null | awk '{print $1}')
echo "DET rc=$DRC ref=$REF got=$GOT $([ "$REF" = "$GOT" ] && echo TOKEN_MATCH || echo TOKEN_MISMATCH) $(ts)" >> "$LOG"
if [ $DRC -ne 0 ] || [ "$REF" != "$GOT" ]; then
  echo "determinism-mismatch = engine-state suspicion (§10; not retried)" >> "$LOG"
  window_abort_invalid determinism-$([ $DRC -ne 0 ] && echo rc$DRC || echo token-mismatch)
fi

# ---- H1 measured run (§6.4: 16 warmup + 300 measured)
h1_run() {
  LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 1500 $R/bin/b005_decode --model $MODEL --ts 7/3 \
    --depth 131072 --warmup 16 --measure 300 --seed 42 --tokens-out "$E/${W}_tokens.txt" \
    > "$E/${W}_harness.timeline" 2> "$E/${W}_harness.log"
}
cell h1-run 700 -- h1_run; HRC=$?
grep -E "^(RUN|CTX|LOAD_MS|FILL_MS)" "$E/${W}_harness.timeline" "$E/${W}_harness.log" 2>/dev/null | tail -6 >> "$LOG"
echo "H1_RUN rc=$HRC $(ts)" >> "$LOG"
grep -qE "CTX .*n_threads=6 n_threads_batch=6" "$E/${W}_harness.log" || echo "WARNING face-check: n_threads line not found" >> "$LOG"
if [ $HRC -ne 0 ]; then
  grep -aiqE "device lost|UR-20|DEVICE_LOST" "$E/${W}_harness.log" \
    && window_abort_invalid device-lost-h1-run
  window_abort_invalid harness-rc$HRC
fi

# ---- tail anchors
cell anchor_tail_pp131 1150 -- d1cell anchor_tail_pp131 7/3 131072 0 0 2 \
  || { rc=$?; window_abort_invalid cell-tail-pp131-rc$rc; }
cell anchor_tail_tg131 680 -- d1cell anchor_tail_tg131 7/3 0 128 131072 2 \
  || { rc=$?; window_abort_invalid cell-tail-tg131-rc$rc; }

# ---- close: journal off, C-R3 verify, post attest, anchor drift
journal_stop
python3 $R/src16/crl3_verify.py "$E" "$W" >> "$LOG" 2>&1; VRC=$?
echo "CRL3_VERIFY rc=$VRC $(ts)" >> "$LOG"
attest post || window_abort_invalid attest-post
python3 $R/src/drift.py "$E/${W}_anchor_head_pp131.json" "$E/${W}_anchor_tail_pp131.json" \
  "$E/${W}_anchor_head_tg131.json" "$E/${W}_anchor_tail_tg131.json" >> "$LOG" 2>&1 \
  || { echo "anchor-drift fired (§8.3)" >> "$LOG"; window_abort_invalid anchor-drift; }
[ $VRC -eq 0 ] || window_abort_invalid crl3-verify
window_close 1 ok
echo H1R_DONE
tail -8 "$LOG"
