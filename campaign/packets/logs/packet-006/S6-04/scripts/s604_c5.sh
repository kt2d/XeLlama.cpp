#!/bin/bash
# S6-04 C-5 (optional, closes CodeReview R-04): census-originated warnings grep on the
# Arc raw build log of p006census. Read-only. No GPU.
set -u
LOG=/mnt/nvme/XeLlama.cpp/.packet002/repo/p006census-build.log
sha256sum "$LOG"
echo "total_lines=$(wc -l < "$LOG")"
echo "total_warnings=$(grep -c 'warning:' "$LOG" || true)"
echo "total_errors=$(grep -c 'error:' "$LOG" || true)"
echo "-- warnings attributed to ggml-sycl.cpp inside the census line regions --"
echo "   (instrumented-file regions: namespace 6785-6990; call sites 6993-6995/7018/7044/7084/7096/7138-7139)"
grep -E 'ggml-sycl\.cpp:[0-9]+:[0-9]+: warning' "$LOG" \
  | sed -E 's/.*ggml-sycl\.cpp:([0-9]+):.*/\1/' \
  | awk '$1>=6785 && $1<=6995 || $1==7018 || $1==7044 || $1==7084 || $1==7096 || ($1>=7138 && $1<=7139)' \
  | sort | uniq -c
echo "census_region_warning_lines_count=$(grep -E 'ggml-sycl\.cpp:[0-9]+:[0-9]+: warning' "$LOG" | sed -E 's/.*ggml-sycl\.cpp:([0-9]+):.*/\1/' | awk '$1>=6785 && $1<=6995 || $1==7018 || $1==7044 || $1==7084 || $1==7096 || ($1>=7138 && $1<=7139)' | wc -l)"
echo "-- any warning/error mentioning census identifiers or the microbench TU --"
grep -i -E 'p006_census|microbench|GGML_SYCL_GRAPH_CENSUS' "$LOG" | grep -i -E 'warning|error' | head -10
echo "census_identifier_warning_error_count=$(grep -i -E 'p006_census|microbench|GGML_SYCL_GRAPH_CENSUS' "$LOG" | grep -ci -E 'warning|error' || true)"
echo "C5_DONE"
