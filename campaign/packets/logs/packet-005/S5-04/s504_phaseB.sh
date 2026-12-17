#!/bin/bash
# S5-04 Phase B: stage1 FULL build (p005s1, JIT, LLAMA_BUILD_SERVER=ON, set +u guard),
# bin identity (--version + libllama.so sha256), nm survival record, asset guards.
# GPU untouched: compile/link + --version once (cwd outside git tree).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s504
TIP1=d54627ec77cd28559501e154f2e8a97f0add906c
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
say "start: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD)"
[ "$(git rev-parse HEAD)" = "$TIP1" ] || { say "FATAL: stage1 tip not checked out"; exit 44; }
say "guards: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
say "toolchain: $(cmake --version | head -1) | $(icpx --version | head -1)"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
say "JIT: GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
[ -d p005s1 ] && { say "FATAL: p005s1 exists (expect fresh)"; exit 45; }
t0=$(date +%s)
cmake -S . -B p005s1 -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p005s1-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -E "GGML_SYCL_TARGET|GGML_SYCL_XMX|CMAKE_BUILD_TYPE:|GGML_SYCL_DEVICE_ARCH" "$R/p005s1-configure.log" | head -5
[ $ce -eq 0 ] || { say "FATAL configure"; tail -20 "$R/p005s1-configure.log"; exit 45; }
say "build -j 8 (precedent ~240s; live log $R/p005s1-build.log) ..."
cmake --build p005s1 -j 8 > "$R/p005s1-build.log" 2>&1
be=$?; t2=$(date +%s)
say "BUILD exit=$be in $((t2-t1))s  (acceptance 2)"
say "build errors: $(grep -c 'error:' "$R/p005s1-build.log") | warnings: $(grep -c 'warning:' "$R/p005s1-build.log")"
tail -2 "$R/p005s1-build.log"
[ $be -eq 0 ] || { say "FATAL build"; tail -40 "$R/p005s1-build.log"; exit 46; }
say "AOT-SG grep in build log (expect 0): $(grep -c 'GGML_SYCL_XMX_AOT_SG' "$R/p005s1-build.log")"
say "=== bin identity (acceptance 3) ==="
(cd /home/opencode && "$R/p005s1/bin/llama-server" --version > "$S/version.txt" 2>&1); cat "$S/version.txt"
sha256sum "$R/p005s1/bin/llama-server" "$R/p005s1/bin/"libllama.so* "$R/p005s1/bin/"libggml-sycl.so* > "$S/bin_identity_build.txt" 2>&1; cat "$S/bin_identity_build.txt"
say "=== nm survival record (acceptance 5; F-11(b) pre-record) ==="
{
  echo "# stage1 tip $(git rev-parse HEAD) | p005s1/bin/libggml-sycl.so"
  echo "## sg8 launcher must be GONE (expect 0):"
  nm -C p005s1/bin/libggml-sycl.so | grep -c mul_mat_vec_q_sg8 || true
  echo "## mmvq op + XMX path survival (expect >=1 each):"
  nm -C p005s1/bin/libggml-sycl.so | grep -c 'ggml_sycl_op_mul_mat_vec_q(' || true
  nm -C p005s1/bin/libggml-sycl.so | grep -c xmx_mul_mat_ncols || true
  echo "## grouped GEMM esimd instantiations: NW8 (xehpg) / NW16 (xe2) survival (expect >=1 each):"
  nm -C p005s1/bin/libggml-sycl.so | grep -c 'grouped_gemm_arch<ggml_sycl_xmx::xehpg' || true
  nm -C p005s1/bin/libggml-sycl.so | grep -c 'grouped_gemm_arch<ggml_sycl_xmx::xe2' || true
  echo "## baseline (p005base) same greps for comparison:"
  nm -C p005base/bin/libggml-sycl.so | grep -c 'grouped_gemm_arch<ggml_sycl_xmx::xehpg' || true
  nm -C p005base/bin/libggml-sycl.so | grep -c 'grouped_gemm_arch<ggml_sycl_xmx::xe2' || true
  echo "## F-11(b) fattn sg8 symbols survival (expect >=1):"
  nm -C p005s1/bin/libggml-sycl.so | grep -i fattn | grep -ci sg8 || true
  echo "## dmmv esimd consumer instantiation (expect >=1):"
  nm -C p005s1/bin/libggml-sycl.so | grep -c esimd_reorder_q || true
} 2>&1 | tee "$S/nm_stage1.txt"
say "=== asset guards (unchanged) ==="
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p005base/bin/libllama.so" > "$S/assets-after.txt" 2>&1; cat "$S/assets-after.txt"
say "shared tree HEAD after: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "service after: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "build log shas:"; sha256sum "$R/p005s1-configure.log" "$R/p005s1-build.log" | tee "$S/build_log_shas.txt"
say "build dir size: $(du -sh "$R/p005s1" | cut -f1)"
say "=== 8 scratch ref cleanup: drop refs/research/p005-32728 ==="
git update-ref -d refs/research/p005-32728
say "research refs left: $(git for-each-ref refs/research | wc -l)"
say ".git/shallow: $(test -f .git/shallow && wc -l < .git/shallow || echo absent)"
say "nest state after: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD) dirty=$(git status --porcelain | grep -vc '^??')"
say "=== PHASE B DONE (build exit $be) ==="
