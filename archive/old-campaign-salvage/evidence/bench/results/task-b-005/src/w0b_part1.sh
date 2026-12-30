#!/bin/bash
# W0b part 1 — declaration, attestation, identity recheck, user-side S3 retest.
# Window id w0b-precondition-20261212 (cap 1800 s; §9.17 W0b face).
source /tmp/opencode/task-b005/src/common.sh
env_setup
window_init w0b-precondition-20261212 1800 \
  "W0b precondition probe (§9.17): (1) Option-3 bounded S3 privilege attempt (single stdin sudo -S; no repeats) + engine retest; (2) determinism reference re-capture at n_threads=6 (M-3); (3) identity recheck (model/llama-bench/libggml/libggml-sycl shas; r6 F1 knob-OFF PRESENCE ONLY — D NOT APPROVED, zero rebuilds)"
attest pre || { window_close 0 attest-pre; echo W0B_ABORT_ATTEST; exit 3; }
idle_baseline_ok || { echo "WINDOW_ABORT idle-baseline $(date -u +%FT%TZ)" >> "$LOG"; echo W0B_ABORT_BASELINE; exit 3; }
identity_block || { echo "WINDOW_ABORT identity $(date -u +%FT%TZ)" >> "$LOG"; echo W0B_ABORT_IDENTITY; exit 3; }
ls "$B/xellama-patch" >/dev/null 2>&1 && echo "SERIES_HOME present (presence ONLY; nothing rebuilt; D NOT APPROVED)" >> "$LOG" \
  || { echo "WINDOW_ABORT series-home-absent $(date -u +%FT%TZ)" >> "$LOG"; echo W0B_ABORT_SERIESHOME; exit 3; }
# user-side engine enumeration retest (expect same INSUFFICIENT_PERMISSIONS face)
$R/bin/sysman_sampler --interval-ms 50 --seconds 5 > "$E/w0b_s3_user_retest.csv" 2>&1
echo "USER_S3_RETEST rc=$? $(grep '^H,enum_engines' $E/w0b_s3_user_retest.csv | head -2 | tr '\n' ' ') $(date -u +%FT%TZ)" >> "$LOG"
echo "== AWAIT_SUDO_PROBE $(date -u +%FT%TZ) (single stdin sudo -S attempt executed by executor; see w0b_sudo_probe.log lines appended)" >> "$LOG"
echo W0B_PART1_DONE
tail -3 "$LOG"
