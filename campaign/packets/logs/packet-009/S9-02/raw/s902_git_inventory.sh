#!/bin/bash
# S9-02 asset inventory — READ-ONLY git/workspace queries (2026-12-20).
# No push, no fetch, no ref writes, no GPU, no Arc SSH, no production contact.
set -u
cd /workspaces/XeLlama.cpp
echo "== date =="; date -u +"%Y-%m-%dT%H:%M:%SZ"
echo; echo "== HEAD / tip =="
git rev-parse --abbrev-ref HEAD
git rev-parse HEAD
git log --oneline -1

echo; echo "== branch existence + exact shas (local) =="
for b in p007-census2 p007-ablate p008-probe p008-fa p008-fa-meas campaign-2026-12; do
  printf '%-18s ' "$b"
  git rev-parse --verify "refs/heads/$b" 2>/dev/null || echo MISSING
done

echo; echo "== remote-tracking refs (as of last fetch; NOT re-queried; push pending per PROMOTION-RECORD sec.6) =="
for b in p007-census2 p008-probe p008-fa p008-fa-meas campaign-2026-12; do
  printf 'origin/%-16s ' "$b"
  git rev-parse --verify "refs/remotes/origin/$b" 2>/dev/null || echo MISSING
done

echo; echo "== merge/ancestry facts (measured) =="
for b in p007-census2 p007-ablate p008-probe p008-fa-meas; do
  if git merge-base --is-ancestor "$b" campaign-2026-12; then echo "$b MERGED-into-campaign"; else echo "$b NOT-merged"; fi
done
git merge-base --is-ancestor p008-fa campaign-2026-12 && echo "p008-fa MERGED (promotion 1d0d5c21d)" || echo "p008-fa NOT-merged"
git merge-base --is-ancestor 54dfcb425 7eca679bb && echo "census2 ancestor-of ablate"
git merge-base --is-ancestor 54dfcb425 9d4a7a986 && echo "census2 ancestor-of probe"
git merge-base --is-ancestor 7eca679bb 9d4a7a986 || echo "ablate NOT ancestor-of probe (sibling branch off census2)"
git merge-base --is-ancestor 9d4a7a986 d29ab46d5 && echo "probe ancestor-of fa-meas"
git merge-base --is-ancestor fa6f0e67f d29ab46d5 || echo "p008-fa NOT ancestor-of fa-meas (fa entered fa-meas via cherry-pick)"

echo; echo "== production tree vs p008-fa ggml/ (tree-identity re-check, promotion record sec.2) =="
git diff --stat p008-fa campaign-2026-12 -- ggml/ | tail -1
echo "(no diffstat line above = 0 = tree-identical ggml/)"

echo; echo "== DRIFT CHECK: is the P007_ABLATE layer present on p008-fa-meas? =="
echo -n "P007_ABLATE files on p008-fa-meas(ggml/): "; git grep -l "P007_ABLATE" p008-fa-meas -- ggml/ | wc -l
echo -n "P007_ABLATE files on p007-ablate(ggml/):  "; git grep -l "P007_ABLATE" p007-ablate -- ggml/ | wc -l
echo -n "SPARSE_FA_QMAX on p007-ablate(ggml/):     "; git grep -l "SPARSE_FA_QMAX" p007-ablate -- ggml/ | wc -l
echo -n "SPARSE_FA_QMAX on p008-fa-meas(ggml/):    "; git grep -l "SPARSE_FA_QMAX" p008-fa-meas -- ggml/ | wc -l
echo -n "GGML_SYCL_GRAPH_CENSUS on p008-fa-meas:   "; git grep -l "GGML_SYCL_GRAPH_CENSUS" p008-fa-meas -- ggml/ | wc -l
echo -n "GGML_SYCL_FA_PROBE on p008-fa-meas:       "; git grep -l "GGML_SYCL_FA_PROBE" p008-fa-meas -- ggml/ | wc -l
echo "== ablate layer size (census2..ablate) =="
git diff --shortstat 54dfcb425 7eca679bb
git diff --shortstat 54dfcb425 7eca679bb -- ggml/
