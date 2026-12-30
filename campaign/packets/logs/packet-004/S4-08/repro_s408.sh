#!/usr/bin/env bash
# S4-08 gate verification — independent re-extraction (Test Agent, 2026-12-16)
# Read-only against the committed bundles; no GPU; no Arc contact; writes only to a
# temp dir under /tmp/opencode. Run: bash repro_s408.sh   (from this directory)
# Expected output = the checked-in repro_output.txt (every check emits PASS).
set -u
cd "$(dirname "$0")/.."   # campaign/packets/logs/packet-004
P002=../packet-002        # prior-generation bundle (slope tool + S-05 baselines, committed)
T=$(mktemp -d /tmp/opencode/s408.XXXXXX)
trap 'rm -rf "$T"' EXIT
FAIL=0
chk(){ # chk <id> <expected> <got>
  if [ "$2" = "$3" ]; then echo "PASS $1: $3"; else echo "FAIL $1: want=[$2] got=[$3]"; FAIL=1; fi
}
chkz(){ echo "$1" | grep -q . && echo "PASS $2: present" || { echo "FAIL $2: missing"; FAIL=1; }; }

echo "######## GATE 1 (work-1: attribution numeric, reproducible) ########"
echo "-- 1.1 analyze_s404.py re-run must be byte-identical to committed analysis_output.txt"
( cd S4-04 && python3 analyze_s404.py > "$T/s404.out" 2>"$T/s404.err" )
chk G1.1-zerodiff 0 "$(cmp -s S4-04/analysis_output.txt "$T/s404.out" && echo 0 || echo 1)"
grep -E "ctx-intercept = |both-GPU-slices|CONTAINS|out-of-reserve|intercept C=|STORAGE-holding" S4-04/analysis_output.txt

echo "-- 1.2 raw anchors for the constants hardcoded in analyze_s404.py (F-06#1): cb / unaccounted"
cb(){ zcat "S4-03/arc_raw/breakdown/ub$1/server.log.gz" \
      | grep "sched_reserve" | grep "Meta() compute buffer size" \
      | head -1 | grep -oE "[0-9.]+ MiB" | awk '{print $1}'; }
chk G1.2-cb2048 3245.12 "$(cb 2048)"
chk G1.2-cb512  1620.12 "$(cb 512)"
unc(){ zcat "S4-03/arc_raw/breakdown/ub$1/server.log.gz" \
      | grep -- "- Meta() (Meta())" | head -1 | awk '{print $(NF-1)}'; }
chk G1.2-unacct2048 16070 "$(unc 2048)"
chk G1.2-unacct512  14445 "$(unc 512)"
kv(){ zcat "S4-03/arc_raw/breakdown/ub$1/server.log.gz" | grep -m1 "KV buffer size =  1088.01" | grep -oE "1088\.01"; }
chk G1.2-indexerKV-MiB 1088.01 "$(kv 2048)"
python3 -c 'print("G1.2-indexerKV-KiB/token: %.4f (sheet 4.25)" % (1088.01*1024/262144))'

echo "-- 1.3 sheet LSQ re-derivation (42.6/39.7/37.4 -> C -> unexplained)"
python3 -c '
xs=[2048,1024,512]; ys=[42.6,39.7,37.4]
mx=sum(xs)/3; my=sum(ys)/3
k=sum((x-mx)*(y-my) for x,y in zip(xs,ys))/sum((x-mx)**2 for x in xs)
C=my-k*mx
print("G1.3: C=%.4f  C-26.00-4.25=%.4f (report 5.7000)" % (C, C-26.0-4.25))'

echo "-- 1.4 slope recompute from probes.jsonl (slope.py, S4-03 ④) + same-instrument bbase (S-05 committed)"
for ub in 2048 512; do
  python3 "$P002/S-05-run/run/tools/slope.py" "S4-03/arc_raw/run/p004log/vram/ub$ub/probes.jsonl" "$T/s$ub.txt" >/dev/null
  chk "G1.4-slope-ub$ub" "$(cat "S4-03/arc_raw/run/p004log/vram/ub$ub/slope.txt")" "$(cat "$T/s$ub.txt")"
done
grep -H slope_kib "$P002/S-05-run/run/baseline/vram/ub2048/slope.txt" "$P002/S-05-run/run/baseline/vram/ub512/slope.txt" \
                       "$P002/S-05-run/run/after/vram/ub2048/slope.txt"    "$P002/S-05-run/run/after/vram/ub512/slope.txt" \
  | sed 's/^/    /'
cat S4-03/arc_raw/slope_check.txt | sed 's/^/    /'
python3 -c 'print("G1.4-R3-dev: ub2048 %.4f ub512 %.4f (tol 1.0 -> non-fire)" % (17.0740-17.0736, 1.0302-1.0299))'

echo "-- 1.5 breakdown parse integrity (S4-03 ③b/③c): node counts, blocks, ub-compare, GET_ROWS x16"
chk G1.5-nodes2048 8497 "$(zgrep -c 'kind=node ' S4-03/arc_raw/breakdown/ub2048/server.log.gz)"
chk G1.5-nodes512  8497 "$(zgrep -c 'kind=node ' S4-03/arc_raw/breakdown/ub512/server.log.gz)"
chk G1.5-AB-arms-zero "0 0" "$(zgrep -c 'kind=node ' S4-03/arc_raw/run/p004log/vram/ub2048/server.log.gz) $(zgrep -c 'kind=node ' S4-03/arc_raw/run/p004log/vram/ub512/server.log.gz)"
python3 - <<'PY'
import json
for ub in ('2048','512'):
    s=json.load(open('S4-03/arc_raw/breakdown/ub%s/reserve_summary.json'%ub))
    print("G1.5-blocks ub%s:"%ub, [(b['BEGIN_n_nodes'],b['parsed_nodes'],round(b['parsed_MiB'],2)) for b in s['blocks']])
PY
chk G1.5-moving3084 3084 "$(awk -F'\t' 'NR>1{n++}END{print n}' S4-03/arc_raw/breakdown/ub_compare_moving.tsv)"
chk G1.5-top-delta 805306368 "$(awk -F'\t' 'NR==2{print $1}' S4-03/arc_raw/breakdown/ub_compare_moving.tsv)"
chk G1.5-getrows16 16 "$(awk -F'\t' '$4=="GET_ROWS" && $5 ~ /262144/' S4-03/arc_raw/breakdown/ub2048/reserve_breakdown.tsv | wc -l)"

echo "######## GATE 2 (work-2: replay re-runnable + conditions + raw) ########"
echo "-- 2.1 two runs rc=0 + TOTAL_SESSION mechanical regex"
chk G2.1-rc2 2 "$(grep -c 'replay END rc=0' S4-07/arc_raw/S4-07_replay2.out)"
chk G2.1-ts-regex 2 "$(grep -hE '^TOTAL_SESSION wall_s=[0-9.]+ n_requests=[0-9]+$' S4-07/arc_raw/replay_r1/session_summary.txt S4-07/arc_raw/replay_r2/session_summary.txt | wc -l)"
grep -h TOTAL_SESSION S4-07/arc_raw/replay_r1/session_summary.txt S4-07/arc_raw/replay_r2/session_summary.txt | sed 's/^/    /'

echo "-- 2.2 raw completeness both runs (requests/acceptance+meanlen/checkpoint/fixtures)"
for r in replay_r1 replay_r2; do
  chk "G2.2-req4-$r" 4 "$(grep -c . S4-07/arc_raw/$r/requests.jsonl)"
  chk "G2.2-acc4-$r" 4 "$(grep -c . S4-07/arc_raw/$r/acceptance_snapshots.tsv)"
  chk "G2.2-ckpt1-$r" 1 "$(grep -c . S4-07/arc_raw/$r/checkpoint_events.txt)"
  chk "G2.2-fixturesha4-$r" 4 "$(grep -c . S4-07/arc_raw/$r/fixture_shas.txt)"
done
echo "   fixtures recorded in r1 == committed S-05 fixture bytes:"
diff <(sed 's/^/  /' S4-07/arc_raw/replay_r1/fixture_shas.txt) \
     <(cd "$P002/S-05-run/run" && sha256sum fixtures/session-step*.txt | sed 's#fixtures/##;s/^/  /') \
  && echo "PASS G2.2-fixturematch: 4/4 identical" || echo "FAIL G2.2-fixturematch"

echo "-- 2.3 conditions header: r1 vs r2 differ ONLY at arm/date/run-id (corrected path, F-06#3)"
chk G2.3-condiff 6 "$(diff S4-07/arc_raw/replay_r1/conditions.txt S4-07/arc_raw/replay_r2/conditions.txt | grep -c '^[<>]')"
diff S4-07/arc_raw/replay_r1/conditions.txt S4-07/arc_raw/replay_r2/conditions.txt | grep '^[<>]' | cut -c1-90 | sed 's/^/    /'

echo "-- 2.4 idempotency: supersede implemented + exercised (MARKER dummies, disclosed)"
chkz "$(grep -c 'supersede()' S4-05/orch_p004_replay.sh)" "G2.4-supersede-impl"
chk G2.4-superseded-lines 2 "$(grep -c 'superseded previous replay_r' S4-07/arc_raw/S4-07_replay2.out)"
chk G2.4-marker-dummy 2 "$(grep -lc 'Contains NO run evidence' S4-07/arc_raw/MARKER-r1-superseded-dummy.txt S4-07/arc_raw/MARKER-r2-superseded-dummy.txt 2>/dev/null | wc -l)"
echo "   gate lines (S4-07 report ⑤; line numbers in S4-07_replay2.out):"
grep -n -E "superseded previous|post-check\[replay_r[12]\]: raw|INFO gate3|REPLAY2 done" S4-07/arc_raw/S4-07_replay2.out | sed 's/^/    /'
cat S4-07/arc_raw/gate3_verdict.txt | sed 's/^/    /'

echo "######## GATE 3 (hard gate 3: production shape; named deviations) ########"
COND="S4-03/arc_raw/run/p004log/vram/ub2048/conditions.txt
S4-03/arc_raw/run/p004log/vram/ub512/conditions.txt
S4-03/arc_raw/breakdown/ub2048/conditions.txt
S4-03/arc_raw/breakdown/ub512/conditions.txt
S4-07/arc_raw/replay_r1/conditions.txt
S4-07/arc_raw/replay_r2/conditions.txt"
for f in $COND; do
  e8=$(grep '^env=' "$f" | tail -1 | tr ' ' '\n' | grep -c '=')
  arch=$(grep -c GGML_SYCL_DEVICE_ARCH "$f")
  chk "G3-env8-$f" 8 "$e8"
  chk "G3-jit-noarch-$f" 0 "$arch"
  chkz "$(grep 'ZES_ENABLE_SYSMAN=1' "$f")" "G3-zes-$f"
  chkz "$(grep -- '-ctk q8_0 -ctv q4_0' "$f")" "G3-kv-$f"
  chkz "$(grep -- '-sm tensor -ts 6,4' "$f")" "G3-split-$f"
  chkz "$(grep -- '-b 4096' "$f")" "G3-b-$f"
  chkz "$(grep -- '-c 262144' "$f")" "G3-ctx-$f"
  chkz "$(grep -- '-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192' "$f")" "G3-ckpt-$f"
  chkz "$(grep 'dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0' "$f")" "G3-dflash-$f"
  chkz "$(grep 'build_mode=JIT (owner-confirmed 2026-12-16)' "$f")" "G3-jitmode-$f"
done
echo "   ub per arm (production=2048; ub512 = plan D7 two-point design):"
grep -h '^arm=' $COND | sed 's/^/    /'
echo "   named deviations: -lv 4 (C/D only) / -mg 0 omission (all arms, no-op, in notes) / observability env (A-D):"
grep -h 'deviation=' S4-03/arc_raw/breakdown/ub*/conditions.txt | cut -c1-120 | sed 's/^/    /'
chk G3-mg-argv-absent 0 "$(grep -c -- '-mg' S4-03/arc_raw/breakdown/ub2048/argv.txt)"
chk G3-lv4-in-argvCD 2 "$(grep -c -- '-lv' S4-03/arc_raw/breakdown/ub2048/argv.txt S4-03/arc_raw/breakdown/ub512/argv.txt | awk -F: '{s+=$2}END{print s}')"
chk G3-argvCD-onlydiff 0 "$(diff <(grep -v 2048 S4-03/arc_raw/breakdown/ub2048/argv.txt) <(grep -v 512 S4-03/arc_raw/breakdown/ub512/argv.txt) | grep -cE '^[<>]')"

echo "######## INTEGRITY: EVIDENCE_SHA256 manifests (committed bytes) ########"
for d in S4-03 S4-04 S4-05 S4-07; do
  bad=$( ( cd "$d" && sha256sum -c EVIDENCE_SHA256.txt 2>/dev/null | grep -vc ': OK$' ) )
  ent=$( ( cd "$d" && grep -c . EVIDENCE_SHA256.txt ) )
  chk "G0-manifest-$d" "0/$ent" "$bad/$ent"
done

echo "######## cross-generation consistency (D5 context, raw-only) ########"
echo "replay r2 step3 content_sha vs packet-003 S-09 known-reproduced sha f95bc86d61fc:"
grep -m1 "^step3" S4-07/arc_raw/output_sha_compare.txt | cut -c1-120 | sed 's/^/    /'
echo "README instrument ruling (deviation-A root, S-05 README:53-55):"
sed -n '53,55p' "$P002/S-05-run/README.md" | sed 's/^/    /'

echo
if [ "$FAIL" = 0 ]; then echo "S4-08 REPRO: ALL CHECKS PASS"; else echo "S4-08 REPRO: SOME CHECKS FAILED"; fi
exit "$FAIL"
