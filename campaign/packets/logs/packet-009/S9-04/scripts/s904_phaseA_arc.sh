#!/bin/bash
# [TAG_P009] S9-04 phaseA (Arc): worktree verify -> apply p009 patch -> JIT snapshot ->
# cmake build (llama-server) -> bin identity -> JIT diff. No model, no server, no GPU
# compute beyond process-level device discovery.
set -u
W=/mnt/nvme/XeLlama.cpp/.packet002/wt-p009probe
X=/mnt/nvme/XeLlama.cpp/.packet002/xfer-s904
S=$X/evid-A
B=p009probe            # build dir inside worktree
export CMAKE_BUILD_PARALLEL_LEVEL=8
mkdir -p "$S"
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
FAIL=0
fail(){ echo "FAIL: $*"; FAIL=$((FAIL+1)); }
NEOCACHE=$HOME/.cache/neo_compiler_cache
neo(){ find "$NEOCACHE" -type f 2>/dev/null | wc -l | tr '\n' ' '; du -sk "$NEOCACHE" 2>/dev/null | cut -f1; }

say "guards"
pgrep -a llama-server > "$S/guard_server_running.txt" 2>&1 || true
echo "guard: llama-server procs=$(wc -l < "$S/guard_server_running.txt") (expect 0)"
systemctl is-active llama-server 2>/dev/null || true

say "worktree reset (idempotent rerun support)"
( cd "$W" && git checkout -- ggml/src/ggml-sycl/ggml-sycl.cpp 2>/dev/null || true
  rm -rf p009_probe ggml/src/ggml-sycl/p009_probe.hpp p009probe )
git -C "$W" status --porcelain | head -3

say "worktree state (expect branch p009-probe @ d29ab46d5)"
git -C "$W" rev-parse --abbrev-ref HEAD
git -C "$W" rev-parse HEAD
git -C "$W" status --porcelain | head -5

say "JIT cache snapshot PRE-BUILD"
NEO_BEFORE="$(neo)"; echo "neo_before: $NEO_BEFORE"

say "install p009 files + apply patch (fail-CLOSED anchors)"
mkdir -p "$W/p009_probe/probe"
install -m 0644 "$X/src/p009_probe.hpp"          "$W/ggml/src/ggml-sycl/p009_probe.hpp"
install -m 0644 "$X/src/p009_probe_README.md"    "$W/p009_probe/README.md"
install -m 0644 "$X/src/test_p009.cpp"           "$W/p009_probe/test_p009.cpp"
install -m 0644 "$X/scripts/build_test_p009.sh"  "$W/p009_probe/build_test.sh"
install -m 0644 "$X/src/s904_smoke.cpp"          "$W/p009_probe/probe/s904_smoke.cpp"
python3 "$X/scripts/apply_p009.py" "$W/ggml/src/ggml-sycl/ggml-sycl.cpp" || { echo "FATAL: apply_p009.py failed"; exit 2; }

say "diff stat + pure-additive check (deletions must be 0)"
git -C "$W" diff --stat | tail -3
git -C "$W" diff --numstat
DEL=$(git -C "$W" diff --numstat -- ggml/src/ggml-sycl/ggml-sycl.cpp | awk '{print $2}')
[ "$DEL" = "0" ] || fail "ggml-sycl.cpp has $DEL deleted lines (expected pure insertion)"
grep -c "TAG_P009" "$W/ggml/src/ggml-sycl/ggml-sycl.cpp" | xargs echo "TAG_P009 markers in ggml-sycl.cpp:"
grep -c "TAG_P009" "$W/ggml/src/ggml-sycl/p009_probe.hpp" | xargs echo "TAG_P009 markers in p009_probe.hpp:"

say "cmake configure"
set +u
source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
( cd "$W" && cmake -S . -B "$B" -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON \
    -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx \
    -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF \
    -DLLAMA_BUILD_SERVER=ON > "$S/configure.log" 2>&1 ) \
  && log "configure rc=0" || { fail "configure rc!=0"; tail -20 "$S/configure.log"; }

say "build (expect ~5 min)"
t0=$SECONDS
( cd "$W" && cmake --build "$B" -j 8 > "$S/build.log" 2>&1 ) \
  && log "build rc=0 wall_s=$((SECONDS - t0))" || { fail "build rc!=0"; tail -40 "$S/build.log"; }

say "JIT cache snapshot POST-BUILD (expect identical to PRE: $NEO_BEFORE)"
NEO_AFTER="$(neo)"; echo "neo_after: $NEO_AFTER"
[ "$NEO_BEFORE" = "$NEO_AFTER" ] || fail "JIT cache changed by BUILD (before=$NEO_BEFORE after=$NEO_AFTER)"

say "bin identity (--version + sha256; sha columns mandatory)"
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$W/$B/bin"
"$W/$B/bin/llama-server" --version 2>&1 | head -3
for f in llama-server libllama.so libllama-common.so libggml.so libggml-sycl.so; do
  [ -f "$W/$B/bin/$f" ] && sha256sum "$W/$B/bin/$f"
done

echo
echo "phaseA FAIL=$FAIL"
exit $FAIL
