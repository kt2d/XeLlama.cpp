#!/usr/bin/env bash
# S8-11 result-008 cited-value re-extraction — ALL commands offline, READ-ONLY, run 2026-12-20
# from the repo root on the pinned evidence tree (branch campaign-2026-12 @ c03ae3045 + this bundle).
# Output of the full run is kept verbatim next to this script: reextract_out.txt.
set -u
L=campaign/packets/logs/packet-008
echo "### (a) gate headline values (median-primary / sens / mean; analysis-out §8)"
echo "--- W3 (40k) ---"
sed -n '/== 8) matched reduction/,/short dev1 gate-vs-base/p' $L/S8-08/analysis/analysis-out.txt
echo "--- W4 (108k) ---"
sed -n '/== 8) matched reduction/,/w4_k108_gate         rounds/p' $L/S8-09/analysis/analysis-out.txt

echo
echo "### (b) Test independent re-derivation verdict + recommended wording (git-WORKFLOW doc, not in git)"
grep -n "verdict: 乖離 0\|^## §S8-10" .workflow_doc/35_test.md
sed -n '/^> \*\*ゲート到達は実測確定\*\*/p' .workflow_doc/35_test.md | head -c 4000; echo

echo
echo "### (c) raw TSV recount (rows x cols, raw-vs-evidence) + rounds"
grep -n "rows=" $L/S8-08/analysis/analysis-out.txt $L/S8-09/analysis/analysis-out.txt | sed 's/analysis-out.txt:[0-9]*://'
grep -n "rounds per dev" $L/S8-09/analysis/analysis-out.txt

echo
echo "### (d) greedy sha genealogy + control NOT triggered"
grep -n "vs genealogy\|IDENTICAL\|sha exact-match" $L/S8-08/analysis/analysis-out.txt $L/S8-09/analysis/analysis-out.txt $L/S8-08/arc_evidence/batch.out $L/S8-09/arc_evidence/batch.out | grep -v replay | tail -14
echo "sha_arbitration/base_replay artifacts across all p008 evidence (expect 0): $(find $L/S8-08 $L/S8-09 -name 'sha_arbitration*' -o -name '*base_replay*' 2>/dev/null | wc -l)"

echo
echo "### (e) firing / ride tables (probe cols 54-64 recounted from raw)"
sed -n '/== 4) ride table/,/== 5)/p' $L/S8-09/analysis/analysis-out.txt
sed -n '/== 4) ride table/,/== 5)/p' $L/S8-08/analysis/analysis-out.txt

echo
echo "### (f) Delta-1 fail-safe evidence: inherited-FATAL rows in the preserved aborted TSV"
gunzip -c $L/S8-08/arc_evidence/census-aborted1/w3_warm_dbg_gate.tsv.gz | \
  awk -F'\t' 'NR>1 && $55==1 && ($54==7||$54==8||$54==9){c++} END{print "sparse&{7,8,9} rows:", c+0}'

echo
echo "### (g) DEBUG union bounds: OVERFLOW=0 + h_cnt ranges (384 decode lines per window)"
grep -n "OVERFLOW" $L/S8-08/analysis/analysis-out.txt $L/S8-09/analysis/analysis-out.txt | grep -v "^.*C1"

echo
echo "### (h) acceptance identity (per-arm facts, requests.jsonl-derived) + cross-window"
sed -n '/== 1) per-arm facts/,/== 2)/p' $L/S8-08/analysis/analysis-out.txt | grep -v "^== 2"
sed -n '/== 1) per-arm facts/,/== 2)/p' $L/S8-09/analysis/analysis-out.txt | grep -v "^== 2"

echo
echo "### (i) firing/read-width canon re-execution (S8-05; rc=0 FAIL=0 expected)"
( cd $L/S8-05 && python3 analysis/fa_reads.py > /tmp/s811_fa_reads_out.txt 2>&1; echo "rc=$?" )
grep -n "FAIL COUNT\|53.30\|19.60\|1.248" /tmp/s811_fa_reads_out.txt | head
diff -q /tmp/s811_fa_reads_out.txt $L/S8-05/analysis/fa_reads_out.txt && echo "fa_reads_out: byte-identical to committed evidence"

echo
echo "### (j) design-memo anchors (yardstick, model band, thresholds, gate reach)"
grep -n "38.97 ms/round @108k\|17,408(q4)\|gate 必要削減\|上界 \*\*45.3%\|上界 \*\*25.1%\|22% 実現\|176.7 ms" $L/S8-06/analysis/design_memo.md | head

echo
echo "### (k) GPU actual usage total recomputed from timeline.txt (span defs + longest request walls)"
python3 - <<'EOF'
import datetime as dt
P = 'campaign/packets/logs/packet-008/%s/arc_evidence/timeline.txt'
def ts(l): return dt.datetime.fromisoformat(l.split()[0].rstrip('Z')+'+00:00')
def load(w): return open(P%w).read().splitlines()
def span_w1w2(L):  # BATCH_START -> BATCH_DONE
    a=[l for l in L if 'BATCH_START' in l][0]; b=[l for l in L if 'BATCH_DONE' in l][-1]
    return (ts(b)-ts(a)).total_seconds()/60
def span_w34(L):   # last 'BATCH batch_start' -> last 'BATCH batch_done' (last complete batch)
    a=[l for l in L if 'BATCH batch_start' in l][-1]; b=[l for l in L if 'BATCH batch_done' in l][-1]
    return (ts(b)-ts(a)).total_seconds()/60
def maxreq(L):     # longest request_send -> request_done (real in-request GPU time)
    m=0; who=''
    send={}
    for l in L:
        if 'request_send' in l: send[l.split()[1]]=ts(l)
        if 'request_done' in l:
            d=ts(l)-send.get(l.split()[1], ts(l))
            if d.total_seconds()>m: m,who=d.total_seconds(), l.split()[1]
    return m, who
w1,w2,w3,w4=(load(x) for x in ('S8-03','S8-04','S8-08','S8-09'))
s1,s2,s3,s4=span_w1w2(w1),span_w1w2(w2),span_w34(w3),span_w34(w4)
occ3=(ts([l for l in w3 if 'BATCH batch_done' in l][-1])-ts([l for l in w3 if 'phase0 done' in l][0])).total_seconds()/60
for n,s in (('W1',s1),('W2',s2),('W3',s3),('W4',s4)):
    L={'W1':w1,'W2':w2,'W3':w3,'W4':w4}[n]
    m,who=maxreq(L)
    print(f'{n} span {s:.2f} min | longest request wall {m/60:.1f} min ({m:.1f}s, arm {who})')
print(f'W3 occupancy incl. two aborted attempts: {occ3:.1f} min (reported; envelope uses the 33.48 complete-batch span)')
print(f'TOTAL (W1+W2+W3+W4 spans) = {s1+s2+s3+s4:.1f} min vs approved envelope 130-210')
EOF

echo
echo "### (l) assets, non-merge, no-push, diffs (git read-only)"
git rev-parse p008-probe p008-fa p008-fa-meas
for b in p008-probe p008-fa p008-fa-meas; do git merge-base --is-ancestor $b campaign-2026-12 && echo "$b MERGED?!" || echo "$b NOT-merged"; done
for b in p008-probe p008-fa p008-fa-meas; do echo "$b remote-contains: [$(git branch -r --contains $b 2>/dev/null | tr -d '\n')]"; done
echo "probe diff vs p007-census2:"; git diff --shortstat 54dfcb425 9d4a7a986
echo "p008-fa production diff (ggml/ only):"; git diff --shortstat 6b470bb6e fa6f0e67f -- ggml/
echo "p008-fa full commit diff:"; git diff --shortstat 6b470bb6e fa6f0e67f
git log --oneline --reverse 805bb1dd4..c03ae3045 | awk '{print $1}' | tr '\n' ' '; echo

echo
echo "### (m) JIT steady + VRAM + guards/identity counts"
cat $L/S8-08/arc_evidence/jit_steady.txt $L/S8-09/arc_evidence/jit_steady.txt
grep -n "min_free" $L/S8-09/analysis/analysis-out.txt | head -3
echo "guards OK counts: W3 batch.out=$(grep -c 'guards OK' $L/S8-08/arc_evidence/batch.out) phase0=$(grep -c 'guards' $L/S8-08/arc_evidence/phase0_guards.txt) | W4 batch.out=$(grep -c 'guards OK' $L/S8-09/arc_evidence/batch.out) phase0=$(grep -c 'guards OK' $L/S8-09/arc_evidence/phase0_guards.txt) postwindow=$(grep -c 'guards OK' $L/S8-09/arc_evidence/phase0b_postwindow.txt)"
echo "bin re-check MATCH: W3 batch.out=$(grep -c 'bin re-check MATCH' $L/S8-08/arc_evidence/batch.out) | W4 batch.out=$(grep -c 'bin re-check MATCH' $L/S8-09/arc_evidence/batch.out)"
grep -n "TEST_S807_GATE_OK" $L/S8-07/evidence/run_phaseA.txt

echo
echo "### (n) analyzer FAIL summaries (both windows: none expected)"
grep -A1 "FAIL summary" $L/S8-08/analysis/analysis-out.txt $L/S8-09/analysis/analysis-out.txt
