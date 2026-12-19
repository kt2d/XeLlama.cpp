#!/bin/bash
# S8-08 pre-window (Arc): bundle accept + graft detectors + worktree add +
# CPU unit test + full build + bin identity. NO GPU, NO server.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$R/repo
X=$R/xfer-s808
W=$R/wt-p008fameas
S=$X/evid-B
NEOCACHE=$HOME/.cache/neo_compiler_cache
mkdir -p "$S"
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
FAIL=0
fail(){ echo "FAIL: $*"; FAIL=$((FAIL+1)); }

say "guard + sha check"
pgrep -a llama-server > "$S/guard_server_running.txt" 2>&1 || true
echo "guard: llama-server procs=$(wc -l < "$S/guard_server_running.txt") (expect 0)"
(cd "$X" && echo "67fea02ca014af81aed74cae15e9d3145fab3a978873418b2921b5f58766f258  s808fameas.bundle" | sha256sum -c -) || { log "FATAL sha"; exit 1; }

say "fetch bundle (p008-fa-meas) into nest repo"
git -C "$REPO" fetch "$X/s808fameas.bundle" refs/heads/p008-fa-meas:refs/heads/p008-fa-meas || { log "FATAL fetch"; exit 2; }

say "GRAFT detectors"
T=$(git -C "$REPO" rev-parse p008-fa-meas); log "p008-fa-meas tip: $T (expect d29ab46d5f72546c16ba4ea5a015961713e28783)"
[ "$T" = "d29ab46d5f72546c16ba4ea5a015961713e28783" ] || { log "FATAL tip"; exit 3; }
P=$(git -C "$REPO" rev-parse p008-fa-meas^); log "parent: $P (expect 9d4a7a986...)"
[ "$P" = "9d4a7a986a5dcfbc334a77ac1388774228f931f0" ] || { log "FATAL parent"; exit 4; }
C=$(git -C "$REPO" rev-list --count 9d4a7a986..p008-fa-meas); log "range count 9d4a7a986..p008-fa-meas (expect 1): $C"
[ "$C" = "1" ] || { log "FATAL count"; exit 5; }
git -C "$REPO" show p008-fa-meas:p008_probe/README.md | head -5 | grep -q "MEASUREMENT ONLY" && log "probe README MEASUREMENT ONLY marker: OK" || fail "marker"

say "worktree add"
git -C "$REPO" worktree add "$W" p008-fa-meas || { log "FATAL worktree"; exit 6; }
git -C "$W" log --oneline -1
git -C "$W" status --porcelain | head -3

say "CPU unit test (exact production header, g++ -std=c++17)"
cd "$W" && bash p008_fa/build_test.sh "$W" "$S/unit_test.txt"; U=$?
log "unit test rc=$U (expect 0)"
[ "$U" = 0 ] || { log "FATAL unit test"; tail -30 "$S/unit_test.txt"; exit 7; }
if [ -f p008_probe/build_test.sh ]; then bash p008_probe/build_test.sh "$W" "$S/unit_test_probe.txt"; log "probe unit test rc=$?"; fi

say "neo cache prebuild"
find "$NEOCACHE" -type f 2>/dev/null | wc -l > "$S/neo_prebuild.txt"; du -sk "$NEOCACHE" 2>/dev/null >> "$S/neo_prebuild.txt"; cat "$S/neo_prebuild.txt"

set +u
[ -f /opt/intel/oneapi/setvars.sh ] && source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1

say "cmake configure (fresh)"
rm -rf "$W/p008fa"
( cd "$W" && cmake -S . -B p008fa -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$S/configure.log" 2>&1 )
RC=$?; log "configure rc=$RC"
[ "$RC" = 0 ] || { tail -20 "$S/configure.log"; exit 9; }
say "build -j8"
( cd "$W" && cmake --build p008fa -j 8 > "$S/build.log" 2>&1 )
BRC=$?
log "build rc=$BRC"
if [ $BRC -ne 0 ]; then echo "--- build errors ---"; grep -E "error:" "$S/build.log" | head -20; tail -40 "$S/build.log"; exit 10; fi
say "warning hygiene (changed files)"
grep "warning:" "$S/build.log" | grep -E "(fattn-sparse|ggml-sycl|p008_fa_probe|fattn-sparse-gate)" | grep -v barrier | head -8
grep "warning:" "$S/build.log" | grep -cE "fattn-sparse-gate\.hpp|p008_fa/|p008_fa_probe" | sed 's/^/new-file warnings (expect 0): /'
say "bin identity"
( cd /home/opencode && "$W/p008fa/bin/llama-server" --version > "$S/version.txt" 2>&1 )
head -4 "$S/version.txt"
sha256sum "$W/p008fa/bin/llama-server" "$W/p008fa/bin/"libllama.so* "$W/p008fa/bin/"libggml-sycl.so* "$W/p008fa/bin/"libllama-common.so* > "$S/bin_identity_build.txt" 2>&1
cat "$S/bin_identity_build.txt"
say "neo cache postbuild (expect unchanged)"
find "$NEOCACHE" -type f 2>/dev/null | wc -l; du -sk "$NEOCACHE" 2>/dev/null
log "PHASE-AB-DONE FAIL=$FAIL"
