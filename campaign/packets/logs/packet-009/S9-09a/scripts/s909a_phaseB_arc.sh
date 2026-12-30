#!/bin/bash
# [TAG_P009_ABLATE] S9-09a phaseB (Arc): host unit suite + device micro-smoke arms
# (real SYCL dispatch, us-level work only) + OFF census byte-identity + rc=134
# fail-CLOSED arms against the real library via the smoke binary. No model, no
# llama-server contact. JIT deltas around smoke arms are recorded and DISCLOSED.
set -u
W=/mnt/nvme/XeLlama.cpp/.packet002/wt-p009ablate
X=/mnt/nvme/XeLlama.cpp/.packet002/xfer-s909a
S=$X/evid-B
B=p009ablate
mkdir -p "$S"
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
FAIL=0
fail(){ echo "FAIL: $*"; FAIL=$((FAIL+1)); }
NEOCACHE=$HOME/.cache/neo_compiler_cache
neo(){ find "$NEOCACHE" -type f 2>/dev/null | wc -l | tr '\n' ' '; du -sk "$NEOCACHE" 2>/dev/null | cut -f1; }
set +u
source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$W/$B/bin"

say "guards"
pgrep -a llama-server > "$S/guard_server_running.txt" 2>&1 || true
echo "guard: llama-server procs=$(wc -l < "$S/guard_server_running.txt") (expect 0)"

say "host unit suite (p009_ablate/build_test.sh)"
( cd "$W" && BUILD_DIR=$B bash p009_ablate/build_test.sh "$W" "$S/unit.txt" ) \
  && log "unit suite rc=0" || { fail "unit suite"; tail -30 "$S/unit.txt"; }

say "build s909a_smoke (links the BUILT libggml/libggml-sycl)"
icpx -std=c++17 -O1 -fsycl "$W/p009_ablate/probe/s909a_smoke.cpp" \
  -I "$W/ggml/include" \
  -L "$W/$B/bin" -Wl,-rpath,"$W/$B/bin" \
  -lggml -lggml-base -pthread -o "$X/s909a_smoke" 2>&1 | tee "$S/smoke_compile.log"
[ -x "$X/s909a_smoke" ] || { fail "smoke compile"; exit 1; }

run_smoke(){ # name [extra env...]  - census path fixed per name, ablate defaults OFF
  local n=$1; shift
  local ct="$S/$n-census.tsv"
  rm -f "$ct" "$S/$n-sub.tsv"
  echo "--- SMOKE $n: extra env: $* ---" | tee -a "$S/arms.log"
  local pre; pre="$(neo)"
  ( cd /home/opencode && env GGML_SYCL_GRAPH_CENSUS="$ct" "$@" timeout 180 "$X/s909a_smoke" ) > "$S/$n.out" 2> "$S/$n.err"
  local rc=$?
  local post; post="$(neo)"
  local rows=0; [ -e "$ct" ] && rows=$(( $(wc -l < "$ct") - 1 ))
  echo "  rc=$rc census_rows=$rows neo_pre=[$pre] neo_post=[$post]" | tee -a "$S/arms.log"
}

say "SMOKE off-arm (no ablate env): 53-col census byte-identical to W2 canon header"
run_smoke off
grep -q SMOKE_OK "$S/off.out" || fail "off arm not SMOKE_OK"
head -1 "$S/off-census.tsv" > "$S/off-header.txt"
cmp "$S/off-header.txt" "$X/canon53-header.txt" \
  && log "off-arm 53-col header == W2 canon (byte)" || fail "off header != W2 canon bytes"
grep -q "P009_ABLATE" "$S/off.err" && fail "off arm printed an ablate banner" || log "off arm silent banner OK"

say "SMOKE abl_fa-arm: 59 cols; B1-gated FA skip; firing signature (mask=32)"
run_smoke abl_fa P009_ABLATE=fa
grep -q SMOKE_OK "$S/abl_fa.out" || fail "abl_fa arm not SMOKE_OK"
grep -q "armed: mask=fa" "$S/abl_fa.err" || fail "abl_fa missing startup banner"
head -1 "$S/abl_fa-census.tsv" > "$S/abl_fa-header.txt"
# byte prefix = canon53 WITHOUT its trailing newline (the abl row has \t at that offset):
NPFX=$(( $(stat -c%s "$X/canon53-header.txt") - 1 ))
head -c "$NPFX" "$S/abl_fa-header.txt" | cmp - <(head -c "$NPFX" "$X/canon53-header.txt") \
  && log "abl_fa header keeps the 53-col byte prefix" || fail "abl_fa header prefix broken"
python3 - "$S/abl_fa-census.tsv" <<'PY' || fail "abl_fa TSV audit"
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter="\t"))
assert len(rows) == 3, f"rows={len(rows)}"
assert rows[0]["abl_mask"] == "32" and rows[2]["abl_mask"] == "32"
assert rows[0]["abl_skip_fa"] == "0", "row1 (pre-B1) must NOT skip"
assert int(rows[1]["n_idx_topk"]) >= 1, "row2 must carry TOP_K (B1 boundary)"
assert rows[1]["abl_skip_fa"] == "0", "arming row itself fully dispatched"
assert rows[2]["abl_skip_fa"] == "1", "row2 close -> row3 FA skipped once"
assert rows[2]["n_fa"] == "1", "n_fa stays the as-built prepass count"
assert rows[0]["row_kind"] == "target" and rows[2]["row_kind"] == "target"
for r in rows:
    assert r["abl_skip_idx_topk"] == "0" and r["abl_skip_copy"] == "0" \
       and r["abl_skip_gdn_conv"] == "0" and r["abl_skip_small"] == "0"
    assert r["cov_gap"] == "0"
print("ABL_FA TSV AUDIT OK: B1 gate + firing signature + n_*/cov_gap unchanged")
PY

say "SMOKE probe-arm (no ablate): 64 cols byte-identical to p008 canon armed header"
run_smoke probe GGML_SYCL_FA_PROBE=1
grep -q SMOKE_OK "$S/probe.out" || fail "probe arm not SMOKE_OK"
head -1 "$S/probe-census.tsv" > "$S/probe-header.txt"
cmp "$S/probe-header.txt" "$X/canon64-header.txt" \
  && log "probe-only 64-col header == p008 canon (byte)" || fail "probe-only header != p008 canon"

say "SMOKE abl_probe-arm: 70 cols, abl block BEFORE fa probe block; skip fires"
run_smoke abl_probe P009_ABLATE=fa GGML_SYCL_FA_PROBE=1
grep -q SMOKE_OK "$S/abl_probe.out" || fail "abl_probe arm not SMOKE_OK"
python3 - "$S/abl_probe-census.tsv" "$X/canon53-header.txt" <<'PY' || fail "abl_probe TSV audit"
import csv, sys
hdr = open(sys.argv[1]).readline().rstrip("\n").split("\t")
c53 = open(sys.argv[2]).read().rstrip("\n").split("\t")
assert len(hdr) == 70, f"cols={len(hdr)}"
assert hdr[:53] == c53
assert hdr[53:59] == ["abl_mask","abl_skip_fa","abl_skip_idx_topk","abl_skip_gdn_conv","abl_skip_copy","abl_skip_small"]
assert hdr[59] == "fa_branch" and hdr[-1] == "fa_mask_nonzero_finite"
rows = list(csv.DictReader(open(sys.argv[1]), delimiter="\t"))
assert rows[2]["abl_skip_fa"] == "1" and rows[2]["fa_branch"] in ("0","100","120","150","200","300")
print("ABL_PROBE TSV AUDIT OK: 53+6+11 order; skipped-row fa fields keep defaults (fa_branch=%s)" % rows[2]["fa_branch"])
PY

say "SMOKE abl_split-arm (allowed co-mount): sub stream + ablation together"
run_smoke abl_split P009_ABLATE=fa P009_CPY_SPLIT="$S/abl_split-sub.tsv"
grep -q SMOKE_OK "$S/abl_split.out" || fail "abl_split arm not SMOKE_OK"
[ -e "$S/abl_split-sub.tsv" ] || fail "abl_split: sub stream not created"
python3 - "$S/abl_split-census.tsv" "$S/abl_split-sub.tsv" <<'PY' || fail "abl_split audit"
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter="\t"))
assert rows[2]["abl_skip_fa"] == "1"
lines = open(sys.argv[2]).read().splitlines()
subs = [l for l in lines if l.startswith("P009_SUB")]
chk  = [l for l in lines if l.startswith("P009_CHK")]
skp  = [l for l in lines if l.startswith("P009_SKIP")]
# CPY nodes exist on both FA-graph dispatches (rows 1 and 3); CHK flushes for every
# row whose sub buffer opened. Skip MODE is off (no P009_SKIP) even though ablation fired.
assert len(subs) >= 2, f"sub lines={len(subs)} (CPY nodes expected)"
assert len(chk) >= 2, f"chk rows={len(chk)}"
assert len(skp) == 0, "P009_SKIP lines while skip mode OFF"
print(f"ABL_SPLIT AUDIT OK: co-mount works (sub lines={len(subs)}, chk rows={len(chk)}, skip lines=0)")
PY

say "SMOKE census-column invariance recap"
for n in off abl_fa probe abl_probe; do
  head -1 "$S/$n-census.tsv" | awk -v n=$n -F'\t' '{print n": census columns="NF}' | tee -a "$S/arms.log"
done

say "fail-CLOSED arms (abort BEFORE any census file creation; rc=134 + CONFIG ERROR)"
badarm(){ # name env...
  local n=$1; shift
  rm -f "$S/$n-census.tsv"
  ( cd /home/opencode && env GGML_SYCL_GRAPH_CENSUS="$S/$n-census.tsv" "$@" timeout 120 "$X/s909a_smoke" ) > "$S/$n.out" 2> "$S/$n.err"
  local rc=$?
  local cf=not-created; [ -e "$S/$n-census.tsv" ] && cf=created
  echo "$n rc=$rc files=$cf (expect rc=134 not-created)" | tee -a "$S/arms.log"
  [ "$rc" = "134" ] || fail "$n rc=$rc != 134"
  [ "$cf" = "not-created" ] || fail "$n created census file before abort"
  grep -q "CONFIG ERROR" "$S/$n.err" || fail "$n missing CONFIG ERROR banner"
}
badarm bad_copy       P009_ABLATE=copy
badarm bad_lm_head    P009_ABLATE=lm_head
badarm bad_no_token   P009_ABLATE=,
badarm bad_unknown    P009_ABLATE=zzz
badarm bad_mix        P009_ABLATE=fa,copy
badarm bad_with_skip  P009_ABLATE=fa P009_SKIP=1
badarm bad_p007_ablate  P007_ABLATE=fa
badarm bad_p007_measm P007_MEAS_MODE=1
# bad_no_census needs the census UNSET (different pattern):
rm -f "$S/bad_no_census-census.tsv"
( cd /home/opencode && env -u GGML_SYCL_GRAPH_CENSUS P009_ABLATE=fa timeout 120 "$X/s909a_smoke" ) > "$S/bad_no_census.out" 2> "$S/bad_no_census.err"
rc=$?
echo "bad_no_census rc=$rc (expect 134)" | tee -a "$S/arms.log"
[ "$rc" = "134" ] || fail "bad_no_census rc=$rc != 134"
grep -q "CONFIG ERROR" "$S/bad_no_census.err" || fail "bad_no_census missing CONFIG ERROR banner"

echo
echo "phaseB FAIL=$FAIL"
exit $FAIL
