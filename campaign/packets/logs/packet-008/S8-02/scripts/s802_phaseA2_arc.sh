#!/bin/bash
# S8-02 phase A redo: replace p008-probe ref (include fix) + re-add worktree + rerun gates.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
X=$R/xfer-s802
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
(cd "$X" && sha256sum -c p008probe.bundle.sha256) || { log "FATAL sha"; exit 1; }
git -C "$R/repo" worktree remove "$R/wt-p008probe" && log "worktree removed"
git -C "$R/repo" branch -D p008-probe && log "old branch deleted"
git -C "$R/repo" fetch "$X/p008probe.bundle" refs/heads/p008-probe:refs/heads/p008-probe || { log "FATAL fetch"; exit 2; }
git -C "$R/repo" merge-base --is-ancestor 54dfcb425089ee7ff5104aa758c6c2d5db0596d3 p008-probe && log "is-ancestor: OK"
C=$(git -C "$R/repo" rev-list --count p007-census2..p008-probe); log "range count (expect 1): $C"
[ "$C" = "1" ] || exit 3
log "refs: ablate=$(git -C "$R/repo" rev-parse p007-ablate) census2=$(git -C "$R/repo" rev-parse p007-census2)"
git -C "$R/repo" worktree add "$R/wt-p008probe" p008-probe 2>&1 | tail -1
git -C "$R/wt-p008probe" rev-parse HEAD
log "unit test rerun:"
bash "$R/wt-p008probe/p008_probe/build_test.sh" "$R/wt-p008probe" "$X/unit-test-out.txt"; rc=$?
log "unit rc=$rc"
tail -12 "$X/unit-test-out.txt"
log "PHASE_A2_DONE rc=$rc"
exit $rc
