#!/bin/bash
# TASK-B-DECFA-1 F1 build (G4): fork @ ab789a246 + frozen knob patch
# (working-tree diff sha 9f3deba5…9f82f, FROZEN post Code Review record #26).
# Configure face: imp001 build_oracle.sh face + b003 r6 FINAL deviations
# (30_implement/TASK-B-003.md §r6.4-5): -DLLAMA_BUILD_TESTS=OFF, SERVER/CLI
# left default-ON (oracle's -DLLAMA_BUILD=OFF dropped per r6); Release
# icx/icpx 2026.2; SYCL+F16+DNN+GRAPH+HOST_MEM_FALLBACK+LEVEL_ZERO_API;
# DNNL_DIR=2026.0 (production face); OPENMP ON, NATIVE ON; LLAMA_CURL=OFF;
# GGML_SYCL_DEVICE_ARCH empty. XMX: pin default ON (ggml/CMakeLists.txt:254,
# recorded §2.8 face) — passed explicitly here so the face is machine-recorded.
# CPU-only build; no GPU; scratch only; nothing outside decfa1/ touched.
set -x
S=/mnt/nvme/.task003/decfa1
SRV=$S/fork
BUILD=$S/build-f1
source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
echo "ICPX: $(icpx --version | head -1)"
echo "CMAKE: $(cmake --version | head -1)"
cd "$SRV" && git rev-parse HEAD && git status --porcelain && git diff | sha256sum
DNNL26=/opt/intel/oneapi/dnnl/2026.0
cmake -S "$SRV" -B "$BUILD" -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx \
  -DCMAKE_INSTALL_PREFIX="$BUILD/install" \
  -DGGML_SYCL=ON -DGGML_SYCL_F16=ON -DGGML_SYCL_DNN=ON -DGGML_SYCL_GRAPH=ON \
  -DGGML_SYCL_HOST_MEM_FALLBACK=ON -DGGML_SYCL_SUPPORT_LEVEL_ZERO_API=ON \
  -DGGML_SYCL_SUPPORT_XMX=ON \
  -DGGML_SYCL_TARGET=INTEL -DGGML_SYCL_DEVICE_ARCH= \
  -DGGML_OPENMP=ON -DGGML_NATIVE=ON \
  -DLLAMA_BUILD_TESTS=OFF -DLLAMA_CURL=OFF \
  -DDNNL_DIR="$DNNL26/lib/cmake/dnnl" 2>&1
RC_CFG=$?
echo "CONFIGURE_RC=$RC_CFG"
[ $RC_CFG -ne 0 ] && exit $RC_CFG
nice -n 19 cmake --build "$BUILD" --parallel 8
RC_BLD=$?
echo "BUILD_RC=$RC_BLD"
if [ $RC_BLD -eq 0 ]; then
  cmake --install "$BUILD" 2>&1 | tail -3
  echo "INSTALL_RC=$?"
fi
sha256sum "$BUILD/bin/llama-bench" "$BUILD/install/bin/llama-bench" \
  "$BUILD/install/lib/libggml.so" "$BUILD/install/lib/libggml-base.so" \
  "$BUILD/install/lib/libggml-cpu.so" "$BUILD/install/lib/libggml-sycl.so" \
  "$BUILD/install/lib/libllama.so" 2>/dev/null
echo "FORK-POST: $(cd $SRV && git status --porcelain && git diff | sha256sum)"
echo F1-BUILD-EXIT rc=$RC_BLD $(date -Is)
