#!/bin/bash
# S5-04 Phase A2: scripted cherry-pick resolution (esimd.hpp = upstream wholesale per design-memo 1;
# ggml-sycl.cpp include hunk = deletion-side: pool.hpp/cross_entropy_loss.hpp NOT revived, xmx-compat.hpp
# moved next to surviving includes), then the sg8 retirement commit (design-memo 1(b), zero added lines).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s504
SHA=e07f2c6cb5a89f7a6439f39656fc24d2ad80455e
TIP=d957b22e294f6140149890eea6c86565682c41bb
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
[ "$(git rev-parse HEAD)" = "$TIP" ] && [ "$(git branch --show-current)" = p005-xmx ] || { say "FATAL: not on p005-xmx@$TIP"; exit 44; }
[ -z "$(git status --porcelain | grep -v '^??')" ] || { say "FATAL: tracked dirty"; exit 44; }
[ -f .git/CHERRY_PICK_HEAD ] && { say "FATAL: cherry-pick already in progress"; exit 44; }

say "=== 1. cherry-pick -x (conflicts as captured in Phase A) ==="
git cherry-pick -x "$SHA" > "$S/cherry_pick_apply.txt" 2>&1
ce=$?
say "cherry-pick exit=$ce (1 = conflicts, expected UU esimd.hpp + ggml-sycl.cpp)"
git diff --name-only --diff-filter=U | tee "$S/unmerged_files_apply.txt"

say "=== 2. resolve esimd.hpp: adopt upstream wholesale (design-memo 1 / 8 stage1 row) ==="
git checkout --theirs -- ggml/src/ggml-sycl/esimd.hpp
git add ggml/src/ggml-sycl/esimd.hpp
# byte-identity of resolution vs upstream object
a=$(sha256sum ggml/src/ggml-sycl/esimd.hpp | cut -d' ' -f1)
b=$(git show refs/research/p005-32728:ggml/src/ggml-sycl/esimd.hpp | sha256sum | cut -d' ' -f1)
say "esimd.hpp resolved: local_sha=$a upstream_sha=$b"
[ "$a" = "$b" ] || { say "FATAL: esimd.hpp != upstream wholesale"; exit 46; }

say "=== 3. resolve ggml-sycl.cpp include conflict (deletion-side; xmx-compat next to surviving) ==="
python3 - <<'PY'
import sys
p = "ggml/src/ggml-sycl/ggml-sycl.cpp"
src = open(p).read()
block = ('<<<<<<< HEAD\n'
         '#include "ggml-sycl/top-k-mask.hpp"\n'
         '=======\n'
         '#include "ggml-sycl/pool.hpp"\n'
         '#include "ggml-sycl/xmx-compat.hpp"\n'
         '#include "ggml-sycl/cross_entropy_loss.hpp"\n'
         '>>>>>>> e07f2c6cb (sycl: XMX enablement 1/4 - XMX Compat layer (#32728))\n')
repl  = ('#include "ggml-sycl/xmx-compat.hpp"\n'
         '#include "ggml-sycl/top-k-mask.hpp"\n')
n = src.count(block)
assert n == 1, f"expected exactly 1 conflict block, found {n}"
open(p, "w").write(src.replace(block, repl))
PY
gre=$?
[ $gre -eq 0 ] || { say "FATAL resolve"; exit 47; }
grep -c '<<<<<<<\|>>>>>>>\|^=======$' ggml/src/ggml-sycl/ggml-sycl.cpp | xargs -I{} say "conflict markers left in ggml-sycl.cpp: {} (expect 0)"
grep -c 'pool\.hpp\|cross_entropy_loss\.hpp' ggml/src/ggml-sycl/ggml-sycl.cpp | xargs -I{} say "pool.hpp/cross_entropy_loss.hpp hits (expect 0): {}"
git add ggml/src/ggml-sycl/ggml-sycl.cpp
say "resolved include region:"; sed -n '84,94p' ggml/src/ggml-sycl/ggml-sycl.cpp

say "=== 4. continue cherry-pick ==="
GIT_EDITOR=true git cherry-pick --continue >> "$S/cherry_pick_apply.txt" 2>&1
cc=$?
say "continue exit=$cc"
[ $cc -eq 0 ] || { say "FATAL continue"; tail -20 "$S/cherry_pick_apply.txt"; exit 48; }
CP=$(git rev-parse HEAD)
say "CHERRY-PICK COMMIT: $CP"
git log -1 --format='%H%n%s%n%b' HEAD | tee "$S/cherry_pick_commit_msg.txt"

say "=== 5. post-checks on cherry-pick commit ==="
{
  echo "--- stat d957b22e2..HEAD ---"; git diff --stat d957b22e2..HEAD
  echo "--- deleted-op revival grep on added lines (expect 0 hits) ---"
  git diff d957b22e2..HEAD | grep -E '^\+.*(TIMESTEP_EMBEDDING|RWKV_WKV|GATED_LINEAR_ATTN|POOL_2D|POOL_1D|CROSS_ENTROPY|pool\.hpp|cross_entropy_loss\.hpp)' || echo "0 hits"
  echo "--- F-11(a) fattn added lines (expect 0) ---"
  git diff d957b22e2..HEAD | grep -E '^\+.*fattn' || echo "0 hits"
  echo "--- 4 new-file byte identity vs upstream (xmx-compat.hpp; expect identical + sha) ---"
  git diff refs/research/p005-32728..HEAD -- ggml/src/ggml-sycl/xmx-compat.hpp | head -5
  echo "(empty diff above = byte-identical; other new files in 32728: none)"
  sha256sum ggml/src/ggml-sycl/xmx-compat.hpp
  git show refs/research/p005-32728:ggml/src/ggml-sycl/xmx-compat.hpp | sha256sum
  echo "--- LOCAL-ONLY 5 extern survival in common.hpp ---"
  grep -n 'g_ggml_sycl_fa_dpas_sg8\|g_ggml_sycl_dpas_gemm\|g_ggml_sycl_xmx_sg8\b\|g_ggml_sycl_xmx_sg8_grf\|g_ggml_sycl_fa_sg8_probe' ggml/src/ggml-sycl/common.hpp | grep extern
} 2>&1 | tee "$S/postpick_checks.txt"

say "=== 6. sg8 retirement commit (design-memo 1(b): mmvq launcher deletion, zero added lines) ==="
python3 - <<'PY'
# Pure-deletion edit, three regions, each pattern must match exactly once.
def read(p): return open(p).read().splitlines(keepends=True)

p = "ggml/src/ggml-sycl/mmvq.cpp"
L = read(p)
# D1: launcher definition + preceding blank
s = [i for i,l in enumerate(L) if l.startswith("bool ggml_sycl_mul_mat_vec_q_sg8(int device")]
assert len(s)==1, s; s=s[0]
e = [i for i in range(s,len(L)) if L[i]=="}\n" and L[i-1].startswith("#endif // GGML_SYCL_MMVQ_HAS_XMX")]
assert len(e)>=1; e=e[0]
assert L[s-1]=="\n"
del L[s-1:e+1]
# D2: call site (comment + 4-line if)
s2 = [i for i,l in enumerate(L) if l.strip()=="// sg8 trial for Xe1 devices, after the Xe2 XMX trial declined (arch gate or env)"]
assert len(s2)==1, s2; s2=s2[0]
assert L[s2+1].strip().startswith("if (ggml_sycl_mul_mat_vec_q_sg8(ctx.device")
assert L[s2+4].rstrip()=="}"
del L[s2:s2+5]
open(p,"w").writelines(L)

p = "ggml/src/ggml-sycl/mmvq.hpp"
L = read(p)
s = [i for i,l in enumerate(L) if l.startswith("// sg8 XMX mul_mat_vec for reordered Q4_K weights on Xe1")]
assert len(s)==1, s; s=s[0]
d = [i for i in range(s,s+8) if L[i].startswith("bool ggml_sycl_mul_mat_vec_q_sg8(")]
assert len(d)==1; d=d[0]
t = [i for i in range(d,len(L)) if L[i]=="    dpct::queue_ptr     stream);\n"]
assert len(t)>=1; t=t[0]
assert L[s-1]=="\n"
del L[s-1:t+1]
open(p,"w").writelines(L)
print("edits applied")
PY
pe=$?
[ $pe -eq 0 ] || { say "FATAL retirement edit"; git diff | head -50; exit 49; }
git add ggml/src/ggml-sycl/mmvq.cpp ggml/src/ggml-sycl/mmvq.hpp
{
  echo "--- numstat (expect 0 insertions in both files) ---"
  git diff --cached --numstat
  echo "--- residual references (expect 0) ---"
  grep -rn 'ggml_sycl_mul_mat_vec_q_sg8' ggml/src/ || echo "0 hits tree-wide(ggml/src)"
  grep -c 'sg8' ggml/src/ggml-sycl/mmvq.cpp ggml/src/ggml-sycl/mmvq.hpp
  echo "--- common.hpp sg8 knobs KEPT (design-memo 1(c): dead knob, not retired here) ---"
  grep -c 'xmx_sg8' ggml/src/ggml-sycl/common.hpp
} 2>&1 | tee "$S/sg8_retirement_checks.txt"
INS=$(git diff --cached --numstat | awk '{s+=$1} END {print s+0}')
[ "$INS" = "0" ] || { say "FATAL: retirement commit has added lines ($INS)"; git reset; exit 50; }
git commit -q -m "sycl: retire the local sg8 mmvq launcher (packet-005 S5-04)

Per the design memo single conclusion (upstream xmx-compat), the local
GGML_SYCL_XMX_SG8 mmvq launcher (definition, call site, declaration) is
removed; the upstream arch layer (xehpg) and the per-device combo gate
carry the Xe-HPG 8-wide intent. The GGML_SYCL_XMX_SG8 env knob and the
LOCAL-ONLY externs in common.hpp stay as dead knobs (no-op from here on).
Pure deletion: zero added lines."
git log -1 --format='RETIREMENT COMMIT: %H %s'
git diff d957b22e2..HEAD --stat | tail -3
say "=== save full applied diff ==="
git diff d957b22e2..HEAD > "$S/applied_full.diff"; wc -l "$S/applied_full.diff"
git diff d957b22e2..HEAD -- ggml/src/ggml-sycl/ggml-sycl.cpp > "$S/applied_ggml-sycl.cpp.diff"
git diff HEAD~1..HEAD > "$S/applied_sg8_removal.diff"; wc -l "$S/applied_sg8_removal.diff"
say "=== PHASE A2 DONE (cherry-pick $CP + retirement $(git rev-parse HEAD)) ==="
