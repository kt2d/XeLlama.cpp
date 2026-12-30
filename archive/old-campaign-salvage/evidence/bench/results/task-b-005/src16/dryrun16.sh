#!/bin/bash
# RECORD #16 pre-declaration DRY RUN (NOT a window slot; scratch tree
# E16=$R/dry16 only). Exercises the exact C-R3 machinery — declaration,
# attest/idle/identity, journal with samplers= field, per-leg lifecycle
# (precheck/start/EXIT-stop/accounting), need_guard, crl3_verify — with sleep
# legs, then reproduces the W1 leak-defect class to confirm the pre-start
# gate refuses (in an isolated subsession with throwaway LOG/REG). Zero GPU
# measurement work.
R=/tmp/opencode/task-b005
export E16=$R/dry16
mkdir -p "$E16"
source $R/src16/common16.sh
env_setup
W="dry1-crl3"
window_init "$W" 300 "DRY RUN C-R3 machinery check (sleep legs; no GPU; not a window)"
attest pre || { echo DRY_ATTEST_FAIL; exit 3; }
idle_baseline_ok || echo "note: idle baseline rc=$?"
journal_start

fleg() { sleep ${1:-8}; }
cell leg_a 20 -- fleg 8; echo "DRY leg_a rc=$?"
cell leg_b 20 -- fleg 8; echo "DRY leg_b rc=$?"
cell leg_c 20 -- fleg 6; echo "DRY leg_c rc=$?"

journal_stop
python3 $R/src16/crl3_verify.py "$E16" "$W"; echo "DRY VERIFY rc=$?"

# --- leak-defect reproduction (rec15 D2 class): leaked sampler must make the
# next leg's pre-start gate refuse. Isolated subsession; throwaway LOG/REG.
W=dryleak; LOG=$E16/refuse_test.log; REG=$E16/refuse_registry; CAP_END=99999999999
echo ON > $E16/state_x
ZES_ENABLE_SYSMAN=1 $SAMPLER --interval-ms 100 --mem-every 5 --state-file $E16/state_x > $E16/leak.csv 2>&1 &
sleep 1
( crl3_leg leg_refuse -- fleg 2 ) ; echo "DRY REFUSE rc=$? (expect 40 = pre-start gate refused)"
grep -E "LEAK_PRESTART|PRECHECK" $LOG
echo "DRY after-abort-containment samplers=$(sc_count) (expect 0; trap containment swept)"
rm -f $E16/state_x
echo DRY_DONE
