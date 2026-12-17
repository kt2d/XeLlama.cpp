#!/bin/bash
# S5-04 Phase A2b: resume from mid-cherry-pick (esimd.hpp + ggml-sycl.cpp resolved & staged);
# set repo-local committer identity (same owner identity as the campaign repo uses), continue,
# then post-checks + sg8 retirement commit.
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s504
TIP=d957b22e294f6140149890eea6c86565682c41bb
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
[ -f .git/CHERRY_PICK_HEAD ] || { say "FATAL: no cherry-pick in progress"; exit 44; }
un=$(git diff --name-only --diff-filter=U)
[ -z "$un" ] || { say "FATAL: still unmerged: $un"; exit 44; }
[ "$(git rev-parse HEAD)" = "$TIP" ] || { say "FATAL: HEAD moved"; exit 44; }
git config user.name tgym
git config user.email kt.itsmybusiness@gmail.com
say "identity set repo-local: $(git config user.name) <$(git config user.email)>"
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
  echo "--- conflict markers anywhere in tree (expect 0) ---"
  grep -rn '^<<<<<<<\|^>>>>>>>' ggml/src/ggml-sycl/ || echo "0 hits"
  echo "--- F-11(a) fattn added lines (expect 0) ---"
  git diff d957b22e2..HEAD | grep -E '^\+.*fattn' || echo "0 hits"
  echo "--- 4 new-file byte identity vs upstream (xmx-compat.hpp; empty diff = identical) ---"
  git diff refs/research/p005-32728..HEAD -- ggml/src/ggml-sycl/xmx-compat.hpp
  sha256sum ggml/src/ggml-sycl/xmx-compat.hpp
  git show refs/research/p005-32728:ggml/src/ggml-sycl/xmx-compat.hpp | sha256sum
  echo "--- LOCAL-ONLY 5 extern survival in common.hpp ---"
  grep -n 'extern.*g_ggml_sycl_\(fa_dpas_sg8\|dpas_gemm\|xmx_sg8\|xmx_sg8_grf\|fa_sg8_probe\)\b' ggml/src/ggml-sycl/common.hpp
} 2>&1 | tee "$S/postpick_checks.txt"

say "=== 6. sg8 retirement commit (design-memo 1(b): pure deletion) ==="
python3 - <<'PY'
def read(p): return open(p).read().splitlines(keepends=True)
p = "ggml/src/ggml-sycl/mmvq.cpp"
L = read(p)
s = [i for i,l in enumerate(L) if l.startswith("bool ggml_sycl_mul_mat_vec_q_sg8(int device")]
assert len(s)==1, s; s=s[0]
e = [i for i in range(s,len(L)) if L[i]=="}\n" and L[i-1].startswith("#endif // GGML_SYCL_MMVQ_HAS_XMX")]
assert len(e)>=1; e=e[0]
assert L[s-1]=="\n"
del L[s-1:e+1]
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
[ $pe -eq 0 ] || { say "FATAL retirement edit"; exit 49; }
git add ggml/src/ggml-sycl/mmvq.cpp ggml/src/ggml-sycl/mmvq.hpp
{
  echo "--- numstat (expect 0 insertions both files) ---"
  git diff --cached --numstat
  echo "--- residual references (expect 0) ---"
  grep -rn 'ggml_sycl_mul_mat_vec_q_sg8' ggml/src/ || echo "0 hits in ggml/src"
  echo "--- sg8 string counts in edited files (informational) ---"
  grep -c sg8 ggml/src/ggml-sycl/mmvq.cpp ggml/src/ggml-sycl/mmvq.hpp || true
  echo "--- common.hpp sg8 knobs KEPT (design-memo 1(c)) ---"
  grep -c 'xmx_sg8' ggml/src/ggml-sycl/common.hpp
} 2>&1 | tee "$S/sg8_retirement_checks.txt"
INS=$(git diff --cached --numstat | awk '{s+=$1} END {print s+0}')
[ "$INS" = "0" ] || { say "FATAL: added lines in retirement ($INS)"; git reset -q; exit 50; }
git commit -q -m "sycl: retire the local sg8 mmvq launcher (packet-005 S5-04)

Per the design memo single conclusion (upstream xmx-compat), the local
GGML_SYCL_XMX_SG8 mmvq launcher (definition, call site, declaration) is
removed; the upstream arch layer (xehpg) and the per-device combo gate
carry the Xe-HPG 8-wide intent. The GGML_SYCL_XMX_SG8 env knob and the
LOCAL-ONLY externs in common.hpp stay as dead knobs (no-op from here on).
Pure deletion: zero added lines."
say "RETIREMENT COMMIT: $(git rev-parse HEAD)"
git log --oneline -3
git diff d957b22e2..HEAD --stat | tail -3
say "=== save applied diffs ==="
git diff d957b22e2..HEAD > "$S/applied_full.diff"; wc -l "$S/applied_full.diff"
git diff d957b22e2..HEAD -- ggml/src/ggml-sycl/ggml-sycl.cpp > "$S/applied_ggml-sycl.cpp.diff"
git diff HEAD~1..HEAD > "$S/applied_sg8_removal.diff"; wc -l "$S/applied_sg8_removal.diff"
say "=== PHASE A2 DONE (cherry-pick $CP + retirement $(git rev-parse HEAD)) ==="
