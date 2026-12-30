#!/bin/bash
# S4-01 p004log build: p004-capacity @0adf435ae (log-only reserve patch on 5b9d26fc6)
# nest clone .packet002/repo ; JIT (owner-confirmed 2026-12-16) ; LLAMA_BUILD_SERVER=ON
# GPU NOT touched: compile/link + --version only. Precedent: S3-01 build_arm_p003.sh.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
BUNDLE=$P002/s401/p004-capacity-0adf435ae.bundle
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
# ROOT CAUSE of S3-01 "pipeline shell stops at setvars": setvars.sh references unset vars;
# under `set -u` bash exits silently (stderr swallowed by >/dev/null). Guard with set +u/-u.
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
say "toolchain: $(cmake --version | head -1) | $(icpx --version | head -1)"
say "GGML_SYCL_DEVICE_ARCH before unset: [${GGML_SYCL_DEVICE_ARCH:-<unset>}]"
unset GGML_SYCL_DEVICE_ARCH
say "JIT (owner-confirmed 2026-12-16): GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
cd "$R"
say "HEAD before fetch: $(git rev-parse HEAD)"
git fetch "$BUNDLE" +p004-capacity:refs/heads/p004-capacity
say "fetched p004-capacity = $(git rev-parse p004-capacity)"
git checkout --detach p004-capacity 2>&1 | tail -2
say "HEAD now: $(git rev-parse HEAD)"
say "worktree dirty tracked lines: $(git status --porcelain | grep -v '^??' | wc -l)"
git diff --name-only 431b7ccf4 p004-capacity > "$P002/s401/diff-431b7ccf4-p004-capacity.txt"
say "diff 431b7ccf4..59d16c022 total files: $(wc -l < "$P002/s401/diff-431b7ccf4-p004-capacity.txt")"
git diff --name-only 431b7ccf4 p004-capacity -- ggml llama common tools examples server src CMakeLists.txt > "$P002/s401/diff-product.txt"
say "product-range files: $(wc -l < "$P002/s401/diff-product.txt") (expect 1: src/llama-context.cpp)"
cat "$P002/s401/diff-product.txt"
t0=$(date +%s)
say "configure p004log ..."
cmake -S . -B p004log -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p004log-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -E "GGML_SYCL_TARGET" "$R/p004log-configure.log" | head -2
say "build -j 8 (expect ~240s; detailed log keeps growing in $R/p004log-build.log) ..."
cmake --build p004log -j 8 > "$R/p004log-build.log" 2>&1
be=$?; t2=$(date +%s)
say "build exit=$be in $((t2-t1))s"
say "build errors: $(grep -c 'error:' "$R/p004log-build.log") | warnings: $(grep -c 'warning:' "$R/p004log-build.log")"
tail -2 "$R/p004log-build.log"
say "sha256 (p004log arm):"; sha256sum "$R/p004log/bin/llama-server" "$R/p004log/bin/libggml-sycl.so."* 2>/dev/null
say "llama-server --version (cwd=/home/opencode, outside git tree; GPU untouched):"
(cd /home/opencode && "$R/p004log/bin/llama-server" --version 2>&1 | head -3)
say "grep patch tag in binary: $(strings "$R/p004log/bin/llama-server" | grep -c LLAMA_RESERVE_TENSOR_LOG)"
say "build dir size: $(du -sh "$R/p004log" | cut -f1)"
say "post: HEAD=$(git rev-parse HEAD)"
say "=== ALL DONE ==="
