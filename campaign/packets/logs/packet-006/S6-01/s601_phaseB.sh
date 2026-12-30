#!/bin/bash
# S6-01 Phase B (Arc): p006base FULL build at p006-gdn-fuse = 79ab8b248 (arm A "tip only").
# JIT (GGML_SYCL_DEVICE_ARCH unset, recorded before configure), LLAMA_BUILD_SERVER=ON.
# GPU NOT touched: compile/link + llama-server --version once (cwd=/home/opencode).
# Post-state: bin identity (--version + libllama.so sha256, standing practice),
# existing assets after (symmetric ledger vs before), shared tree HEAD after,
# service state after. set +u guard around setvars.sh (lesson).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s601
BASE=79ab8b248104ee353ba9d19885c6c218e90b613f
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
say "start: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD)"
[ "$(git branch --show-current)" = "p006-gdn-fuse" ] || { say "FATAL: wrong branch"; exit 44; }
[ "$(git rev-parse HEAD)" = "$BASE" ] || { say "FATAL: HEAD != $BASE"; exit 44; }
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
say "toolchain: $(cmake --version | head -1) | $(icpx --version | head -1)"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
say "JIT: GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
[ -e p006base ] && { say "FATAL: p006base already exists (expect fresh full build dir)"; exit 45; }
t0=$(date +%s)
say "configure p006base (Release, GGML_SYCL=ON, icx/icpx, UI/TESTS/EXAMPLES=OFF, SERVER=ON) ..."
cmake -S . -B p006base -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p006base-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -E "GGML_SYCL_TARGET|CMAKE_BUILD_TYPE" "$R/p006base-configure.log" | head -3
[ $ce -eq 0 ] || { say "FATAL configure; log tail:"; tail -20 "$R/p006base-configure.log"; exit 45; }
say "build -j 8 (precedent full build ~240s; detail log $R/p006base-build.log) ..."
cmake --build p006base -j 8 > "$R/p006base-build.log" 2>&1
be=$?; t2=$(date +%s)
say "BUILD exit=$be in $((t2-t1))s (acceptance: build exit 0)"
say "build errors: $(grep -c 'error:' "$R/p006base-build.log") | warnings: $(grep -c 'warning:' "$R/p006base-build.log")"
tail -2 "$R/p006base-build.log"
[ $be -eq 0 ] || { say "FATAL build; log tail:"; tail -30 "$R/p006base-build.log"; exit 46; }
say "=== bin identity (acceptance: --version + libllama.so sha256) ==="
(cd /home/opencode && "$R/p006base/bin/llama-server" --version > "$S/version.txt" 2>&1)
say "version exit=$?"
cat "$S/version.txt"
sha256sum "$R/p006base/bin/llama-server" "$R/p006base/bin/"libllama.so* "$R/p006base/bin/"libggml-sycl.so* > "$S/bin_identity_build.txt" 2>&1
cat "$S/bin_identity_build.txt"
sha256sum "$R/p006base-configure.log" "$R/p006base-build.log" > "$S/buildlog-shas.txt" 2>&1
cat "$S/buildlog-shas.txt"
say "=== post-state (acceptance: existing assets unchanged) ==="
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p004log/bin/"libllama.so.* > "$S/assets-after.txt" 2>&1
sha256sum "$P002/p004-run/run-p004-replay.sh" "$P002/s09-control/run-topk-mask-v3.sh" >> "$S/assets-after.txt" 2>&1
diff "$S/assets-before.txt" "$S/assets-after.txt" > "$S/assets-drift.txt" 2>&1 \
  && say "assets drift diff: EMPTY (unchanged PASS)" || { say "assets drift diff NON-EMPTY:"; cat "$S/assets-drift.txt"; }
say "shared tree HEAD after: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "nest git state after: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD)"
say "build dir size: $(du -sh "$R/p006base" | cut -f1)"
say "service after: systemctl=$(systemctl is-active llama-server 2>&1) pgrep_count=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "=== ALL DONE (build exit $be) ==="
