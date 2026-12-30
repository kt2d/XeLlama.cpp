#!/bin/bash
# [TAG_P009_ABLATE] S9-09a phaseA (Arc): create the p009-ablate worktree+branch on top of
# p009-probe@2449a2a23 -> install instrument files -> apply the anchored ablation patch ->
# pure-additive machine check -> cmake build (llama-server) -> JIT before/after -> bin
# identity. No model, no server, no GPU compute beyond process-level device discovery.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002/repo
W=/mnt/nvme/XeLlama.cpp/.packet002/wt-p009ablate
X=/mnt/nvme/XeLlama.cpp/.packet002/xfer-s909a
S=$X/evid-A
B=p009ablate            # build dir inside worktree
BASE=2449a2a232c511673317da9a7d7b7c80dbb3da20   # p009-probe tip (NEVER rebase, D1)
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

say "worktree + branch (idempotent)"
if [ ! -d "$W" ]; then
  if git -C "$R" rev-parse --verify -q p009-ablate >/dev/null; then
    git -C "$R" worktree add "$W" p009-ablate || { echo "FATAL: worktree add (existing branch)"; exit 2; }
  else
    git -C "$R" worktree add -b p009-ablate "$W" "$BASE" || { echo "FATAL: worktree add -b"; exit 2; }
  fi
fi
cd "$W" || exit 2
echo "branch: $(git rev-parse --abbrev-ref HEAD) (expect p009-ablate)"
echo "HEAD:   $(git rev-parse HEAD)"
if git rev-parse HEAD | grep -q "^$BASE"; then
  echo "state:  at base $BASE (instrument NOT committed yet)"
  git checkout -- ggml/src/ggml-sycl/ggml-sycl.cpp 2>/dev/null || true
else
  echo "state:  committed instrument ($(git log --oneline -1))"
fi

say "JIT cache snapshot PRE-BUILD"
NEO_BEFORE="$(neo)"; echo "neo_before: $NEO_BEFORE"

say "install p009_ablate files + apply patch (fail-CLOSED anchors)"
if ! grep -q TAG_P009_ABLATE ggml/src/ggml-sycl/ggml-sycl.cpp; then
  install -m 0644 "$X/src/p009_ablate.hpp"              "$W/ggml/src/ggml-sycl/p009_ablate.hpp"
  mkdir -p "$W/p009_ablate/probe"
  install -m 0644 "$X/src/p009_ablate_README.md"        "$W/p009_ablate/README.md"
  install -m 0644 "$X/src/test_p009_ablate.cpp"         "$W/p009_ablate/test_p009_ablate.cpp"
  install -m 0644 "$X/scripts/build_test_p009_ablate.sh" "$W/p009_ablate/build_test.sh"
  install -m 0644 "$X/src/s909a_smoke.cpp"              "$W/p009_ablate/probe/s909a_smoke.cpp"
  python3 "$X/scripts/apply_p009_ablate.py" "$W/ggml/src/ggml-sycl/ggml-sycl.cpp" \
    || { echo "FATAL: apply_p009_ablate.py failed"; exit 2; }
else
  echo "already patched (committed or prior run) - skipping install/apply"
fi

say "diff stat + pure-additive check (deletions must be 0, insertions == 62)"
git diff --stat -- ggml/src/ggml-sycl/ggml-sycl.cpp | tail -3
git diff --numstat -- ggml/src/ggml-sycl/ggml-sycl.cpp
if git rev-parse HEAD | grep -q "^$BASE"; then
  ADD=$(git diff --numstat -- ggml/src/ggml-sycl/ggml-sycl.cpp | awk '{print $1}')
  DEL=$(git diff --numstat -- ggml/src/ggml-sycl/ggml-sycl.cpp | awk '{print $2}')
  [ "$DEL" = "0" ] || fail "ggml-sycl.cpp has $DEL deleted lines (expected pure insertion)"
  [ "$ADD" = "62" ] || fail "ggml-sycl.cpp has $ADD inserted lines (expected exactly 62 = 8 hunks)"
else
  ADD=$(git diff --numstat "$BASE" HEAD -- ggml/src/ggml-sycl/ggml-sycl.cpp | awk '{print $1}')
  DEL=$(git diff --numstat "$BASE" HEAD -- ggml/src/ggml-sycl/ggml-sycl.cpp | awk '{print $2}')
  [ "$DEL" = "0" ] || fail "committed diff vs base has $DEL deleted lines"
  [ "$ADD" = "62" ] || fail "committed diff vs base has $ADD inserted lines (expected 62)"
fi
grep -c "TAG_P009_ABLATE" ggml/src/ggml-sycl/ggml-sycl.cpp | xargs echo "TAG_P009_ABLATE markers in ggml-sycl.cpp:"
grep -c "TAG_P009_ABLATE" ggml/src/ggml-sycl/p009_ablate.hpp | xargs echo "TAG_P009_ABLATE markers in p009_ablate.hpp:"
# single skip site assertion (CR item): exactly ONE call to p009_ablate::skip_class:
echo "skip_class call sites: $(grep -c 'p009_ablate::skip_class' ggml/src/ggml-sycl/ggml-sycl.cpp) (expect 1)"
grep -n "p009_ablate::" ggml/src/ggml-sycl/ggml-sycl.cpp | sed 's/^/  /'

say "cmake configure"
set +u
source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
( cd "$W" && cmake -S . -B "$B" -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON \
    -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx \
    -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF \
    -DLLAMA_BUILD_SERVER=ON > "$S/configure.log" 2>&1 ) \
  && log "configure rc=0" || { fail "configure rc!=0"; tail -20 "$S/configure.log"; }

say "build (expect ~4-6 min)"
t0=$SECONDS
( cd "$W" && cmake --build "$B" -j 8 > "$S/build.log" 2>&1 ) \
  && log "build rc=0 wall_s=$((SECONDS - t0))" || { fail "build rc!=0"; tail -40 "$S/build.log"; }

say "JIT cache snapshot POST-BUILD (expect identical to PRE: $NEO_BEFORE)"
NEO_AFTER="$(neo)"; echo "neo_after: $NEO_AFTER"
[ "$NEO_BEFORE" = "$NEO_AFTER" ] || fail "JIT cache changed by BUILD (before=$NEO_BEFORE after=$NEO_AFTER)"

say "bin identity (--version + sha256; sha columns mandatory - --version is NOT discriminating)"
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$W/$B/bin"
"$W/$B/bin/llama-server" --version 2>&1 | head -3
for f in llama-server libllama.so libllama-common.so libggml.so libggml-sycl.so; do
  [ -f "$W/$B/bin/$f" ] && sha256sum "$W/$B/bin/$f"
done

echo
echo "phaseA FAIL=$FAIL"
exit $FAIL
