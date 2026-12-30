#!/bin/bash
# S3-01 after-arm build: campaign-2026-12 @431b7ccf4, nest clone .packet002/repo
# Build mode: JIT (owner-confirmed 2026-12-16; production has no GGML_SYCL_DEVICE_ARCH)
# Precedent: S-02 build_arms.sh (packet-002). GPU NOT touched: compile/link only.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
export ONEAPI_ROOT=/opt/intel/oneapi
say "=== toolchain ==="
cmake --version | head -1
icpx --version | head -1
say "GGML_SYCL_DEVICE_ARCH before unset: [${GGML_SYCL_DEVICE_ARCH:-<unset>}]"
unset GGML_SYCL_DEVICE_ARCH
say "JIT (owner-confirmed 2026-12-16): GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
say "=== checkout 431b7ccf4 (detached; build dir bafter-p003 NEW; bbase/bafter untouched) ==="
cd "$R"
git checkout --detach 431b7ccf488da084f5689ec07ee78adc39789754 2>&1 | tail -2
say "HEAD now: $(git rev-parse HEAD)"
say "worktree dirty lines (excluding build dirs): $(git status --porcelain | grep -vc -E "^?? (bbase|bafter|bafter-p003)/")"
git diff --stat 9b26302a8 431b7ccf4 -- ggml/ llama/ > "$P002/p003-diff-ggml-llama.txt"
say "diff 9b26302a8..431b7ccf4 in ggml/ llama/: $(wc -l < "$P002/p003-diff-ggml-llama.txt") line(s) (expect 0)"
git diff --stat 9b26302a8 431b7ccf4 | tail -1
t0=$(date +%s)
say "configure: cmake -S . -B bafter-p003 -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON"
cmake -S . -B bafter-p003 -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/bafter-p003-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -E "GGML_SYCL_TARGET|CMAKE_CXX_COMPILER: " "$R/bafter-p003-configure.log" | head -3
say "build -j 8 ..."
cmake --build bafter-p003 -j 8 > "$R/bafter-p003-build.log" 2>&1
be=$?; t2=$(date +%s)
say "build exit=$be in $((t2-t1))s"
say "build errors: $(grep -c "error:" "$R/bafter-p003-build.log") | warnings total: $(grep -c "warning:" "$R/bafter-p003-build.log")"
say "last build lines:"; tail -3 "$R/bafter-p003-build.log"
say "nm -C bin/libggml-sycl.so | grep -c top_k_mask: $(nm -C "$R/bafter-p003/bin/libggml-sycl.so" | grep -c top_k_mask)"
say "sha256 (after arm):"; sha256sum "$R/bafter-p003/bin/llama-server" "$R/bafter-p003/bin/libggml-sycl.so."* 2>/dev/null
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
say "llama-server --version (cwd=/home/opencode, outside git tree):"
(cd /home/opencode && "$R/bafter-p003/bin/llama-server" --version 2>&1 | head -3)
say "build dir size: $(du -sh "$R/bafter-p003" | cut -f1)"
say "=== ALL DONE ==="
