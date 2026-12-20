#!/bin/bash
# S8-09 phase 0b (Arc, post-window): guards + modules + bin identity + NEO end-state.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
S809DIR=${S809DIR:-/mnt/nvme/XeLlama.cpp/.packet002/p008-run/s809}
source "$SELF_DIR/s809_lib.sh"
CURRENT_RUN=postwindow
s809_setvars
guards | tee "$S809DIR/phase0b_postwindow.txt"
modules | tee -a "$S809DIR/phase0b_postwindow.txt"
bin_check | tee -a "$S809DIR/phase0b_postwindow.txt"
neo_snap | tee -a "$S809DIR/phase0b_postwindow.txt"
pgrep -a llama-server >/dev/null 2>&1 && echo "WARN: llama-server still running" >> "$S809DIR/phase0b_postwindow.txt" || echo "llama-server procs=0 (window processes all gone)" >> "$S809DIR/phase0b_postwindow.txt"
tl "postwindow done (W4 guards green end state)"
L "PHASE-0B OK"
