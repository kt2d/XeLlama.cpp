#!/bin/bash
# TASK-B-DECFA-1 M1.0 — instrument rebuild (CPU-ONLY, scratch only; recorded
# b005 sources, precedent: `47_` §12.1 "Instruments rebuilt (CPU-only, scratch,
# permitted)"). No GPU, no fork source, b003 tree untouched.
# Runtime GPU work is separate (sg render scripts); this compile needs no render group.
set -x
cd /mnt/nvme/.task003/decfa1/tools
SRC=/mnt/nvme/.task003/decfa1/tools/src   # copied from workspace canonical evidence (b005 src/), identity re-verified below
source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
export CC=icpx
icpx --version | head -1
sha256sum "$SRC/sysman_sampler.cpp" "$SRC/b005_decode.cpp"
icpx -O2 -std=c++17 "$SRC/sysman_sampler.cpp" -I/usr/include/level_zero -lze_loader -o bin/sysman_sampler 2>&1
echo SAMPLER_BUILD_RC=$?
# NOTE: b005_decode is built later against the DECFA-1 F1 install (not b003 — frozen tree).
# This script only pre-builds the llama-independent sampler so idle baselines can be attested.
ls -la bin/
sha256sum bin/*
echo INSTRUMENTS-SAMPLER-EXIT $(date -Is)
