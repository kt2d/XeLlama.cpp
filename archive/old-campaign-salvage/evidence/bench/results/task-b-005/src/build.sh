#!/bin/bash
# TASK-B-005 build script — CPU-ONLY compile of measurement instruments.
# Runs OUT-OF-TREE scratch only (/tmp/opencode/task-b005). No GPU. Production tree untouched.
# env exports inside script file (sg render PAM-sanitizes LD_LIBRARY_PATH); run: sg render -c "bash build.sh"
set -x
cd /tmp/opencode/task-b005
source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
export CC=icpx
B=/mnt/nvme/.task003/b003/build-f1/install
INC=$B/include
LIB=$B/lib
mkdir -p bin
icpx --version | head -2
ls -la $LIB/libllama.so $LIB/libggml.so 2>&1
icpx -O2 -std=c++17 src/sysman_sampler.cpp -I/usr/include/level_zero -lze_loader -o bin/sysman_sampler 2>&1
echo SAMPLER_BUILD_RC=$?
icpx -O2 -std=c++17 src/b005_decode.cpp -I$INC -L$LIB -Wl,-rpath-link=$LIB -lllama -lggml -lggml-base -o bin/b005_decode 2>&1
echo HARNESS_BUILD_RC=$?
ls -la bin/
sha256sum bin/*
