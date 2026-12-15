#!/bin/bash
#!/bin/bash
# TASK-B-GDN-1 — bw_copy sweep helper: ONE leg command running the frozen
# footprint ladder sequentially (one gdn_micro process at a time — single-process
# face). Invoked ONLY inside a crl3_leg via w1/w2 scripts. rc!=0 on any size.
G=/mnt/nvme/.task003/gdn1
source "$G/scripts/paths.inc"   # exports G E MICRO (kept in sync by MANIFEST shas)
dev=$1; W=$2; tag=$3
for F in 4000000 8000000 16000000 32000000 64000000 128000000 256000000; do
  ZES_ENABLE_SYSMAN=1 "$MICRO" --mode bwcopy --device "$dev" --footprint "$F" \
    --mix 0.40 --reps 5 --out "$E/${W}_${tag}_${F}_micro.csv" || exit $?
done
exit 0
