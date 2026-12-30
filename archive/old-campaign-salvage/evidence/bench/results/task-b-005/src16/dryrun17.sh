#!/bin/bash
# RECORD #17 MANDATORY PRE-DECLARATION DRY RUN (NOT a window slot; scratch
# tree E16=$R/dry17 only; zero GPU measurement work).
# GATE A — record-#16 close-guard defect class (43_ §9.19): the FIXED scripts'
#   close-guard paths MUST resolve against the actual anchor JSON names the
#   d1cell function writes (${W}_<tag>.json). Three machine-checked faces:
#   A1 static: every ${W}_*.json path token in each fixed script's drift.py
#      guard corresponds to a d1cell tag the SAME script runs;
#   A2 live:  drift.py invoked with the FIXED 4-path form against anchor JSONs
#      created under exactly the names d1cell would write => EVALUATES (rc=0,
#      ANCHOR_DRIFT printed) — the guard does NOT abort without evaluating;
#   A3 defect reproduction: drift.py invoked with the record-#16 typo'd path
#      (${W}_anchor_tg131.json for ${W}_anchor_head_tg131.json) => non-zero =>
#      the pre-registered `|| window_abort_invalid anchor-drift` fires WITHOUT
#      evaluating — proves the A2 face is discriminating, not vacuous.
# GATE B — C-R3 machinery (dryrun16 class): sleep-leg lifecycle + verify
#   booleans + leak-defect class REFUSED by the pre-start gate (rc=40) +
#   trap containment clears to 0.
R=/tmp/opencode/task-b005
export E16=$R/dry17
rm -rf "$E16"; mkdir -p "$E16"
source $R/src16/common16.sh
env_setup

echo "==== GATE A: close-guard resolution (record-#16 defect class) $(ts) ===="
# A1 static: for each fixed execution-face script, guard path tokens vs d1cell tags.
A1=1
for f in wh3_16.sh w7_16.sh w8_16.sh; do
  # tags this script runs via d1cell (2nd field of the d1cell call)
  rtags=$(grep -oE "d1cell [a-z0-9_]+" $R/src16/$f | awk '{print $2}' | sort -u)
  # path tokens the drift.py guard references in this script
  gpaths=$(grep -oE '\$\{W\}_[a-z0-9_]+\.json' $R/src16/$f | sed 's/\${W}_//;s/\.json$//' | sort -u)
  for g in $gpaths; do
    if echo "$rtags" | grep -qx "$g"; then
      echo "A1 $f guard-path tag=$g RESOLVES (d1cell writes \${W}_$g.json)"
    else
      echo "A1 $f guard-path tag=$g UNRESOLVED (no d1cell tag $g in script)"
      A1=0
    fi
  done
done
echo "A1_STATIC_RESOLUTION rc=$A1 (expect 1)"

# A2 live: create anchor JSONs at exactly the names d1cell writes, invoke the
# FIXED guard path form. Names come from the same W + tag convention.
W=guardprobe17
mkjson() { # file  ts-values...
  local f=$1; shift
  printf '[{"avg_ts": %s, "samples_ts": [%s]}]' "$1" "$(IFS=,; echo "$*")" > "$E/$f"
}
mkjson "${W}_anchor_head_pp131.json" 380.40 380.50
mkjson "${W}_anchor_tail_pp131.json" 380.44 380.52
mkjson "${W}_anchor_head_tg131.json" 5.1610 5.1620
mkjson "${W}_anchor_tail_tg131.json" 5.1614 5.1618
echo "A2 anchor JSONs present:"; ls -la "$E/${W}_"*.json | sed 's/^/  /'
python3 $R/src/drift.py "$E/${W}_anchor_head_pp131.json" "$E/${W}_anchor_tail_pp131.json" \
  "$E/${W}_anchor_head_tg131.json" "$E/${W}_anchor_tail_tg131.json"; A2=$?
echo "A2_FIXED_GUARD rc=$A2 (expect 0 = guard RESOLVES and EVALUATES; no abort)"

# A3 defect class: the record-#16 typo'd path (head_tg written without head).
# Emulate the full guard semantics; window_abort_invalid must fire (rc=40).
LOG=$E16/a3.log; REG=$E16/a3_registry; CAP_END=99999999999; JP=""
( python3 $R/src/drift.py "$E/${W}_anchor_head_pp131.json" "$E/${W}_anchor_tail_pp131.json" \
    "$E/${W}_anchor_tg131.json" "$E/${W}_anchor_tail_tg131.json" >> "$LOG" 2>&1 \
    || { echo "anchor-drift fired (§8.3)" >> "$LOG"; window_abort_invalid anchor-drift; } )
A3=$?
echo "A3_DEFECT_REPRO rc=$A3 (expect 40 = typo'd path fires window_abort_invalid WITHOUT evaluating; recorded close-guard defect class reproduced in isolation)"
grep -E "ANCHOR_DRIFT|FileNotFoundError" "$LOG" | sed 's/^/  /' | head -3
if [ "$A1" = 1 ] && [ "$A2" = 0 ] && [ "$A3" = 40 ]; then
  echo "GATE_A_RESULT=fixed-guard-resolution VERIFIED; record-#16 defect class REFUSED by the fixed paths"
else
  echo "GATE_A_RESULT=FAIL — DO NOT DECLARE W5"; exit 1
fi

echo "==== GATE B: C-R3 machinery (dryrun16 class) $(ts) ===="
W="dry17-crl3"
window_init "$W" 300 "RECORD #17 DRY RUN C-R3 machinery check (sleep legs; no GPU; not a window)"
attest pre || { echo DRY_ATTEST_FAIL; exit 3; }
idle_baseline_ok || echo "note: idle baseline rc=$?"
journal_start

fleg() { sleep ${1:-8}; }
cell leg_a 20 -- fleg 8; echo "DRY leg_a rc=$?"
cell leg_b 20 -- fleg 8; echo "DRY leg_b rc=$?"
cell leg_c 20 -- fleg 6; echo "DRY leg_c rc=$?"

journal_stop
python3 $R/src16/crl3_verify.py "$E16" "$W"; echo "DRY VERIFY rc=$?"

# leak-defect reproduction (rec15 D2 class): leaked sampler => pre-start gate refuses.
W=dry17leak; LOG=$E16/refuse_test.log; REG=$E16/refuse_registry; CAP_END=99999999999
echo ON > $E16/state_x
ZES_ENABLE_SYSMAN=1 $SAMPLER --interval-ms 100 --mem-every 5 --state-file $E16/state_x > $E16/leak.csv 2>&1 &
sleep 1
( crl3_leg leg_refuse -- fleg 2 ) ; echo "DRY REFUSE rc=$? (expect 40 = pre-start gate refused)"
grep -E "LEAK_PRESTART|PRECHECK" $LOG
echo "DRY after-abort-containment samplers=$(sc_count) (expect 0)"
rm -f $E16/state_x
echo DRY17_DONE $(ts)
