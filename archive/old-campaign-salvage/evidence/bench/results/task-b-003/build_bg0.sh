#!/bin/bash
# build_bg0.sh — TASK-B-003 BG-0 harness build (host task dir only).
# Faces: xellama asset kernels (verbatim tree) + libggml@ab789a246 (oracle
# install = F0 vanilla build face; CMAKE_HOME_DIRECTORY = pin clone).
set -e
B=/mnt/nvme/.task003/b003
O=/mnt/nvme/.task003/imp001/build-oracle/install
D=/opt/intel/oneapi/dnnl/2026.0
source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
mkdir -p "$B/bg0/build"
cd "$B/bg0/build"
FLAGS="-fsycl -ffp-contract=off -fms-extensions -O2"
echo "[bg0-build] $(date -u +%FT%TZ) compile kvcache.cpp"
nice -n 19 icpx $FLAGS -I "$B/xellama" -c "$B/xellama/kernels/kvcache.cpp" -o kvcache.o
echo "[bg0-build] $(date -u +%FT%TZ) compile arms.cpp"
nice -n 19 icpx $FLAGS -I "$B/xellama" -c "$B/xellama/bench/arms.cpp" -o arms.o
echo "[bg0-build] $(date -u +%FT%TZ) compile bg0_main.cpp"
nice -n 19 icpx $FLAGS -I "$B/xellama" -I "$O/include" -c "$B/bg0/bg0_main.cpp" -o bg0_main.o
echo "[bg0-build] $(date -u +%FT%TZ) link"
nice -n 19 icpx $FLAGS bg0_main.o kvcache.o arms.o -o bg0 \
  -L "$O/lib" -L "$D/lib" -lggml -lggml-base -Wl,--allow-shlib-undefined
sha256sum bg0
echo "[bg0-build] $(date -u +%FT%TZ) BUILD_RC=0"
