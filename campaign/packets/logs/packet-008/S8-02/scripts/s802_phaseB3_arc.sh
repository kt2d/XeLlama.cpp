#!/bin/bash
# S8-02 Phase B3 (Arc): proper ref rotation (remove wt, -D branch, fetch, re-add),
# full rebuild with 52738b28a embedded, identity, warning triage, probe build.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
W=$R/wt-p008probe
X=$R/xfer-s802
S=$X/evid-B
NEOCACHE=$HOME/.cache/neo_compiler_cache
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
(cd "$X" && sha256sum -c p008probe.bundle.sha256) || exit 1
git -C "$R/repo" worktree remove "$R/wt-p008probe" --force && log "wt removed"
git -C "$R/repo" branch -D p008-probe
git -C "$R/repo" fetch "$X/p008probe.bundle" refs/heads/p008-probe:refs/heads/p008-probe
git -C "$R/repo" merge-base --is-ancestor 54dfcb425089ee7ff5104aa758c6c2d5db0596d3 p008-probe && log "is-ancestor OK; range=$(git -C "$R/repo" rev-list --count p007-census2..p008-probe)"
git -C "$R/repo" worktree add "$W" p008-probe 2>&1 | tail -1
[ "$(git -C "$W" rev-parse HEAD)" = "52738b28a8c724f476724c1237a6ec42a9c70afd" ] || { log "FATAL head"; exit 2; }
log "worktree HEAD OK 52738b28a"
set +u
[ -f /opt/intel/oneapi/setvars.sh ] && source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
say "unit test"
bash "$W/p008_probe/probe/../../p008_probe/build_test.sh" "$W" "$X/unit-test-out.txt" >/dev/null 2>&1; log "unit rc=$? (detail in unit-test-out.txt)"
say "cmake configure + build (fresh)"
rm -rf "$W/p008probe"
( cd "$W" && cmake -S . -B p008probe -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$S/configure.log" 2>&1 ) && log "configure rc=0"
( cd "$W" && cmake --build p008probe -j 8 > "$S/build.log" 2>&1 )
BRC=$?
log "build rc=$BRC"
[ $BRC -ne 0 ] && { tail -40 "$S/build.log"; exit 10; }
say "warning triage"
grep -c "warning:" "$S/build.log" | sed 's/^/total warnings (band ~15.8k): /'
grep "warning:" "$S/build.log" | grep -E "p008_fa_probe[a-z_]*\.hpp|p008_probe/" | wc -l | sed 's/^/probe-file warnings (expect 0): /'
echo "hook-file non-deprecated warning lines (uniq, expect pre-existing only):"
grep "warning:" "$S/build.log" | grep -E "(fattn-dpas|fattn-sparse|fattn|ggml-sycl)\.cpp:" | grep -vE "barrier|deprecated" | sed -E 's/.*(fattn[a-z-]*\.cpp|ggml-sycl\.cpp):([0-9]+).*\[(-?[A-Za-z0-9_-]+)\]/\1:\2 [\3]/' | sort | uniq -c | sort -rn | head -12
say "bin identity"
( cd /home/opencode && "$W/p008probe/bin/llama-server" --version > "$S/version.txt" 2>&1 )
head -4 "$S/version.txt"
sha256sum "$W/p008probe/bin/llama-server" "$W/p008probe/bin/"libllama.so.1.1.0 "$W/p008probe/bin/"libggml-sycl.so.1.1.1 | tee "$S/bin_identity_build.txt"
say "neo cache (pre-run baseline)"
find "$NEOCACHE" -type f 2>/dev/null | wc -l; du -sk "$NEOCACHE" 2>/dev/null
say "probe binary build"
bash "$W/p008_probe/probe/build_probe.sh" "$W/p008probe" "$X/s802_probe"
log "PHASE_B3_DONE"
