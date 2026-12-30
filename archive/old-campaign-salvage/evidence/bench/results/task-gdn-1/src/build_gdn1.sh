#!/bin/bash
# TASK-B-GDN-1 — build act (CPU-ONLY compile; NOT in this Stage-A dispatch; runs
# only after the §5.4 Code Review round PASSES + owner grant + dispatch).
# - Sole sources of measured kernel bytes: the pin clone (read-only) + the
#   byte-identical reviewed copy at $G/src/gated_delta_net.cpp.
# - NO linkage against /mnt/nvme/llama.cpp binaries/libs (§5.4b): everything links
#   from $G/build/ (scratch) — ldd face recorded to prove it.
# - b003 FROZEN untouched; decfa1 untouched; writes under $G only.
# Long-running cmake: run via nohup + bounded polling (host <10 min rule).
set -e
set -o pipefail   # D-rc (record #33 fix): the '} | tee' pipeline must propagate the
                  # block's real rc (tee masked the icpx failure as rc=0 in the 1st run)
G=/mnt/nvme/.task003/gdn1
CLONE=/mnt/nvme/.task003/imp001/clone
SHA_ANCHOR=37231c7f1fd3ec143edd295470ac7ec65c39616446785d7ccbc62ecbc29c6ad5
REC=$G/build/BUILD_RECORD.txt
mkdir -p "$G/build"
{
echo "== build act start $(date -u +%FT%TZ)"
source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1
icpx --version | head -1; cmake --version | head -1

# ---- byte-identity checkpoint (build): pin clone face AND reviewed copy ----
test "$(git -C "$CLONE" rev-parse HEAD)" = ab789a246c1a59fbade35a28100bc2d38ea19188 || { echo PIN_HEAD_MISMATCH; exit 1; }
test "$(git -C "$CLONE" status --porcelain | wc -l)" = 0 || { echo PIN_DIRTY; exit 1; }
test "$(sha256sum "$CLONE/ggml/src/ggml-sycl/gated_delta_net.cpp" | cut -d' ' -f1)" = "$SHA_ANCHOR" || { echo PIN_SHA_CLONE; exit 1; }
test "$(sha256sum "$G/src/gated_delta_net.cpp" | cut -d' ' -f1)" = "$SHA_ANCHOR" || { echo PIN_SHA_COPY; exit 1; }
echo "byte-identity checkpoint PASS (M0 anchor sha == clone == reviewed copy)"

# ---- 1) scratch build of the pin ggml + ggml-sycl (link closure only) ----
# Provides: ggml_sycl_info()/ggml_sycl_get_device() used by the pinned launch,
# plus op-helper symbols referenced by the pin file's (never-called) op-impl.
# BUILD_SHARED: the harness TU also contains the pin non-static entry points
# (byte-identical weak-identical bodies) — shared linkage avoids duplicate-
# definition errors by symbol interposition, an honest no-op face (§5.4 note d).
cmake -S "$CLONE" -B "$G/build/ggml" \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx \
  -DGGML_SYCL=ON -DGGML_LLAMAFILE=OFF -DLLAMA_BUILD_COMMON=OFF \
  -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_SERVER=OFF
cmake --build "$G/build/ggml" --target ggml ggml-sycl -j6
# D-c (record #33 fix): target list extended with 'ggml'. Probe face (1st build
# run): '--target ggml-sycl' produced ONLY bin/{libggml-base,libggml-sycl}; no
# libggml.so anywhere (ggml.dir/ggml-cpu.dir configured, unbuilt), while step 2
# links -l:libggml.so. Building target 'ggml' yields bin/libggml.so (+deps).

# ---- 2) compile the harness (pinned .cpp #included verbatim; src/gdn_micro.cpp) ----
# D-a (record #33 fix): '-I $CLONE/ggml/src' added — pin common.hpp:28 includes
# "ggml-impl.h" (lives in ggml/src); cmake's own flags.make for the pin TU used
# exactly {-I ggml/src/ggml-sycl/.., -I ggml/src/../include} = {ggml/src,
# ggml/include} to build this very pin file into the lib — superset proven sufficient.
cd "$G/src"
rc=0
# D-e (record #33 lineage, fix act 2): mirror the compile DEFINITIONS the pin TU
# actually carried (compile_commands.json entry for gated_delta_net.cpp; full
# observed 14-D set + per-D include/exclude evidence in draft §11). Included (6):
# WARP_SIZE=16 (proven: presets.hpp:19 constexpr chain — 2nd build's error face);
# GRAPH (gated DATA members of ggml_sycl_device_info — harness reads it via
# ggml_sycl_info(); field offsets must match the lib); DNNL=1 (gated members of
# classes in the closure — class-definition identity/ODR); MKL_ILP64 (mkl_types.h
# is in the production include closure per .d face — MKL_INT width selector);
# _GNU_SOURCE/_XOPEN_SOURCE=600 (glibc feature macros — system-header declaration
# parity for the identical include closure). Excluded (8): XMX, SCHED_MAX_COPIES,
# HOST_MEM_FALLBACK, LEVEL_ZERO_API (zero consumer in any reachable header —
# draft §11 grep faces); BACKEND_BUILD/BACKEND_SHARED/SHARED/ggml_sycl_EXPORTS
# (export markers: ggml.h:4-14 dllexport branch is _WIN32-only; Linux expansion
# identical => no face). -isystem $MKLROOT/include mirrors the production face
# (mkl_types.h resolves there); DNNL headers resolve via the icpx driver's own
# search (/opt/intel/oneapi/dnnl/2026.1/include — .d face; no flag needed).
icpx -fsycl -O2 -std=c++17 gdn_micro.cpp \
  -DGGML_SYCL_WARP_SIZE=16 -DGGML_SYCL_DNNL=1 -DGGML_SYCL_GRAPH \
  -DMKL_ILP64 -D_GNU_SOURCE -D_XOPEN_SOURCE=600 \
  -I "$CLONE/ggml/include" -I "$CLONE/ggml/src" -I "$CLONE/ggml/src/ggml-sycl" \
  -isystem "$MKLROOT/include" \
  -L "$G/build/ggml/bin" \
  -Wl,-rpath,"$G/build/ggml/bin" \
  -l:libggml-sycl.so -l:libggml.so -l:libggml-base.so \
  -o "$G/build/gdn_micro" || rc=$?
echo "MICRO_BUILD_RC=$rc"
test "$rc" = 0 || exit "$rc"

# ---- 3) linkage proof + recorded shas ----
ldd "$G/build/gdn_micro" | sed 's/^/ldd=/'
echo "-- sources:"
sha256sum "$G/src/gdn_micro.cpp" "$G/src/gated_delta_net.cpp" | sed 's/^/sha256=/'
echo "-- binaries:"
sha256sum "$G/build/gdn_micro" "$G/build/ggml/bin/libggml.so" \
  "$G/build/ggml/bin/libggml-sycl.so" "$G/tools/sysman_sampler" | sed 's/^/sha256=/'
echo "== build act end $(date -u +%FT%TZ)"
} 2>&1 | tee "$REC"
