#!/bin/bash
# S6-04 microbench run (first execution ever; GPU window only).
# Joins to census by device_name == dev_phys (C-6). launch floor is a runtime-memcpy
# envelope (conservative; disclosed in arithmetic notes).
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
source "$SELF_DIR/s604_lib.sh"
s604_setvars; s604_env8

guards; modules; micro_check
TSV=$S604/micro/microbench-b12987.tsv
PROG=$S604/micro/microbench-b12987.stderr
if [ -e "$TSV" ]; then
  TS=$(date -u +%Y%m%dT%H%M%SZ); mv "$TSV" "$TSV.superseded-$TS"; L "superseded old microbench tsv"
fi
L "microbench START (this is the first run of the tool; expect a few minutes)"
t0=$SECONDS
"$MICRO" > "$TSV" 2> "$PROG"
rc=$?
L "microbench END rc=$rc wall_s=$((SECONDS - t0))"
head -1 "$TSV"
wc -l "$TSV"
guards; modules
exit $rc
