#!/bin/bash
# S5-04 Phase B2: rebuild p005s1 AFTER shallow-graft repair (build-info 115 was a graft artifact;
# rev-list HEAD is 12978 again). Same tree (stage1 tip), same config. Final identity source.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s504
TIP1=d54627ec77cd28559501e154f2e8a97f0add906c
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
[ "$(git rev-parse HEAD)" = "$TIP1" ] || { say "FATAL: HEAD"; exit 44; }
say "rev-list HEAD: $(git rev-list --count HEAD) (must be 12978)"
[ "$(git rev-list --count HEAD)" = "12978" ] || { say "FATAL: history still truncated"; exit 44; }
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
say "JIT: GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
say "moving graft-era build dir aside: p005s1 -> p005s1_rejected_build115"
[ -d p005s1 ] && mv p005s1 p005s1_rejected_build115
t0=$(date +%s)
cmake -S . -B p005s1 -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p005s1-configure.log" 2>&1
ce=$?; t1=$(date +%s); say "configure exit=$ce in $((t1-t0))s"
[ $ce -eq 0 ] || { tail -20 "$R/p005s1-configure.log"; exit 45; }
cmake --build p005s1 -j 8 > "$R/p005s1-build.log" 2>&1
be=$?; t2=$(date +%s)
say "REBUILD exit=$be in $((t2-t1))s | errors: $(grep -c 'error:' "$R/p005s1-build.log") | warnings: $(grep -c 'warning:' "$R/p005s1-build.log")"
tail -2 "$R/p005s1-build.log"
[ $be -eq 0 ] || { tail -40 "$R/p005s1-build.log"; exit 46; }
say "AOT-SG grep in build log (expect 0): $(grep -c 'GGML_SYCL_XMX_AOT_SG' "$R/p005s1-build.log")"
say "=== bin identity (acceptance 3, FINAL) ==="
(cd /home/opencode && "$R/p005s1/bin/llama-server" --version > "$S/version.txt" 2>&1); cat "$S/version.txt"
sha256sum "$R/p005s1/bin/llama-server" "$R/p005s1/bin/"libllama.so* "$R/p005s1/bin/"libggml-sycl.so* > "$S/bin_identity_build.txt" 2>&1; cat "$S/bin_identity_build.txt"
say "=== nm survival record (FINAL) ==="
{
  echo "# stage1 tip $(git rev-parse HEAD) | p005s1/bin/libggml-sycl.so (rebuild after graft repair)"
  echo "## sg8 launcher must be GONE (expect 0):"; nm -C p005s1/bin/libggml-sycl.so | grep -c mul_mat_vec_q_sg8 || true
  echo "## mmvq op + XMX path survival (expect >=1 each):"
  nm -C p005s1/bin/libggml-sycl.so | grep -c 'ggml_sycl_op_mul_mat_vec_q(' || true
  nm -C p005s1/bin/libggml-sycl.so | grep -c xmx_mul_mat_ncols || true
  echo "## grouped GEMM esimd NW8 (xehpg) survival, stage1 vs baseline p005base:"
  nm -C p005s1/bin/libggml-sycl.so | grep -c 'grouped_gemm' || true
  nm -C p005base/bin/libggml-sycl.so | grep -c 'grouped_gemm' || true
  echo "## grouped_gemm demangled sample (arch templ names):"
  nm -C p005s1/bin/libggml-sycl.so | grep grouped_gemm | head -4
  echo "## F-11(b) fattn sg8 symbols survival (expect >=1):"
  nm -C p005s1/bin/libggml-sycl.so | grep -i fattn | grep -ci sg8 || true
  echo "## dmmv esimd reorder instantiation (expect >=1):"
  nm -C p005s1/bin/libggml-sycl.so | grep -c reorder_q || true
} 2>&1 | tee "$S/nm_stage1.txt"
say "=== asset guards (FINAL) ==="
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p005base/bin/libllama.so" > "$S/assets-after.txt" 2>&1; cat "$S/assets-after.txt"
say "shared tree HEAD after: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "service after: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "build log shas:"; sha256sum "$R/p005s1-configure.log" "$R/p005s1-build.log" | tee "$S/build_log_shas.txt"
say "=== PHASE B2 DONE (rebuild exit $be) ==="
