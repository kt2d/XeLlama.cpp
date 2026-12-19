#!/bin/bash
# S8-07 Phase B (Arc): full build of p008-fa (JIT mode, same cmake flags as
# S8-02/p007census2), bin identity (--version + libllama.so sha256), warning
# hygiene, NEO cache invariant, + build the acceptance smoke binary.
# GPU NOT touched (no graph, no model). Production server guard active.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
W=$R/wt-p008fa
X=$R/xfer-s807
S=$X/evid-B
NEOCACHE=$HOME/.cache/neo_compiler_cache
mkdir -p "$S"
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
pgrep -a llama-server > "$S/guard_server_running.txt" 2>&1 || true
echo "guard: llama-server procs=$(wc -l < "$S/guard_server_running.txt") (expect 0)"
git -C "$W" rev-parse HEAD
git -C "$W" status --porcelain | head -3
find "$NEOCACHE" -type f 2>/dev/null | wc -l > "$S/neo_prebuild.txt"
du -sk "$NEOCACHE" 2>/dev/null >> "$S/neo_prebuild.txt"
say "neo cache prebuild"; cat "$S/neo_prebuild.txt"
set +u  # BEFORE sourcing (lesson)
[ -f /opt/intel/oneapi/setvars.sh ] && source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
say "cmake configure (fresh)"
rm -rf "$W/p008fa"
( cd "$W" && cmake -S . -B p008fa -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$S/configure.log" 2>&1 )
log "configure rc=$?"
[ "$?" = "0" ] || { tail -20 "$S/configure.log"; exit 9; }
say "build -j8"
( cd "$W" && cmake --build p008fa -j 8 > "$S/build.log" 2>&1 )
BRC=$?
log "build rc=$BRC"
[ $BRC -ne 0 ] && { tail -40 "$S/build.log"; exit 10; }
say "warning hygiene"
grep -c "warning:" "$S/build.log" | sed 's/^/total warning lines (band ~15.8k): /'
grep "warning:" "$S/build.log" | grep -E "fattn-sparse-gate\.hpp|p008_fa/" | wc -l | sed 's/^/new-file warnings (expect 0): /'
grep "warning:" "$S/build.log" | grep -E "(fattn-sparse|ggml-sycl)\.cpp:" | grep -cvE "barrier|deprecated" | sed 's/^/changed-file non-deprecated warnings: /' || true
say "bin identity"
( cd /home/opencode && "$W/p008fa/bin/llama-server" --version > "$S/version.txt" 2>&1 )
head -4 "$S/version.txt"
sha256sum "$W/p008fa/bin/llama-server" "$W/p008fa/bin/"libllama.so* "$W/p008fa/bin/"libggml-sycl.so* > "$S/bin_identity_build.txt" 2>&1
cat "$S/bin_identity_build.txt"
say "neo cache postbuild (expect unchanged)"
find "$NEOCACHE" -type f 2>/dev/null | wc -l; du -sk "$NEOCACHE" 2>/dev/null
say "smoke binary build (evidence tool)"
g++ -std=c++17 -Wall -O1 "$X/s807_smoke.cpp" -I "$W/ggml/include" -L "$W/p008fa/ggml/src" -L "$W/p008fa/bin" -Wl,--allow-shlib-undefined -l:libggml.so -l:libggml-base.so -o "$X/s807_smoke" && echo "smoke built OK" || { echo "FATAL smoke build"; exit 11; }
log "PHASE-B-DONE"
