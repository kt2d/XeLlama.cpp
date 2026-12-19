#!/bin/bash
# W0b part 2 — (runs after the single sudo -S attempt has been recorded)
# sampler CPU spot check; determinism reference re-capture at n_threads=6;
# post-attestation + close. Same window log.
source /tmp/opencode/task-b005/src/common.sh
env_setup
W=w0b-precondition-20261212
LOG=$E/window_$W.log
echo "== W0b part2 $(date -u +%FT%TZ)" >> "$LOG"
S3MODE=$(cat $R/s3_mode 2>/dev/null || echo B)
echo "S3_MODE_FILE=$S3MODE $(date -u +%FT%TZ)" >> "$LOG"
# sampler CPU-cost spot check (idle 20 s @10 ms, W0 face)
$R/bin/sysman_sampler --interval-ms 10 --seconds 20 > "$E/w0b_sampler_spotcheck.csv" 2>&1
echo "SPOTCHECK rc=$? $(grep -hE '^H,(cpu_frac_pct|poll_delta_ns_max)' $E/w0b_sampler_spotcheck.csv | tr '\n' ' ') $(date -u +%FT%TZ)" >> "$LOG"
# determinism reference re-capture at corrected face (depth 4096, n_gen 64, seed 20261212)
LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH \
  timeout 400 $R/bin/b005_decode --model $MODEL --ts 7/3 --depth 4096 --warmup 0 --measure 64 --seed 20261212 \
    --tokens-out "$E/w0b_tokens_ref_4096_64_seed20261212_nt6.txt" \
  > "$E/w0b_harness_det.timeline" 2> "$E/w0b_harness_det.log"
DRC=$?
echo "DET_RECAP rc=$DRC $(date -u +%FT%TZ)" >> "$LOG"
grep -E "^CTX " "$E/w0b_harness_det.log" | tail -1 >> "$LOG"
grep -E "^(RUN|LOAD_MS|FILL_MS)" "$E/w0b_harness_det.timeline" "$E/w0b_harness_det.log" 2>/dev/null | tail -3 >> "$LOG"
if [ $DRC -eq 0 ] && grep -q "n_threads=6 n_threads_batch=6" "$E/w0b_harness_det.log"; then
  sha256sum "$E/w0b_tokens_ref_4096_64_seed20261212_nt6.txt" | awk '{print $1}' > "$E/w0b_ref.sha"
  echo "W0B_REF_SHA $(cat $E/w0b_ref.sha) $(date -u +%FT%TZ)" >> "$LOG"
  VALID=1; REASON=ok
else
  echo "WINDOW_INVALID determinism-recapture (rc=$DRC or n_threads face) $(date -u +%FT%TZ)" >> "$LOG"
  VALID=0; REASON=det-recapture
fi
attest post || { window_close 0 attest-post; echo W0B_INVALID_ATTEST_POST; exit 4; }
window_close $VALID $REASON
echo "W0B_DONE valid=$VALID S3MODE=$S3MODE"
tail -4 "$LOG"
