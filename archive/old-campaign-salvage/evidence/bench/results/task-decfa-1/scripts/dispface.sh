#!/bin/bash
E=/mnt/nvme/.task003/decfa1/evidence
for f in $E/s1-smoke-decfa1-20261214_s0.log $E/s1-smoke-decfa1-20261214_s1.log; do
  echo "## $f"
  echo "disp_count=$(grep -c 'FA-DISP' $f)"
  echo "-- histogram --"
  grep "FA-DISP" $f | awk '{print $3}' | sort | uniq -c
  echo "-- D set --"
  grep "FA-DISP" $f | grep -oE "D=-?[0-9]+" | sort | uniq -c
  echo "-- first 20 non-prefill rows --"
  grep "FA-DISP" $f | grep -vE "ONEDNN|MKL" | head -20
  echo "-- last 20 rows --"
  grep "FA-DISP" $f | tail -20
done
