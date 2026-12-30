#!/bin/bash
# S8-04 in-run gate (logic BYTE-IDENTICAL to s803_c1_gate.sh bundle fe25f3451, incl. R1 scoped
#   reading: C1 fa_anom on FA rows; non-FA rows must be in {0,16} -- CR finding-3 sentinel).
#   measured     -> probe level 1: C4 violation if any fa_mask_* != 0  (FATAL, per carry C4)
#   verification -> probe level 2 (short diagnostic run): mask columns allowed
# FATAL set = CR carry C1: fa_branch==-1, fa_anom!=0 ON FA-CALLED ROWS (fa_q_rows!=-1), fa_sparse==1
#   AND fa_branch in {7,8,9} (deviation-1 extension, row-wise on emitted columns; no auto bit exists),
#   plus structurally impossible values (branch outside -1..9) => stop-and-report (S8-01 rollback; no fudging).
# C1 fa_anom scoping (design arbitration, S8-03): non-FA rows under decode/verify labels carry bit4
#   (16) BY DESIGN -- CR S8-02 §2 finding 3 approval (unit test "agg: bit4 verify without FA calls").
#   Applying fa_anom!=0 to every emitted row would make any census-ON run self-stop; C1 reads on FA
#   rows. Non-FA rows must have fa_anom in {0,16} (bits0-3 are set inside note() only).
# WARN set = C1 signature expectations (sparse row: eff==2560 < n_kv, cap==2051): reported here,
#   judged on the desk against the probe_spec section-4 matrix (mismatch there -> rollback, not fudge).
# Exit 0 = clean, 41 = anomaly signature found (caller MUST abort the batch), 2 = usage/parse error.
set -u
TSV=${1:?usage: s804_c1_gate.sh TSV MODE}
MODE=${2:-measured}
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
      # CR-§2-approved-sentinel #3: non-FA row under decode/verify label carries bit4 (16) by design
      # (probe unit test "agg: bit4 verify without FA calls"; CR finding 3). bits0-3 are set inside
      # note() only -> any non-FA row with bits outside {bit4} is a real anomaly.
      if (an!=0 && an!=16) { e_an4++; if (e_an4<=5) e_an4s=e_an4s sprintf(" seq%d:anom%d", $1, an) }
      if (an==16) nfa16++
    }
    if (mode=="measured" && (mr!=0||mf!=0||mnz!=0)) { c4++; if (c4<=5) c4s=c4s " seq" $1 }
    if (b==-1)                    { e_m1++; if (e_m1<=5) e_m1s=e_m1s " seq" $1 }
    if (sp==1 && (b==7||b==8||b==9)) { e_sd++; if (e_sd<=5) e_sds=e_sds sprintf(" seq%d:b%d", $1, b) }
    if (b<0||b>9)                 { e_rng++ }
    if (sp==1 && !(eff<nk))       { w_eff++;  if (w_eff<=5) w_effs=w_effs " seq" $1 }
    if (sp==1 && eff!=2560)       { w_w++;    if (w_w<=5) w_ws=w_ws sprintf(" seq%d:%d", $1, eff) }
    if (sp==1 && cap!=2051)       { w_cap++;  if (w_cap<=5) w_caps=w_caps sprintf(" seq%d:%d", $1, cap) }
  }
  END {
    printf "rows=%d fa_rows(q!=-1)=%d nonFA_bit4sentinel=%d\n", rows+0, far+0, nfa16+0
    printf "FATAL branch=-1:%d [%s]\n", e_m1+0, substr(e_m1s,2)
    printf "FATAL FArow anom!=0:%d [%s]\n", e_an+0, substr(e_ans,2)
    printf "FATAL nonFA anom outside{0,16}:%d [%s]\n", e_an4+0, substr(e_an4s,2)
    printf "FATAL sparse&branch{7,8,9}:%d [%s]\n", e_sd+0, substr(e_sds,2)
    printf "FATAL branch_out_of_range(-1..9):%d\n", e_rng+0
    printf "WARN sparse&!(eff<n_kv):%d [%s]\n", w_eff+0, substr(w_effs,2)
    printf "WARN sparse&eff!=2560:%d [%s]\n", w_w+0, substr(w_ws,2)
    printf "WARN sparse&cap!=2051:%d [%s]\n", w_cap+0, substr(w_caps,2)
    printf "C4(%s) mask_cols_nonzero_rows:%d [%s]\n", mode, c4+0, substr(c4s,2)
    if ((e_m1+e_an+e_an4+e_sd+e_rng)==0 && (mode!="measured" || (c4+0)==0)) print "GATE_VERDICT: PASS"
    else print "GATE_VERDICT: STOP"
  }' "$TSV")
echo "$out"
if echo "$out" | grep -q "GATE_VERDICT: PASS"; then exit 0; else exit 41; fi
