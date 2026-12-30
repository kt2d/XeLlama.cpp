#!/bin/bash
# S5-01 Phase B: baseline FULL build at p005-xmx = d957b22e2 (D2: merge tip, fresh build dir p005base).
# JIT (owner-confirmed practice), LLAMA_BUILD_SERVER=ON. GPU NOT touched:
# compile/link + llama-server --version (1x, outside git tree) only.
# Post-state: bin identity (--version + libllama.so sha256, standing practice),
# shared tree HEAD after, existing assets after (unchanged), service state after.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s501
TIP=d957b22e294f6140149890eea6c86565682c41bb
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
say "start: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD)"
[ "$(git rev-parse HEAD)" = "$TIP" ] || { say "FATAL: HEAD != $TIP"; exit 44; }
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
say "toolchain: $(cmake --version | head -1) | $(icpx --version | head -1)"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
say "JIT: GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
[ -d p005base ] && { say "FATAL: p005base already exists (expect fresh full build dir)"; exit 45; }
t0=$(date +%s)
say "configure p005base (Release, GGML_SYCL=ON, icx/icpx, UI/TESTS/EXAMPLES=OFF, SERVER=ON) ..."
cmake -S . -B p005base -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p005base-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -E "GGML_SYCL_TARGET|CMAKE_BUILD_TYPE" "$R/p005base-configure.log" | head -3
[ $ce -eq 0 ] || { say "FATAL configure; log tail:"; tail -20 "$R/p005base-configure.log"; exit 45; }
say "build -j 8 (precedent full build ~240s; detail keeps growing in $R/p005base-build.log) ..."
cmake --build p005base -j 8 > "$R/p005base-build.log" 2>&1
be=$?; t2=$(date +%s)
say "BUILD exit=$be in $((t2-t1))s (acceptance 3)"
say "build errors: $(grep -c 'error:' "$R/p005base-build.log") | warnings: $(grep -c 'warning:' "$R/p005base-build.log")"
tail -2 "$R/p005base-build.log"
[ $be -eq 0 ] || { say "FATAL build; log tail:"; tail -30 "$R/p005base-build.log"; exit 46; }
say "=== bin identity (acceptance 4: --version + libllama.so sha256) ==="
(cd /home/opencode && "$R/p005base/bin/llama-server" --version > "$S/version.txt" 2>&1)
cat "$S/version.txt"
sha256sum "$R/p005base/bin/llama-server" "$R/p005base/bin/"libllama.so* "$R/p005base/bin/"libggml-sycl.so* > "$S/bin_identity_build.txt" 2>&1
cat "$S/bin_identity_build.txt"
say "=== post-state (acceptance 6) ==="
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p004log/bin/"libllama.so.* > "$S/assets-after.txt" 2>&1; cat "$S/assets-after.txt"
diff "$S/assets-before.txt" "$S/assets-after.txt" > "$S/assets-drift.txt" 2>&1 \
  && say "assets drift diff: EMPTY (unchanged PASS)" || { say "assets drift diff NON-EMPTY:"; cat "$S/assets-drift.txt"; }
say "shared tree HEAD after: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "nest git state after: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD)"
say "build dir size: $(du -sh "$R/p005base" | cut -f1)"
say "service after: systemctl=$(systemctl is-active llama-server 2>&1) pgrep_count=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "=== ALL DONE (build exit $be) ==="
