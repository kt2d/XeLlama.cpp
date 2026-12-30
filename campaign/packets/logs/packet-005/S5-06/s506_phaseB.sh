#!/bin/bash
# S5-06 Phase B: FULL build p005s2 (NEW dir; p005s1/p005base untouched) on stage2 tip,
# bin identity (--version + libllama.so sha256, standing practice), nm survival record with
# CR-05-01 fixed probe (mul_mat_vec_q_xmx) and CR-05-02 compile_commands counter (no find probe).
# JIT (GGML_SYCL_DEVICE_ARCH unset), LLAMA_BUILD_SERVER=ON, set +u guard. GPU run: none
# (--version once, cwd outside git tree).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s506
TIP2=$(git -C "$R" rev-parse HEAD)   # stage2 tip set by A2
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
[ "$(git branch --show-current)" = p005-xmx ] || { say "FATAL: branch"; exit 44; }
[ -z "$(git status --porcelain | grep -v '^??')" ] || { say "FATAL: tracked dirty"; exit 44; }
say "stage2 tip: $TIP2"
say "rev-list HEAD: $(git rev-list --count HEAD) (must be 12979 = 12978 + 1)"
[ "$(git rev-list --count HEAD)" = "12979" ] || { say "FATAL: count wrong (graft?)"; exit 44; }
[ -d p005s2 ] && { say "FATAL: p005s2 exists already"; exit 44; }
say "service before: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
say "JIT: GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}] | $(cmake --version | head -1) | $(icx --version | head -1)"

say "=== 1. configure p005s2 (new dir) ==="
t0=$(date +%s)
cmake -S . -B p005s2 -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p005s2-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
[ $ce -eq 0 ] || { tail -20 "$R/p005s2-configure.log"; exit 45; }

say "=== 2. FULL build ==="
cmake --build p005s2 -j 8 > "$R/p005s2-build.log" 2>&1
be=$?; t2=$(date +%s)
say "BUILD exit=$be in $((t2-t1))s | errors: $(grep -c 'error:' "$R/p005s2-build.log") | warnings: $(grep -c 'warning:' "$R/p005s2-build.log")"
tail -2 "$R/p005s2-build.log"
[ $be -eq 0 ] || { grep -n 'error:' "$R/p005s2-build.log" | head -30; exit 46; }
{
  echo "# warning mix p005s2 (stage1 p005s1 total was 15755; esimd.hpp 710, xmx-compat.hpp 0)"
  echo "total: $(grep -c 'warning:' "$R/p005s2-build.log")"
  echo "esimd.hpp: $(grep 'warning:' "$R/p005s2-build.log" | grep -c esimd.hpp || true)"
  echo "xmx-compat.hpp: $(grep 'warning:' "$R/p005s2-build.log" | grep -c xmx-compat.hpp || true)"
  echo "fused-gemm-esimd.cpp: $(grep 'warning:' "$R/p005s2-build.log" | grep -c fused-gemm-esimd.cpp || true)"
  echo "fused-gemm.cpp: $(grep 'warning:' "$R/p005s2-build.log" | grep -c 'fused-gemm\.cpp' || true)"
  echo "layout.hpp: $(grep 'warning:' "$R/p005s2-build.log" | grep -c layout.hpp || true)"
  echo "AOT-SG grep in build log (expect 0): $(grep -c 'GGML_SYCL_XMX_AOT_SG' "$R/p005s2-build.log")"
} 2>&1 | tee "$S/warning_mix.txt"
sha256sum "$R/p005s2-configure.log" "$R/p005s2-build.log" | tee "$S/build_log_shas.txt"

say "=== 3. bin identity (acceptance 4) ==="
(cd /home/opencode && "$R/p005s2/bin/llama-server" --version > "$S/version.txt" 2>&1); cat "$S/version.txt"
sha256sum "$R/p005s2/bin/llama-server" "$R/p005s2/bin/"libllama.so* "$R/p005s2/bin/"libggml-sycl.so* > "$S/bin_identity_build.txt" 2>&1; cat "$S/bin_identity_build.txt"

say "=== 4. nm survival record (acceptance 5; probes fixed per review CR-05-01/02) ==="
SY=p005s2/bin/libggml-sycl.so
{
  echo "# stage2 tip $TIP2 | p005s2/bin/libggml-sycl.so"
  echo "## CR-05-01 fixed survival probe mul_mat_vec_q_xmx (stage1=6, expect >=6):"
  nm -C $SY | grep -c mul_mat_vec_q_xmx || true
  echo "## sg8 launcher must stay GONE (expect 0):"
  nm -C $SY | grep -c mul_mat_vec_q_sg8 || true
  echo "## mmvq op survival (expect >=1):"
  nm -C $SY | grep -c 'ggml_sycl_op_mul_mat_vec_q(' || true
  echo "## grouped_gemm total (continuation counter; p005base=4409, p005s1=4409; stage2 = +3 adopted INSTANCE lines x4):"
  echo "stage2:    $(nm -C $SY | grep -c grouped_gemm || true)"
  echo "baseline:  $(nm -C p005base/bin/libggml-sycl.so | grep -c grouped_gemm || true)"
  echo "stage1:    $(nm -C p005s1/bin/libggml-sycl.so | grep -c grouped_gemm || true)"
  echo "## NW=8 AND NW=16 materialization survival, named types (acceptance 5; q4_K/q8_0 weights + q4_0 KV adopted at stage2 + F-09 existing iq3_xxs/q2_K):"
  for t in block_q4_K block_q8_0 block_q4_0 block_q5_K block_q6_K block_q3_K block_iq3_xxs block_q2_K block_iq4_nl block_iq4_xs block_iq3_s sycl::_V1::detail::half_impl::half sycl::_V1::ext::oneapi::bfloat16; do
    n16=$(nm -C $SY | grep -c "ggml_sycl_grouped_gemm_esimd<$t,.*16>(\|ggml_sycl_grouped_gemm_esimd<$t,.* 16>" || true)
    n8=$(nm -C $SY | grep -c "ggml_sycl_grouped_gemm_esimd<$t,.* 8>" || true)
    printf '  %-45s NW16=%s NW8=%s\n' "$t" "$n16" "$n8"
  done
  echo "## sample demangled names (q4_0 adopted pair):"
  nm -C $SY | grep 'ggml_sycl_grouped_gemm_esimd<block_q4_0' | head -4
  echo "## fattn sg8 symbols survival (continuity F-11(b), stage1=48):"
  nm -C $SY | grep -i fattn | grep -ci sg8 || true
  echo "## dmmv esimd reorder instantiation (continuity, stage1=680):"
  nm -C $SY | grep -c reorder_q || true
  echo "## nm -C | grep -ci xmx: stage2 / stage1 / baseline (informational):"
  nm -C $SY | grep -ci xmx || true
  nm -C p005s1/bin/libggml-sycl.so | grep -ci xmx || true
  nm -C p005base/bin/libggml-sycl.so | grep -ci xmx || true
  echo "## CR-05-02: compile_commands.json -DGGML_SYCL_SUPPORT_XMX TU count (replaces failed find probe; stage1=65, 32730 adds no new .cpp):"
  grep -o 'GGML_SYCL_SUPPORT_XMX' p005s2/compile_commands.json | wc -l
} 2>&1 | tee "$S/nm_stage2.txt"

say "=== 5. asset guards + cleanup ==="
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p005base/bin/libllama.so" "$R/p005s1/bin/libllama.so" > "$S/assets-after.txt" 2>&1; cat "$S/assets-after.txt"
say "p005s1 libllama.so must equal stage1 handoff 398088a0682fe6677d3e8a01586e752af58e5d0e6763e9f7e8364f03caecb037 (untouched)"
say "shared tree HEAD after: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "service after: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
git update-ref -d refs/research/p005-32730
say "research ref deleted: $(git show-ref | grep -c refs/research || echo 0) remaining"
say "rev-list HEAD after ref cleanup: $(git rev-list --count HEAD) | boundaries on HEAD chain: $(git rev-list --boundary HEAD | grep -c '^-')"
say "=== PHASE B DONE (build exit $be) ==="
