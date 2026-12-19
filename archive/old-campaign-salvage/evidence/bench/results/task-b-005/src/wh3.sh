#!/bin/bash
# W4–W6 — H3 placement windows: D1 tg@131K, 3 predeclared faces ALTERNATING
# (Latin-rotated start order per §8.3), sampler ON for duty, r2, head/tail anchors.
# args: <W-id 4|5|6> [<cap-s>]
N=$1; CAP=${2:-5700}
source /tmp/opencode/task-b005/src/common.sh
env_setup
W="w${N}-h3-131k-20261212"
case "$N" in
  4) ORDER="7/3 6/4 5/5";;
  5) ORDER="6/4 5/5 7/3";;
  6) ORDER="5/5 7/3 6/4";;
  *) echo bad; exit 2;;
esac
window_init "$W" "$CAP" "H3 window $((N-3))/3: tg@131K placement faces [$ORDER] alternating (r2, per-face warmup §4) + head/tail anchors pp131+tg131 r2. Sampler ON (S3=$S3MODE). Rotation face §8.3."
attest pre || { window_close 0 attest-pre; echo H3_ABORT_ATTEST_PRE; exit 3; }
idle_baseline_ok || { echo "WINDOW_ABORT idle-baseline" >> "$LOG"; echo H3_ABORT_BASELINE; exit 3; }
identity_block || { echo "WINDOW_ABORT identity-face" >> "$LOG"; echo H3_ABORT_IDENTITY; exit 3; }
journal_start
sampler_start

phase_check head-anchors 1900
d1cell anchor_head_pp131 7/3 131072 0 0 2
d1cell anchor_head_tg131 7/3 0 128 131072 2

phase_check arms 2700
for ts in $ORDER; do
  tag=$(echo "$ts" | tr -d /)
  # per-face warmup pass (discarded, logged; §4 thermal guard; short by cap discipline §10-7)
  echo "WARMUP ts=$ts (discarded; short pass: load + pp1024 + 8 tok) $(date -u +%FT%TZ)" >> "$LOG"
  LD_LIBRARY_PATH=$F1LIB:$LD_LIBRARY_PATH timeout 300 $F1BIN -m "$MODEL" $PIN -ts $ts -p 1024 -n 8 -r 1 -o json > "$R/warm_$tag.json" 2>> "$LOG"
  echo "WARMUP ts=$ts rc=$? $(date -u +%FT%TZ)" >> "$LOG"
  d1cell arm_ts${tag} $ts 0 128 131072 2
done

phase_check tail-anchors 1900
d1cell anchor_tail_pp131 7/3 131072 0 0 2
d1cell anchor_tail_tg131 7/3 0 128 131072 2

sampler_stop
journal_stop
attest post || { window_close 0 attest-post; echo H3_INVALID_ATTEST_POST; exit 4; }
python3 $R/src/drift.py "$E/${W}_anchor_head_pp131.json" "$E/${W}_anchor_tail_pp131.json" \
  "$E/${W}_anchor_head_tg131.json" "$E/${W}_anchor_tail_tg131.json" >> "$LOG" 2>&1 \
  || { echo "WINDOW_INVALID anchor-drift (§8.3)" >> "$LOG"; window_close 0 anchor-drift; echo H3_INVALID_DRIFT; exit 8; }
window_close 1 ok
echo H3_DONE
tail -5 "$LOG"
