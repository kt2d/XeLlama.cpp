#!/bin/bash
# S8-08 in-run gate. Base logic inherited from s804_c1_gate.sh (byte-lineage of the FATAL set:
#   fa_branch==-1; fa_anom!=0 ON FA-CALLED ROWS (R1 scoping); non-FA rows fa_anom in {0,16}
#   (CR finding-3 sentinel); fa_sparse==1 AND branch in {7,8,9}; branch outside -1..9;
#   C4: any fa_mask_* != 0 on a level-1 arm).
# MODE-specific gate-arm readings (S8-07 rides; CR-S807 carry 5):
#   base  (QMAX unset): the S8-04 canon must hold EXACTLY — every sparse row is the legacy
#           q==1 ride: eff==2560. Any sparse row with 1<q<32 = the relaxed gate fired on a
#           qmax=1 arm => GATE LEAK => FATAL stop.
#   gate  (QMAX=4)    : sparse rides with q in {1..4} are legal. FATAL: sparse row with
#           q>4 && q<32 (rode beyond qmax — structurally impossible under the gate).
#           WARN (desk-judged, not auto-stop): eff != PAD-table(q) where
#           PAD-table = {1:2560, 2:4608, 3:6656, 4:8704}; !(eff<n_kv); cap!=2051 @long-ctx.
#           q==32 prefill-shaped rows keep the S8-04 WARN behavior (never seen in W1/W2).
#
# SPARSE x BRANCH legality (W3 finding, w3_warm_dbg_gate gate STOP 2026-12-19T18:59Z):
#   S8-04's FATAL set sparse&{7,8,9} was derived when ONLY the legacy q==1 ride existed
#   (post-gather selection then always lands on Xe2/sg8 -> codes 1/2). The probe core
#   header (p008_fa_probe_core.hpp L43-47) documents the GENERAL rule: a sparse call whose
#   POST-GATHER selection is outside {Xe2,sg8,MKL} KEEPS the dense code 7/8/9 WITH
#   fa_sparse=1. S8-07 multi-row union kernels dispatch per-q kernel classes (commit
#   fa6f0e67f: "B60 Xe2 Q<=31, A770 q=2 VEC / q>=3 TILE") -> on A770, q=2 rides stamp
#   8 (VEC) and q>=3 rides stamp 9 (TILE) with sparse=1: BY DESIGN, not an anomaly.
#   gate mode therefore FATALs on the legal-pair table {(q,b): 1->{1,2}, 2->{1,8},
#   3->{1,9}, 4->{1,9}} plus sparse&7 (onednn==0 is a gate precondition -> 7 impossible)
#   plus sparse&{4,5,6} (any dense/sparse-capable kernel would have stamped 1/2/3).
#   base mode KEEPS the exact S8-04 rule (legacy semantics; sparse&{8,9} stays FATAL).
# Exit 0 = clean, 41 = stop-and-report, 2 = usage/parse error.
set -u
TSV=${1:?usage: s808_c1_gate.sh TSV MODE}
MODE=${2:-gate}
[ "$MODE" = base ] || [ "$MODE" = gate ] || { echo "gate: MODE must be base|gate"; exit 2; }
[ -f "$TSV" ] || { echo "gate: TSV missing: $TSV"; exit 2; }
hdr=$(head -1 "$TSV")
nf=$(echo "$hdr" | awk -F'\t' '{print NF}')
[ "$nf" = 64 ] || { echo "gate: expected 64 columns, got $nf: $TSV"; exit 2; }
echo "$hdr" | awk -F'\t' '$54=="fa_branch" && $55=="fa_sparse" && $61=="fa_anom" {f=1} END{exit f?0:1}' \
  || { echo "gate: header columns 54/55/61 are not fa_branch/fa_sparse/fa_anom"; exit 2; }
out=$(awk -F'\t' -v mode="$MODE" '
  NR>1 {
    b=$54+0; sp=$55+0; qr=$56+0; nk=$57+0; eff=$58+0; cap=$59+0; an=$61+0;
    mr=$62+0; mf=$63+0; mnz=$64+0;
    rows++
    if (qr!=-1) {
      far++
      if (an!=0) { e_an++; if (e_an<=5) e_ans=e_ans sprintf(" seq%d:anom%d", $1, an) }
    } else {
      if (an!=0 && an!=16) { e_an4++; if (e_an4<=5) e_an4s=e_an4s sprintf(" seq%d:anom%d", $1, an) }
      if (an==16) nfa16++
    }
    if (mode!="verification" && (mr!=0||mf!=0||mnz!=0)) { c4++; if (c4<=5) c4s=c4s " seq" $1 }
    if (b==-1)                    { e_m1++; if (e_m1<=5) e_m1s=e_m1s " seq" $1 }
    if (sp==1 && b==7)            { e_sd++; if (e_sd<=5) e_sds=e_sds " seq" $1 }
    if (mode=="base" && sp==1 && (b==8||b==9)) { e_sd++; if (e_sd<=5) e_sds=e_sds sprintf(" seq%d:b%d", $1, b) }
    if (mode=="gate" && sp==1 && (b==4||b==5||b==6)) { e_sd++; if (e_sd<=5) e_sds=e_sds sprintf(" seq%d:b%d", $1, b) }
    if (mode=="gate" && sp==1 && qr>=1 && qr<=4) {
      okp = 0
      if (b==1) okp=1
      else if (qr==1 && b==2) okp=1
      else if (qr==2 && b==8) okp=1
      else if ((qr==3||qr==4) && b==9) okp=1
      if (!okp) { e_pair++; if (e_pair<=5) e_pairs=e_pairs sprintf(" seq%d:q%d:b%d", $1, qr, b) }
    }
    if (b<0||b>9)                 { e_rng++ }
    if (mode=="base" && sp==1 && qr>1 && qr<32) { e_leak++; if (e_leak<=5) e_leaks=e_leaks sprintf(" seq%d:q%d", $1, qr) }
    if (mode=="gate" && sp==1 && qr>4  && qr<32) { e_ride++; if (e_ride<=5) e_rides=e_rides sprintf(" seq%d:q%d", $1, qr) }
    if (sp==1 && !(eff<nk))       { w_eff++;  if (w_eff<=5) w_effs=w_effs " seq" $1 }
    if (sp==1) {
      exw = 0
      if (qr==1) exw=2560; else if (qr==2) exw=4608; else if (qr==3) exw=6656; else if (qr==4) exw=8704
      if (exw!=0 && eff!=exw)   { w_w++;    if (w_w<=5) w_ws=w_ws sprintf(" seq%d:q%d:eff%d!=%d", $1, qr, eff, exw) }
      if (qr>4 && qr<32 && eff!=2560) { w_w++; if (w_w<=5) w_ws=w_ws sprintf(" seq%d:q%d:eff%d", $1, qr, eff) }
    }
    if (sp==1 && cap!=2051)       { w_cap++;  if (w_cap<=5) w_caps=w_caps sprintf(" seq%d:%d", $1, cap) }
  }
  END {
    printf "rows=%d fa_rows(q!=-1)=%d nonFA_bit4sentinel=%d\n", rows+0, far+0, nfa16+0
    printf "FATAL branch=-1:%d [%s]\n", e_m1+0, substr(e_m1s,2)
    printf "FATAL FArow anom!=0:%d [%s]\n", e_an+0, substr(e_ans,2)
    printf "FATAL nonFA anom outside{0,16}:%d [%s]\n", e_an4+0, substr(e_an4s,2)
    printf "FATAL sparse&branch-illegal(%s):%d [%s]\n", mode, e_sd+0, substr(e_sds,2)
    printf "FATAL gate sparse&(q,b)-pair-illegal:%d [%s]\n", e_pair+0, substr(e_pairs,2)
    printf "FATAL branch_out_of_range(-1..9):%d\n", e_rng+0
    printf "FATAL base-arm gate-leak(sparse&1<q<32):%d [%s]\n", e_leak+0, substr(e_leaks,2)
    printf "FATAL gate-arm ride-beyond-qmax(sparse&4<q<32):%d [%s]\n", e_ride+0, substr(e_rides,2)
    printf "WARN sparse&!(eff<n_kv):%d [%s]\n", w_eff+0, substr(w_effs,2)
    printf "WARN sparse&eff!=PAD-table(q):%d [%s]\n", w_w+0, substr(w_ws,2)
    printf "WARN sparse&cap!=2051:%d [%s]\n", w_cap+0, substr(w_caps,2)
    printf "C4(%s) mask_cols_nonzero_rows:%d [%s]\n", mode, c4+0, substr(c4s,2)
    if ((e_m1+e_an+e_an4+e_sd+e_pair+e_rng+e_leak+e_ride)==0 && (c4+0)==0) print "GATE_VERDICT: PASS"
    else print "GATE_VERDICT: STOP"
  }' "$TSV")
echo "$out"
if echo "$out" | grep -q "GATE_VERDICT: PASS"; then exit 0; else exit 41; fi
