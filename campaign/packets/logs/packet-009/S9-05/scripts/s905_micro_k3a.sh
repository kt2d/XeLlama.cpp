#!/bin/bash
# [TAG_P009] S9-05 K3-A microbench: compile (if needed) + run the three-op production-shape
# timer against the p009-probe libs. GPU window only. JIT cache snapshots recorded around
# the run (runtime events disclosed, never attributed to the build; shape_table.md sec.JIT).
# Usage: bash s905_micro_k3a.sh <d> <h> <top_k> <kpool> "<label:nt:n_pool,...>"
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s905_lib.sh"
[ $# -eq 5 ] || bad "usage: s905_micro_k3a.sh <d> <h> <top_k> <kpool> \"scn[,scn...]\""
SRC=$SELF_DIR/../src/s905_k3a.cpp
X=$P002/xfer-s905
BIN905=$X/s905_k3a
OUT=$S905DIR/micro/k3a-$(date -u +%Y%m%dT%H%M%SZ).tsv
mkdir -p "$X" "$S905DIR/micro"

s905_setvars
guards
bin_check

say "compile s905_k3a (measurement-only tool) [skip if present with expected sha]"
if [ -x "$BIN905" ] && grep -q 1cfa5e70573ac46ba6fedfc41146cbfd3dbf3e30feb03ad841f8b35c8691f2bb "$X/k3a_bin_sha.txt" 2>/dev/null; then
  L "reuse prebuilt $BIN905"
else
  icpx -std=c++17 -O1 -fsycl "$SRC" \
    -I "$P002/wt-p009probe/ggml/include" \
    -L "$BINDIR" -Wl,-rpath,"$BINDIR" \
    -lggml -lggml-base -pthread -o "$BIN905" 2>&1 | tee "$X/k3a_compile.log"
  [ -x "$BIN905" ] || bad "microbench compile failed (see $X/k3a_compile.log)"
  sha256sum "$BIN905" > "$X/k3a_bin_sha.txt"
fi
sha256sum "$BIN905" | tee "$X/k3a_bin_sha_now.txt"

neob=$(neo_snap); echo "$neob" | tee "$S905DIR/micro/neo_before.txt"

say "run microbench: $*"
tl "k3a begin args=[$*]"
t0=$SECONDS
env -u GGML_SYCL_GRAPH_CENSUS -u P009_CPY_SPLIT -u P009_SKIP \
  -u P007_ABLATE -u P007_MEAS_MODE "$BIN905" "$@" > "$OUT" 2> "$OUT.stderr"
rc=$?
tl "k3a end rc=$rc wall_s=$((SECONDS - t0))"
tee "$OUT"
neoa=$(neo_snap); echo "$neoa" | tee "$S905DIR/micro/neo_after.txt"
L "microbench END rc=$rc wall_s=$((SECONDS - t0)) out=$OUT (neo $neob -> $neoa)"
tail -3 "$OUT.stderr" 2>/dev/null
guards
[ "$rc" = 0 ] || bad "microbench rc=$rc"
grep -q K3A_OK "$OUT" || bad "microbench output lacks K3A_OK"
exit 0
