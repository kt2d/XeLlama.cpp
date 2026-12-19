#!/bin/bash
E=/mnt/nvme/.task003/decfa1/evidence
grep -E "S3 rc|CRL3 STOP leg=s3|end=|elapsed|CRL3_FINAL" $E/window_s1-smoke-decfa1-20261214.log
f=$E/s1-smoke-decfa1-20261214_s3.log
if [ -f "$f" ]; then
  echo "disp=$(grep -c FA-DISP $f)"
  grep FA-DISP $f | awk '{print $3}' | sort | uniq -c
  echo "-- decode rows around step boundary --"
  grep FA-DISP $f | grep -vE "ONEDNN|MKL" | sed -n '1,6p;420,440p'
  echo "-- RUN lines --"
  grep -E "^(RUN|CTX|LOAD_MS|FILL_MS)" $f | head -5
  tail -3 $f
fi
