#!/bin/bash
# S6-02 Phase B (Arc): microbench build (fast TU syntax check) then p006census FULL build
# at p006-gdn-fuse = census patch (JIT, GGML_SYCL_DEVICE_ARCH unset, SERVER=ON, same cmake
# flags as p006base so the bin diff is patch-derived). GPU NOT touched: compile/link only
# plus llama-server --version once (cwd=/home/opencode, precedent S6-01). set +u guard.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s602
PATCH=bba7cbd4ea63ca58dda87f36d586e4733f41b3ce
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R" || exit 40
say "start: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD)"
[ "$(git branch --show-current)" = "p006-gdn-fuse" ] || { say "FATAL: wrong branch"; exit 44; }
[ "$(git rev-parse HEAD)" = "$PATCH" ] || { say "FATAL: HEAD != patch"; exit 44; }
# assets before ledger (symmetric with after; existing build dirs must not move)
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p004log/bin/"libllama.so.* > "$S/assets-before.txt" 2>&1
sha256sum "$P002/p004-run/run-p004-replay.sh" "$P002/s09-control/run-topk-mask-v3.sh" >> "$S/assets-before.txt" 2>&1
sha256sum "$R/p006base/bin/"libllama.so.* >> "$S/assets-before.txt" 2>&1
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
say "toolchain: $(cmake --version | head -1) | $(icpx --version | head -1)"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
say "JIT: GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
say "=== microbench build first (fast TU check before 4-min full build) ==="
bash "$R/p006_census/build_microbench.sh" "$S/microbench_sycl" > "$S/microbench-build-log.txt" 2>&1
mbe=$?
say "microbench build exit=$mbe"
tail -5 "$S/microbench-build-log.txt"
[ $mbe -eq 0 ] || { say "FATAL microbench; log tail:"; tail -30 "$S/microbench-build-log.txt"; exit 48; }
file "$S/microbench_sycl" > "$S/microbench-file.txt" 2>&1
say "NOT running microbench (GPU window S6-04 only)"
[ -e p006census ] && { say "FATAL: p006census already exists (expect fresh dir)"; exit 45; }
t0=$(date +%s)
say "configure p006census (same flags as p006base) ..."
cmake -S . -B p006census -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p006census-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -E "GGML_SYCL_TARGET|CMAKE_BUILD_TYPE" "$R/p006census-configure.log" | head -3
[ $ce -eq 0 ] || { say "FATAL configure; log tail:"; tail -20 "$R/p006census-configure.log"; exit 45; }
say "build -j 8 (precedent full ~242s) ..."
cmake --build p006census -j 8 > "$R/p006census-build.log" 2>&1
be=$?; t2=$(date +%s)
say "BUILD exit=$be in $((t2-t1))s (acceptance: exit 0)"
say "build errors: $(grep -c 'error:' "$R/p006census-build.log") | warnings: $(grep -c 'warning:' "$R/p006census-build.log")"
tail -2 "$R/p006census-build.log"
[ $be -eq 0 ] || { say "FATAL build; log tail:"; grep -n "error:" "$R/p006census-build.log" | head -20; tail -30 "$R/p006census-build.log"; exit 46; }
say "=== bin identity (standing practice: --version + libllama.so sha256) ==="
(cd /home/opencode && "$R/p006census/bin/llama-server" --version > "$S/version.txt" 2>&1)
say "version exit=$?"
cat "$S/version.txt"
sha256sum "$R/p006census/bin/llama-server" "$R/p006census/bin/"libllama.so* "$R/p006census/bin/"libggml-sycl.so* > "$S/bin_identity_build.txt" 2>&1
cat "$S/bin_identity_build.txt"
say "=== vs p006base (expect: libllama.so identical [patch touches only ggml-sycl.cpp], libggml-sycl.so changed) ==="
for f in libllama.so.1 libllama.so.1.1.0; do
  a=$(sha256sum "$R/p006base/bin/$f" 2>/dev/null | cut -d' ' -f1)
  b=$(sha256sum "$R/p006census/bin/$f" 2>/dev/null | cut -d' ' -f1)
  [ "$a" = "$b" ] && say "$f: IDENTICAL to p006base" || say "$f: DIFFERS p006base=$a census=$b"
done
sha256sum "$R/p006base/bin/libggml-sycl.so.0.13.2" "$R/p006census/bin/libggml-sycl.so.0.13.2" >> "$S/ggml-sycl-shas.txt" 2>&1 || sha256sum "$R/p006base/bin/"libggml-sycl.so* "$R/p006census/bin/"libggml-sycl.so* > "$S/ggml-sycl-shas.txt" 2>&1
cat "$S/ggml-sycl-shas.txt"
sha256sum "$R/p006census-configure.log" "$R/p006census-build.log" > "$S/buildlog-shas.txt" 2>&1
cat "$S/buildlog-shas.txt"
say "=== post-state ==="
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p004log/bin/"libllama.so.* > "$S/assets-after.txt" 2>&1
sha256sum "$P002/p004-run/run-p004-replay.sh" "$P002/s09-control/run-topk-mask-v3.sh" >> "$S/assets-after.txt" 2>&1
sha256sum "$R/p006base/bin/"libllama.so.* >> "$S/assets-after.txt" 2>&1
diff "$S/assets-before.txt" "$S/assets-after.txt" > "$S/assets-drift.txt" 2>&1 && say "assets drift diff: EMPTY (unchanged PASS)" || { say "assets drift diff NON-EMPTY:"; cat "$S/assets-drift.txt"; }
say "shared tree HEAD: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "nest git state: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD) tracked-dirty=$(git status --porcelain --untracked-files=no | wc -l)"
say "census build dir size: $(du -sh "$R/p006census" | cut -f1)"
say "service after: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "=== ALL DONE (build exit $be) ==="
