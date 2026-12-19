#!/bin/bash
# [TAG_P008_PROBE] build the FA dispatch-path probe against an existing p008probe build dir.
# MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
# The probe links the tree's libggml (static backend registry provides the SYCL backend).
# usage: bash build_probe.sh <build-dir> [outfile-binary]
set -u
B=${1:?usage: build_probe.sh <build-dir> [binary]}
OUT=${2:-/tmp/s802_probe}
SELF=$(cd "$(dirname "$0")" && pwd)   # resolve $0 before any cd (lesson)
REPO=$(cd "$SELF/../.." && pwd)
LIBDIR=""
for d in "$B/ggml/src" "$B/bin" "$B"; do
  if compgen -G "$d/libggml.so*" > /dev/null 2>&1; then LIBDIR=$d; break; fi
done
[ -n "$LIBDIR" ] || { echo "FATAL: libggml.so not found under $B"; exit 2; }
# libggml.so is the thin frontend; the implementation symbols live in libggml-base.so -> link both.
# --allow-shlib-undefined: the ggml libs' transitive deps (libsycl, MKL, oneAPI) resolve at RUNTIME
# via LD_LIBRARY_PATH + setvars; ld.bfd must not demand their completeness at link time.
BASDIR=""
for d in "$B/ggml/src" "$B/bin" "$B"; do
  if compgen -G "$d/libggml-base.so*" > /dev/null 2>&1; then BASDIR=$d; break; fi
done
[ -n "$BASDIR" ] || { echo "FATAL: libggml-base.so not found under $B"; exit 2; }
"${CXX:-g++}" -std=c++17 -Wall -O1 "$SELF/s802_probe.cpp" \
    -I "$REPO/ggml/include" -L "$LIBDIR" -L "$BASDIR" -Wl,--allow-shlib-undefined \
    -l:libggml.so -l:libggml-base.so -o "$OUT" || { echo "probe compile FAILED"; exit 3; }
echo "probe built: $OUT (LD_LIBRARY_PATH needs $LIBDIR and $BASDIR)"
