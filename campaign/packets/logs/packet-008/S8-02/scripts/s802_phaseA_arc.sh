#!/bin/bash
# S8-02 phase A (Arc): bundle accept + graft detector + worktree add + static gates.
# MEASUREMENT ONLY. Read-only w.r.t. the nest repo refs; only new artifacts are
# refs/heads/p008-probe and the wt-p008probe worktree.
set -u
R=/mnt/nvme/XeLlama.cpp/.packet002
X=$R/xfer-s802
BUNDLE=$X/p008probe.bundle
log(){ echo "[$(date -u +%FT%TZ)] $*"; }
mkdir -p "$X"
log "PRE: nest refs"
git -C "$R/repo" rev-parse p007-ablate p007-census2 2>&1
log "PRE: worktrees"
git -C "$R/repo" worktree list
log "sha check"
(cd "$X" && sha256sum -c p008probe.bundle.sha256) || { log "FATAL sha"; exit 1; }
log "fetch bundle into nest repo"
git -C "$R/repo" fetch "$BUNDLE" refs/heads/p008-probe:refs/heads/p008-probe || { log "FATAL fetch"; exit 2; }
log "GRAFT detector"
git -C "$R/repo" merge-base --is-ancestor 54dfcb425089ee7ff5104aa758c6c2d5db0596d3 p008-probe && log "is-ancestor census2: OK"
C=$(git -C "$R/repo" rev-list --count p007-census2..p008-probe); log "range count (expect 1): $C"
[ "$C" = "1" ] || { log "FATAL graft count"; exit 3; }
AB=$(git -C "$R/repo" rev-parse p007-ablate); CE=$(git -C "$R/repo" rev-parse p007-census2)
log "POST refs: p007-ablate=$AB p007-census2=$CE (expect 7eca679bb... / 54dfcb425...)"
log "worktree add"
[ -e "$R/wt-p008probe" ] && { log "FATAL wt dir exists"; exit 4; }
git -C "$R/repo" worktree add "$R/wt-p008probe" p008-probe 2>&1 | tail -2
git -C "$R/wt-p008probe" rev-parse HEAD
log "STATIC gates in worktree"
git -C "$R/wt-p008probe" diff --numstat p007-census2..HEAD | awk '{a+=$1; d+=$2} END {print "numstat: added="a" deleted="d}'
echo "deleted-line detail (expect exactly 2 census \\n tails):"
git -C "$R/wt-p008probe" diff p007-census2..HEAD -- ggml/ | grep -E '^-[^-]'
echo "marker grep (files with NEVER MERGE or TAG_P008):"
git -C "$R/wt-p008probe" grep -l "TAG_P008_PROBE" p008-probe -- ggml/src/ggml-sycl p008_probe | sed 's/^/  /'
bash -n "$R/wt-p008probe/p008_probe/build_test.sh" && bash -n "$R/wt-p008probe/p008_probe/probe/build_probe.sh" && log "bash -n OK"
log "offline unit test (CPU-only, Arc g++):"
bash "$R/wt-p008probe/p008_probe/build_test.sh" "$R/wt-p008probe" "$X/unit-test-out.txt"; log "unit rc=$?"
log "PHASE_A_DONE"
