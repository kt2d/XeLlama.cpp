#!/bin/bash
# S5-04 Phase A2c: sg8 retirement commit only (cherry-pick already at e09ad5d12).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s504
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
[ "$(git rev-parse HEAD)" = "e09ad5d126d4aa7d55e4cf37da6569107e32bc28" ] || { say "FATAL: HEAD not at cherry-pick commit"; exit 44; }
[ -z "$(git status --porcelain | grep -v '^??')" ] || { say "FATAL: tracked dirty"; git status --porcelain | grep -v '^??' | head; exit 44; }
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
assert L[s2+4].strip()=="}"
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
say "=== PHASE A2C DONE (cherry-pick $CP + retirement $(git rev-parse HEAD)) ==="
