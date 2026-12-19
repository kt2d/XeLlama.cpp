#!/bin/bash
# S8-02 Phase B2 (Arc): re-accept fixed bundle, full rebuild (commit string embedded),
# identity, corrected warning grep, probe binary build. GPU NOT touched.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
W=$R/wt-p008probe
X=$R/xfer-s802
S=$X/evid-B
NEOCACHE=$HOME/.cache/neo_compiler_cache
mkdir -p "$S"
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
(cd "$X" && sha256sum -c p008probe.bundle.sha256) || exit 1
git -C "$W" rev-parse HEAD
git -C "$W" pull --ff-only 2>/dev/null || { git -C "$R/repo" fetch "$X/p008probe.bundle" +refs/heads/p008-probe:refs/heads/p008-probe && git -C "$W" checkout -q p008-probe && git -C "$W" reset --hard -q p008-probe; }
log "worktree HEAD: $(git -C "$W" rev-parse HEAD)"
git -C "$R/repo" rev-list --count p007-census2..p008-probe | sed 's/^/range count (expect 1): /'
say "neo cache prebuild"
find "$NEOCACHE" -type f 2>/dev/null | wc -l; du -sk "$NEOCACHE" 2>/dev/null
set +u
[ -f /opt/intel/oneapi/setvars.sh ] && source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
say "cmake configure (fresh, commit embedded)"
rm -rf "$W/p008probe"
( cd "$W" && cmake -S . -B p008probe -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$S/configure.log" 2>&1 )
log "configure rc=$?"
say "build -j8"
( cd "$W" && cmake --build p008probe -j 8 > "$S/build.log" 2>&1 )
BRC=$?
log "build rc=$BRC"
[ $BRC -ne 0 ] && { tail -40 "$S/build.log"; exit 10; }
say "warning hygiene (corrected: instrument FILES, not build path)"
grep -c "warning:" "$S/build.log" | sed 's/^/total warning lines (band ~15.8k): /'
grep "warning:" "$S/build.log" | grep -E "p008_fa_probe[a-z_]*\.hpp|p008_probe/" | wc -l | sed 's/^/probe-file warnings (expect 0): /'
grep "warning:" "$S/build.log" | grep -E "(fattn-dpas|fattn-sparse|fattn|ggml-sycl)\.cpp:" | grep -cvE "barrier|deprecated" | sed 's/^/hook-file non-deprecated warnings: /' || true
say "bin identity"
( cd /home/opencode && "$W/p008probe/bin/llama-server" --version > "$S/version.txt" 2>&1 )
head -4 "$S/version.txt"
sha256sum "$W/p008probe/bin/llama-server" "$W/p008probe/bin/"libllama.so.1.1.0 "$W/p008probe/bin/"libggml-sycl.so.1.1.1 > "$S/bin_identity_build.txt" 2>&1
cat "$S/bin_identity_build.txt"
say "neo cache postbuild (expect unchanged)"
find "$NEOCACHE" -type f 2>/dev/null | wc -l; du -sk "$NEOCACHE" 2>/dev/null
say "probe binary build"
bash "$W/p008_probe/probe/build_probe.sh" "$W/p008probe" "$X/s802_probe"
log "PHASE_B2_DONE"
