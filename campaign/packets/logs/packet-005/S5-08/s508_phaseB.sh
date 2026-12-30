#!/bin/bash
# S5-08 Phase B: FULL build p005s3 (NEW dir; p005base/s1/s2 untouched, no re-configure) on the
# stage3 tip, bin identity (--version + libllama.so sha256, standing practice; the S5-10/S5-11
# handoff value), nm survival with fixed probes (CR-05-01/02) + review 4.4 continuation counters
# (grouped_gemm 6127, XMX-TU 65; if either moves, TU-addition triage first), D9 include-chain
# effect check, graft re-check, asset guards, research-ref cleanup. JIT (GGML_SYCL_DEVICE_ARCH
# unset), LLAMA_BUILD_SERVER=ON, set +u guard. GPU run: none (--version once, cwd=/home/opencode).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s508
TIP3=$(git -C "$R" rev-parse HEAD)   # stage3 tip set by A2
TIP2=e2a32859139e80a43042838fe6f9cc8f7fdb6062
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R"
[ "$(git branch --show-current)" = p005-xmx ] || { say "FATAL: branch"; exit 44; }
[ -z "$(git status --porcelain | grep -v '^??')" ] || { say "FATAL: tracked dirty"; exit 44; }
say "stage3 tip: $TIP3"
say "rev-list HEAD: $(git rev-list --count HEAD) (must be 12980 = 12979 + 1)"
[ "$(git rev-list --count HEAD)" = "12980" ] || { say "FATAL: count wrong (graft?)"; exit 44; }
[ -d p005s3 ] && { say "FATAL: p005s3 exists already"; exit 44; }
say "service before: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
say "JIT: GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}] | $(cmake --version | head -1) | $(icx --version | head -1)"

say "=== 1. configure p005s3 (new dir) ==="
t0=$(date +%s)
cmake -S . -B p005s3 -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p005s3-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -n 'GGML_SYCL_DEVICE_ARCH' "$R/p005s3-configure.log" | head -3
[ $ce -eq 0 ] || { tail -20 "$R/p005s3-configure.log"; exit 45; }

say "=== 2. FULL build ==="
cmake --build p005s3 -j 8 > "$R/p005s3-build.log" 2>&1
be=$?; t2=$(date +%s)
say "BUILD exit=$be in $((t2-t1))s | errors: $(grep -c 'error:' "$R/p005s3-build.log") | warnings: $(grep -c 'warning:' "$R/p005s3-build.log")"
tail -2 "$R/p005s3-build.log"
[ $be -eq 0 ] || { grep -n 'error:' "$R/p005s3-build.log" | head -30; exit 46; }
{
  echo "# warning mix p005s3 (stage2 p005s2 total 15770; esimd.hpp 710 stable; xmx-compat 0)"
  echo "total: $(grep -c 'warning:' "$R/p005s3-build.log")"
  echo "esimd.hpp: $(grep 'warning:' "$R/p005s3-build.log" | grep -c esimd.hpp || true)"
  echo "xmx-compat.hpp: $(grep 'warning:' "$R/p005s3-build.log" | grep -c xmx-compat.hpp || true)"
  echo "xmx.hpp: $(grep 'warning:' "$R/p005s3-build.log" | grep -c 'xmx\.hpp' || true)"
  echo "lightning-indexer.cpp: $(grep 'warning:' "$R/p005s3-build.log" | grep -c lightning-indexer.cpp || true)"
  echo "fused-gemm.cpp: $(grep 'warning:' "$R/p005s3-build.log" | grep -c 'fused-gemm\.cpp' || true)"
  echo "layout.hpp: $(grep 'warning:' "$R/p005s3-build.log" | grep -c layout.hpp || true)"
  echo "AOT-SG grep in build log (expect 0, design-memo 4.4): $(grep -c 'GGML_SYCL_XMX_AOT_SG' "$R/p005s3-build.log")"
} 2>&1 | tee "$S/warning_mix.txt"
sha256sum "$R/p005s3-configure.log" "$R/p005s3-build.log" | tee "$S/build_log_shas.txt"

say "=== 3. bin identity (handoff value for S5-10/S5-11 腕表) ==="
{
  echo "# S5-08 bin identity (condition header for S5-10/S5-11 handoff; 腕表正本 = design-memo 7)"
  echo "branch p005-xmx stage3 tip: $TIP3 (parent $TIP2; cherry-pick -x d6affb538 = #31313)"
  echo "build dir: $R/p005s3 (NEW; JIT; LLAMA_BUILD_SERVER=ON; oneAPI 2026.2)"
  echo "built: $(ts)"
} > "$S/bin_identity.txt"
(cd /home/opencode && "$R/p005s3/bin/llama-server" --version >> "$S/bin_identity.txt" 2>&1)
sha256sum "$R/p005s3/bin/llama-server" "$R/p005s3/bin/"libllama.so* "$R/p005s3/bin/"libggml-sycl.so* >> "$S/bin_identity.txt" 2>&1
cat "$S/bin_identity.txt"

say "=== 4. nm record: continuation counters (review 4.4) + #31313 presence ==="
SY=p005s3/bin/libggml-sycl.so
{
  echo "# stage3 tip $TIP3 | p005s3/bin/libggml-sycl.so"
  echo "## CR-05-01 fixed survival probe mul_mat_vec_q_xmx (stage1=stage2=6, expect 6):"
  nm -C $SY | grep -c mul_mat_vec_q_xmx || true
  echo "## sg8 launcher must stay GONE (expect 0):"
  nm -C $SY | grep -c mul_mat_vec_q_sg8 || true
  echo "## mmvq op survival (expect >=1):"
  nm -C $SY | grep -c 'ggml_sycl_op_mul_mat_vec_q(' || true
  echo "## fattn sg8 symbols survival (F-11(b), stage1=stage2=48, expect 48):"
  nm -C $SY | grep -i fattn | grep -ci sg8 || true
  echo "## grouped_gemm continuation counter (review 4.4: stage2 baseline 6127; 31313 relocates the"
  echo "##   combo machinery into xmx.hpp but adds NO .cpp - if moved, TU-addition triage below):"
  echo "stage3:    $(nm -C $SY | grep -c grouped_gemm || true)"
  echo "stage2:    $(nm -C p005s2/bin/libggml-sycl.so | grep -c grouped_gemm || true)"
  echo "baseline:  $(nm -C p005base/bin/libggml-sycl.so | grep -c grouped_gemm || true)"
  echo "## CR-05-02 TU probe: compile_commands.json -DGGML_SYCL_SUPPORT_XMX count (stage2=65;"
  echo "##   31313 adds xmx.hpp HEADER ONLY -> expect 65; if >65 then TU additions explain nm movement):"
  grep -o 'GGML_SYCL_SUPPORT_XMX' p005s3/compile_commands.json | wc -l
  echo "## dmmv esimd reorder instantiation (continuity, stage2=982):"
  nm -C $SY | grep -c reorder_q || true
  echo "## #31313 presence: lightning_indexer op + new kernels (stage2 -> stage3):"
  echo "  op:        $(nm -C $SY | grep -c 'ggml_sycl_op_lightning_indexer(' || true)"
  echo "  f32 base:  $(nm -C $SY | grep -c lightning_indexer_f32 || true) | stage2: $(nm -C p005s2/bin/libggml-sycl.so | grep -c lightning_indexer_f32 || true)"
  echo "  fast/vec:  $(nm -C $SY | grep -cE 'lightning_indexer_fast|li_vec|li_dequant' || true) | stage2: $(nm -C p005s2/bin/libggml-sycl.so | grep -cE 'lightning_indexer_fast|li_vec|li_dequant' || true)"
  echo "## xmx.hpp registry relocation visible in symbols (combo visitors/picker; expect >0 both):"
  nm -C $SY | grep -cE 'xmx_visit_combo|xmx_pick_combo|xmx_device_combos' || true
  echo "## nm -C | grep -ci xmx: stage3 / stage2 / stage1 / baseline (informational band):"
  nm -C $SY | grep -ci xmx || true
  nm -C p005s2/bin/libggml-sycl.so | grep -ci xmx || true
  nm -C p005s1/bin/libggml-sycl.so | grep -ci xmx || true
  nm -C p005base/bin/libggml-sycl.so | grep -ci xmx || true
  echo "## D9 effect of stage3 includes on the 1-TU 2-width structure (expect xe2 TU still absent):"
  ls ggml/src/ggml-sycl/fused-gemm-esimd-xe2.cpp 2>&1 | grep -q 'No such' && echo "  fused-gemm-esimd-xe2.cpp absent"
  echo "  _ESIMD_NW hits in ggml/src/ggml-sycl/: $(grep -r 'GROUPED_GEMM_ESIMD_NW' ggml/src/ggml-sycl/ | wc -l)"
  echo "  W8 word hits in ggml/src/ggml-sycl/: $(grep -rnw 'W8' ggml/src/ggml-sycl/ | wc -l)"
} 2>&1 | tee "$S/nm_stage3.txt"

say "=== 5. asset guards + cleanup ==="
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p005base/bin/libllama.so" "$R/p005s1/bin/libllama.so" "$R/p005s2/bin/libllama.so" > "$S/assets-after.txt" 2>&1
cat "$S/assets-after.txt"
say "p005s2 libllama.so must equal stage2 handoff 7d2b269fa327252097566f8ff89f93e6e2089c4b547efa9b7ac4816967674aef (untouched)"
say "p005s1 libllama.so must equal stage1 handoff 398088a0682fe6677d3e8a01586e752af58e5d0e6763e9f7e8364f03caecb037 (untouched)"
say "shared tree HEAD after: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "service after: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
git update-ref -d refs/research/p005-31313
say "research ref deleted: $(git show-ref | grep -c refs/research || echo 0) remaining"
say "tags after run: $(git tag | wc -l) (expect 8843 unchanged - --no-tags held; workspace-side b13093 untouched per CR-06-04)"
say "rev-list HEAD after ref cleanup: $(git rev-list --count HEAD) | boundaries on HEAD chain: $(git rev-list --boundary HEAD | grep -c '^-')"
say "=== PHASE B DONE (build exit $be) ==="
