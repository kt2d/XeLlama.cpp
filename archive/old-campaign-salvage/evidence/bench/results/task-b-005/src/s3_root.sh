#!/bin/bash
# TASK-B-005 / §9.17 Option-3 bounded S3 privilege attempt — SINGLE sudo -S try.
# This script runs ONLY inside one `sudo -S` invocation (password via stdin,
# value never in argv/echo/transcript; C-06). Behaviour:
#   1) engine-telemetry probe as root (zesDeviceEnumEngineGroups + 8 s @ 20 ms)
#   2) if engines present -> launch long-lived root sampler (state-file driven,
#      self-exit after --max-lifetime) so NO further sudo invocation is needed
#   3) write $R/s3_mode (GRANTED/DENIED) consumed by window scripts
umask 000
R=/tmp/opencode/task-b005
export ZES_ENABLE_SYSMAN=1
echo "S3_ROOT_BEGIN $(date -u +%FT%TZ)"
id
timeout 40 $R/bin/sysman_sampler --interval-ms 20 --seconds 8 > "$R/s3_root_probe.csv" 2>&1
rc=$?
echo "probe_rc=$rc"
grep '^H,enum_engines' "$R/s3_root_probe.csv"
if [ "$rc" = "0" ] && grep -q '^S,' "$R/s3_root_probe.csv"; then
  echo GRANTED > "$R/s3_mode"
  echo OFF > "$R/s3_state"
  nohup $R/bin/sysman_sampler --interval-ms 10 --mem-every 10 --state-file "$R/s3_state" \
    --max-lifetime 50400 > "$R/s3_engine_full.csv" 2>&1 &
  echo "ROOT_SAMPLER pid=$! lifetime=14h state-file=$R/s3_state"
  echo "S3_MODE=GRANTED"
else
  echo DENIED > "$R/s3_mode"
  echo "S3_MODE=NOT_GRANTED (engine telemetry unavailable even as root rc=$rc)"
fi
echo "S3_ROOT_END $(date -u +%FT%TZ)"
