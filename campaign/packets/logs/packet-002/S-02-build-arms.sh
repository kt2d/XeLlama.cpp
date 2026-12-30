#!/bin/bash
# S-02 both-arm full builds on Arc host (ryzen-5600). JIT default (GGML_SYCL_DEVICE_ARCH NOT set —
# S-01 AOT/JIT production check is blocked, so per 10_plan.md D3 the JIT default applies).
# Builds only. No GPU execution, no inference, no git in the shared tree (this clone is ours).
set -u
ROOT=/mnt/nvme/XeLlama.cpp/.packet002/repo
cd "$ROOT" || exit 9
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
export ONEAPI_ROOT=/opt/intel/oneapi
SUM=/mnt/nvme/XeLlama.cpp/.packet002/summary.txt
: > "$SUM"

say(){ echo "[$(date -u +%FT%TZ)] $*" | tee -a "$SUM"; }

CMAKE_FLAGS="-DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON"

say "=== toolchain ==="
{ cmake --version; icpx --version; } >>"$SUM" 2>&1
say "unset GGML_SYCL_DEVICE_ARCH => JIT default: [${GGML_SYCL_DEVICE_ARCH:-<unset>}]"

build_arm(){
  local name=$1 rev=$2
  say "=== ARM $name checkout $rev ==="
  git checkout --detach "$rev" >>"$name-checkout.log" 2>&1 || { say "$name checkout FAILED"; return 1; }
  say "HEAD now: $(git rev-parse HEAD)"
  say "configure: cmake -S . -B $name $CMAKE_FLAGS"
  local t0=$(date +%s)
  cmake -S . -B "$name" $CMAKE_FLAGS > "$name-configure.log" 2>&1
  local rc=$?
  say "configure exit=$rc in $(( $(date +%s)-t0 ))s (log: $name-configure.log)"
  [ $rc -ne 0 ] && { tail -20 "$name-configure.log" | tee -a "$SUM"; return 1; }
  # prove JIT mode in the CMake config
  grep -iE "spir64_gen|device (arch|target)|GGML_SYCL_TARGET" "$name-configure.log" > "$name-aotjit.log" 2>&1 || true
  echo "aot/evidence lines: $(wc -l < "$name-aotjit.log") (0 = no AOT device-arch handling in configure => JIT)" >> "$name-aotjit.log"
  t0=$(date +%s)
  cmake --build "$name" -j 8 > "$name-build.log" 2>&1
  rc=$?
  local el=$(( $(date +%s)-t0 ))
  say "build exit=$rc in ${el}s (~$((el/60))min) (log: $name-build.log)"
  say "build errors: $(grep -c 'error:' $name-build.log) | warnings total: $(grep -c 'warning:' $name-build.log) | top-k-mask.* warnings: $(grep 'warning:' $name-build.log | grep -c 'top-k-mask')"
  say "last build lines:"; tail -3 "$name-build.log" | tee -a "$SUM"
  local lib=$(find "$name" -name 'libggml-sycl.a' -o -name 'libggml-sycl.so*' | head -1)
  say "sycl lib: ${lib:-NOT FOUND} ($(du -h ${lib:-/dev/null} 2>/dev/null | cut -f1))"
  say "nm top_k_mask in $lib:"
  { nm -C "$lib" 2>/dev/null | grep -i 'top_k_mask' ; echo "nm-grep-exit=$?"; } | tee -a "$SUM"
  say "nm un-demangled (mangled) topkmask:"
  { nm "$lib" 2>/dev/null | grep -i 'top_k_mask'; } | tee -a "$SUM"
  say "llama-server binary: $(find $name -name llama-server -type f | head -1)"
  say "build dir size: $(du -sh $name | cut -f1)"
  return $rc
}

build_arm bbase 714a139ec || say "BASELINE ARM FAILED"
build_arm bafter top-k-mask || say "AFTER ARM FAILED"
say "=== ALL DONE rc marker ==="
