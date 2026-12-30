#!/bin/bash
# S5-04 Phase A: fetch #32728 by-sha (depth=2) -> F-10 pre-grep -> cherry-pick -x attempt,
# record raw conflict, abort (resolve happens in A2 with scripted resolution).
# GPU untouched. Shared tree /mnt/nvme/XeLlama.cpp: read-only (git --no-optional-locks).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s504
SHA=e07f2c6cb5a89f7a6439f39656fc24d2ad80455e
TIP=d957b22e294f6140149890eea6c86565682c41bb
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
mkdir -p "$S"
cd "$R"
say "start: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD)"
[ "$(git rev-parse HEAD)" = "$TIP" ] && [ "$(git branch --show-current)" = p005-xmx ] || { say "FATAL: not on p005-xmx@$TIP"; exit 44; }
[ -z "$(git status --porcelain | grep -v '^??')" ] || { say "FATAL: tracked dirty"; exit 44; }

say "=== 1. fetch per-sha depth=2 (design-memo 8 main route) ==="
git fetch --depth=2 https://github.com/ggml-org/llama.cpp "$SHA:refs/research/p005-32728" > "$S/fetch.txt" 2>&1
fe=$?
say "fetch exit=$fe"
[ $fe -eq 0 ] || { say "FATAL fetch"; tail -5 "$S/fetch.txt"; exit 45; }
say "fetched: $(git rev-parse refs/research/p005-32728) parent_type=$(git cat-file -t refs/research/p005-32728^)"

say "=== 2. F-10 pre-grep (before ANY build/cherry-pick) ==="
{
  echo "# esimd.hpp include sites in working tree (mmvq.cpp:10 has space after #, evades plain '#include' grep)"
  grep -rn 'include.*"esimd.hpp"' ggml/src/ggml-sycl/
  echo "# dmmv consumer symbols in UPSTREAM esimd.hpp (expected: WG_SIZE=1, esimd_reorder_q_traits=7)"
  printf 'GGML_SYCL_DMMV_ESIMD_WG_SIZE: %s\n' "$(git show refs/research/p005-32728:ggml/src/ggml-sycl/esimd.hpp | grep -c 'GGML_SYCL_DMMV_ESIMD_WG_SIZE')"
  printf 'esimd_reorder_q_traits: %s\n' "$(git show refs/research/p005-32728:ggml/src/ggml-sycl/esimd.hpp | grep -c 'esimd_reorder_q_traits')"
  echo "# mmvq non-sg8 XMX symbols in UPSTREAM esimd.hpp (expected >=1 each)"
  printf 'xmx_supported: %s\n' "$(git show refs/research/p005-32728:ggml/src/ggml-sycl/esimd.hpp | grep -c 'xmx_supported')"
  printf 'xmx_mul_mat_ncols: %s\n' "$(git show refs/research/p005-32728:ggml/src/ggml-sycl/esimd.hpp | grep -c 'xmx_mul_mat_ncols')"
  echo "# sg8-only alias expected ABSENT upstream (=0; retirement commit needed before build)"
  printf 'xmx_traits_q4_k_sg8: %s\n' "$(git show refs/research/p005-32728:ggml/src/ggml-sycl/esimd.hpp | grep -c 'xmx_traits_q4_k_sg8')"
} | tee "$S/pregrep_f10.txt"

say "=== 3. cherry-pick -x (attempt; conflict expected: esimd.hpp + ggml-sycl.cpp include hunk) ==="
git cherry-pick -x "$SHA" > "$S/cherry_pick_attempt.txt" 2>&1
ce=$?
say "cherry-pick exit=$ce (nonzero = conflict expected)"
{ echo "cherry-pick exit=$ce"; echo "--- output ---"; cat "$S/cherry_pick_attempt.txt"; echo "--- status porcelain ---"; git status --porcelain; } > "$S/conflict_status.txt" 2>&1
say "unmerged files:"; git diff --name-only --diff-filter=U | tee "$S/unmerged_files.txt"
say "=== raw conflict regions (verbatim) ==="
: > "$S/conflict_raw.txt"
for f in $(cat "$S/unmerged_files.txt"); do
  echo "===== FILE: $f =====" >> "$S/conflict_raw.txt"
  grep -n -B4 -A24 '^<<<<<<<' "$f" >> "$S/conflict_raw.txt" 2>&1
done
say "conflict_raw lines: $(wc -l < "$S/conflict_raw.txt")"

say "=== 4. abort to clean state (A2 applies scripted resolution) ==="
git cherry-pick --abort
ae=$?
say "abort exit=$ae; HEAD now $(git rev-parse HEAD) branch=$(git branch --show-current) dirty=$(git status --porcelain | grep -vc '^??')"
say "=== PHASE A DONE ==="
