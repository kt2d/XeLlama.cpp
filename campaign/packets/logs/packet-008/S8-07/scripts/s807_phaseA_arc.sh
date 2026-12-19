#!/bin/bash
# S8-07 phase A (Arc): bundle accept + graft detectors + worktree add +
# CPU unit test (g++; workspace has no compiler - S8-02 lesson) + static
# non-interference greps. NO GPU, NO build, NO server.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
X=$R/xfer-s807
W=$R/wt-p008fa
REPO=$R/repo
S=$X/evid-A
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
say(){ echo; echo "=== $* ==="; }
mkdir -p "$S"

say "sha check"
(cd "$X" && sha256sum -c p008fa.bundle.sha256) || { log "FATAL sha"; exit 1; }

say "PRE: nest refs"
git -C "$REPO" rev-parse campaign-2026-12 p008-probe 2>&1
git -C "$REPO" worktree list

say "fetch bundle (p008-fa) into nest repo"
git -C "$REPO" fetch "$X/p008fa.bundle" refs/heads/p008-fa:refs/heads/p008-fa || { log "FATAL fetch"; exit 2; }

say "GRAFT detectors"
# bundle base 8099914ec = nest campaign tip at bundle time; workspace tip 6b470bb6e
# must be an ancestor of p008-fa and the delta 8099914ec..p008-fa must be exactly
# 67 (campaign commits) + 1 (S8-07 impl) = 68, with p008-fa tip matching workspace.
git -C "$REPO" merge-base --is-ancestor 6b470bb6e93a22cb13cc3b691b3c95274b3078fa p008-fa && log "is-ancestor 6b470bb6e: OK" || { log "FATAL ancestry"; exit 3; }
C=$(git -C "$REPO" rev-list --count 8099914ec417b498418d52733aeb7e0165b5dc6e..p008-fa); log "range count 8099914ec..p008-fa (expect 68): $C"
[ "$C" = "68" ] || { log "FATAL graft count"; exit 4; }
T=$(git -C "$REPO" rev-parse p008-fa); log "p008-fa tip: $T (expect 8a1ab2662c4da414be9c095a56a93507a0d2f75f)"
[ "$T" = "8a1ab2662c4da414be9c095a56a93507a0d2f75f" ] || { log "FATAL tip"; exit 5; }

say "worktree add"
git -C "$REPO" worktree add "$W" p008-fa || { log "FATAL worktree"; exit 6; }
git -C "$W" log --oneline -1
git -C "$W" status --porcelain | head -3

say "CPU unit test (exact production header, g++ -std=c++17 -Wall -Wextra)"
cd "$W" && bash p008_fa/build_test.sh "$W" "$S/unit_test.txt"
U=$?
log "unit test rc=$U"
[ "$U" = "0" ] || { log "FATAL unit test"; exit 7; }

say "static non-interference greps"
# qmax==1 equivalence anchor: gate call site + parse default
grep -n "sparse_fa_q_gate" ggml/src/ggml-sycl/fattn-sparse.cpp | head -3
grep -n "g_ggml_sycl_sparse_fa_qmax" ggml/src/ggml-sycl/ggml-sycl.cpp | head -5
# diff vs campaign base touches ONLY the 3 production files + p008_fa/
git -C "$W" diff --name-only 6b470bb6e..p008-fa | tee "$S/diff_files.txt"
N=$(git -C "$W" diff --name-only 6b470bb6e..p008-fa | wc -l)
log "changed files: $N (expect 6)"
[ "$N" = "6" ] || { log "FATAL file count"; exit 8; }

log "PHASE-A-DONE rc=0"
