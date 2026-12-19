#!/bin/bash
# S8-02 Phase B (Arc): build p008-probe (JIT mode, same cmake flags as p007census2),
# bin identity (--version from /home/opencode + libllama.so sha256), warning hygiene
# (instrument-origin warnings must be 0), probe binary build. GPU NOT touched.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
W=$R/wt-p008probe
X=$R/xfer-s802
S=$X/evid-B
NEOCACHE=$HOME/.cache/neo_compiler_cache
mkdir -p "$S"
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
pgrep -a llama-server > "$S/guard_server_running.txt" 2>&1; echo "guard: llama-server procs=$(wc -l < "$S/guard_server_running.txt") (expect 0)"
find "$NEOCACHE" -type f 2>/dev/null | wc -l > "$S/neo_files_prebuild.txt"
du -sk "$NEOCACHE" 2>/dev/null >> "$S/neo_files_prebuild.txt"
say "neo cache prebuild"; cat "$S/neo_files_prebuild.txt"
set +u  # BEFORE sourcing (lesson)
[ -f /opt/intel/oneapi/setvars.sh ] && source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
say "cmake configure"
( cd "$W" && cmake -S . -B p008probe -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$S/configure.log" 2>&1 )
log "configure rc=$? (log $(wc -l < "$S/configure.log") lines)"
say "build -j8"
( cd "$W" && cmake --build p008probe -j 8 > "$S/build.log" 2>&1 )
BRC=$?
log "build rc=$BRC"
[ $BRC -ne 0 ] && { tail -40 "$S/build.log"; exit 10; }
say "warning hygiene"
grep -c "warning:" "$S/build.log" | sed 's/^/total warning lines: /'
grep "warning:" "$S/build.log" | grep -ciE "p008|fa_probe|note_selection|mark_sparse|dpas_variant|binding_guard" | sed 's/^/instrument-origin warnings (expect 0): /'
say "bin identity"
( cd /home/opencode && "$W/p008probe/bin/llama-server" --version > "$S/version.txt" 2>&1 )
head -8 "$S/version.txt"
sha256sum "$W/p008probe/bin/llama-server" "$W/p008probe/bin/"libllama.so* "$W/p008probe/bin/"libggml-sycl.so* "$W/p008probe/bin/"libggml.so* "$W/p008probe/bin/"libggml-base.so* > "$S/bin_identity_build.txt" 2>&1
cat "$S/bin_identity_build.txt"
say "neo cache postbuild (build must not add JIT entries: AOT off)"
find "$NEOCACHE" -type f 2>/dev/null | wc -l
du -sk "$NEOCACHE" 2>/dev/null
say "probe binary build"
bash "$W/p008_probe/probe/build_probe.sh" "$W/p008probe" "$X/s802_probe" 2>&1 | tail -3
log "PHASE_B_DONE"
