#!/bin/bash
# TASK-B-DECFA-1: build b005_decode harness (recorded source, byte-identity
# checked) against the DECFA-1 F1 install. CPU-only. The recorded instrument
# face (47_ §12.1/§17.0) is 1144fd37…a324; precedent (TASK-B-003 §r6, §16.4):
# the harness is the same binary across install faces (LD_LIBRARY_PATH selects
# libs at runtime; no rpath embed), so identity here validates the DECFA-1 link.
set -x
cd /mnt/nvme/.task003/decfa1/tools
source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
export CC=icpx
B=/mnt/nvme/.task003/decfa1/build-f1/install
icpx -O2 -std=c++17 src/b005_decode.cpp -I$B/include -L$B/lib -Wl,-rpath-link=$B/lib -lllama -lggml -lggml-base -o bin/b005_decode 2>&1
echo HARNESS_BUILD_RC=$?
ls -la bin/
sha256sum bin/*
sha256sum bin/b005_decode | grep -q "^1144fd37" && echo HARNESS_SHA_MATCH_RECORDED || echo HARNESS_SHA_DIFFERS_RECORDED
ldd bin/b005_decode | grep -E "llama|ggml" | head -5
echo INSTRUMENTS-HARNESS-EXIT $(date -Is)
