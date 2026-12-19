#!/bin/bash
# S7-07 evidence pull (Arc -> workspace bundle). Run from this bundle dir.
# Lesson applied (S7-06): single tar connection instead of many scp (scp rate-limit); guards logs +
# timeline + batch.out + census TSVs + per-run files arrive in one archive stream.
# Credentials: helper /tmp/opencode/ssh/ap.sh per established practice (no plaintext anywhere).
set -u
cd "$(cd "$(dirname "$0")/.." && pwd)" || exit 1
export SSHPASS=$(sh /tmp/opencode/ssh/ap.sh)
A=opencode@192.168.0.31
P=/mnt/nvme/XeLlama.cpp/.packet002/p007-run/s707
RS="k108_warm k108_base k108_K2_fa"
mkdir -p arc_evidence/census arc_evidence/runs arc_evidence/guards workspace_run_logs
sshpass -e ssh -o StrictHostKeyChecking=accept-new "$A" "
cd $P && tar czf - timeline.txt logs/phase0-prewindow.txt logs/phase0-postwindow.txt logs/batch.out \
  census/*.tsv \
  \$(for r in $RS; do for f in conditions.txt requests.jsonl acceptance_lines.txt assert_scan.txt \
      census_on_evidence.txt census_off_probe.txt firing_signature.txt ablate_banner.txt \
      ablation_not_possible.txt jit_before.txt jit_after.txt vram_postload.txt vram_poll.tsv monitor.txt server.log.gz; do \
      [ -e runs/\$r/\$f ] && echo runs/\$r/\$f; done; done)" | tar xzf - --transform='s|^logs/phase0-prewindow.txt|arc_evidence/guards/phase0-prewindow.txt|;s|^logs/phase0-postwindow.txt|arc_evidence/guards/phase0-postwindow.txt|;s|^logs/batch.out|workspace_run_logs/batch.out|;s|^timeline.txt|timeline.txt|;s|^census/|arc_evidence/census/|;s|^runs/|arc_evidence/runs/|' || exit 1
echo PULL_DONE
find arc_evidence workspace_run_logs -type f | sort
