#!/bin/bash
# S7-05 Phase B (Arc): build p007ablate (JIT, same cmake flags as p007census2 -> bin diff is
# patch/build-info-derived), bin identity (--version + libllama.so sha256 standing practice),
# source-relation proof (src/ untouched), offline parser test on the build tree, probe binary
# build. GPU NOT touched: compile/link + llama-server --version once (cwd=/home/opencode,
# precedent). set +u guard around setvars (lesson).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s705
PATCH=${PATCH:?set PATCH to expected p007-ablate sha}
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R" || exit 40
say "start: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD)"
[ "$(git branch --show-current)" = "p007-ablate" ] || { say "FATAL: wrong branch"; exit 44; }
[ "$(git rev-parse HEAD)" = "$PATCH" ] || { say "FATAL: HEAD != patch"; exit 44; }
[ -e p007ablate ] && { say "FATAL: p007ablate already exists (expect fresh dir)"; exit 45; }

# assets before ledger (existing build dirs must not move)
sha256sum "$R/p006census/bin/"libllama.so.* "$R/p006probe/bin/"libllama.so.* \
          "$R/p007census2/bin/"libllama.so.* "$R/bbase/bin/llama-server" \
          "$R/p004log/bin/llama-server" > "$S/assets-before.txt" 2>&1
cat "$S/assets-before.txt"

set +u  # BEFORE sourcing (lesson): setvars.sh references unset vars; sourcing under set -u kills the script
[ -f /opt/intel/oneapi/setvars.sh ] && source /opt/intel/oneapi/setvars.sh --force > /dev/null 2>&1
[ -f /opt/intel/oneapi/setvars.sh ] || echo "WARN: setvars.sh not found"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
say "JIT: GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
t0=$(date +%s)
say "configure p007ablate (same flags as p007census2) ..."
cmake -S . -B p007ablate -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p007ablate-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -E "GGML_SYCL_TARGET|CMAKE_BUILD_TYPE" "$R/p007ablate-configure.log" | head -3
[ $ce -eq 0 ] || { say "FATAL configure; log tail:"; tail -20 "$R/p007ablate-configure.log"; exit 45; }
say "build -j 8 (precedent full ~242s) ..."
cmake --build p007ablate -j 8 > "$R/p007ablate-build.log" 2>&1
be=$?; t2=$(date +%s)
say "BUILD exit=$be in $((t2-t1))s (acceptance: exit 0)"
say "build errors: $(grep -c 'error:' "$R/p007ablate-build.log") | warnings total: $(grep -c 'warning:' "$R/p007ablate-build.log")"
# instrument-origin warnings: lines caused by OUR code (p007 ablate/census symbols). The TU also
# emits pre-existing deprecated-barrier noise identical to the p007census2 build (noise band).
grep -E "warning:" "$R/p007ablate-build.log" | grep -E "p007_ablate|TAG_P007_ABLATE|abl_skip|skip_class|abl_skipped" > "$S/warnings-instrument.txt" 2>&1
say "instrument-origin warnings: $(wc -l < "$S/warnings-instrument.txt") (expect 0)"
[ "$(wc -l < "$S/warnings-instrument.txt")" = "0" ] || { say "FATAL: instrument warnings"; cat "$S/warnings-instrument.txt"; exit 47; }
grep -c "ggml-sycl.cpp:.*warning:" "$R/p007ablate-build.log" > "$S/warnings-ggmlsycl-count.txt" || true
say "pre-existing ggml-sycl.cpp TU warning lines: $(cat "$S/warnings-ggmlsycl-count.txt") (noise; p007census2 band)"
tail -2 "$R/p007ablate-build.log"
[ $be -eq 0 ] || { say "FATAL build; log tail:"; grep -n "error:" "$R/p007ablate-build.log" | head -20; tail -30 "$R/p007ablate-build.log"; exit 46; }

say "=== bin identity (standing practice: --version + libllama.so sha256) ==="
(cd /home/opencode && "$R/p007ablate/bin/llama-server" --version > "$S/version.txt" 2>&1)
say "version exit=$?"
cat "$S/version.txt"
sha256sum "$R/p007ablate/bin/llama-server" "$R/p007ablate/bin/"libllama.so* "$R/p007ablate/bin/"libggml-sycl.so* > "$S/bin_identity_build.txt" 2>&1
cat "$S/bin_identity_build.txt"

say "=== relation to p007census2 (measured, no preset identity) ==="
say "source proof: patch touches only ggml/src/ggml-sycl/ + p007_ablate/ -> src/ identical:"
git diff --stat 54dfcb425089ee7ff5104aa758c6c2d5db0596d3 "$PATCH" -- src/ | wc -l | xargs echo "  src/ diff lines (expect 0):"
for f in $(cd "$R/p007census2/bin" && ls libllama.so.1.* 2>/dev/null | head -1); do
  a=$(sha256sum "$R/p007census2/bin/$f" | cut -d' ' -f1)
  b=$(sha256sum "$R/p007ablate/bin/$f" | cut -d' ' -f1)
  [ "$a" = "$b" ] && say "$f: identical to p007census2" || say "$f: differs census2=$a ablate=$b (expected: build-number/commit-sha embedding in build-info)"
done
sha256sum "$R/p007census2/bin/"libggml-sycl.so* "$R/p007ablate/bin/"libggml-sycl.so* > "$S/ggml-sycl-shas.txt" 2>&1
cat "$S/ggml-sycl-shas.txt"
sha256sum "$R/p007ablate-configure.log" "$R/p007ablate-build.log" > "$S/buildlog-shas.txt" 2>&1
cat "$S/buildlog-shas.txt"

say "=== offline parser/state test on the build tree (CPU only, no GPU, no server) ==="
bash p007_ablate/build_test.sh "$R/p007ablate" "$S/test-ablate-buildtree.txt"
tve=$?
say "test_ablate exit=$tve (expect 0)"
[ $tve -eq 0 ] || { say "FATAL test_ablate"; tail -40 "$S/test-ablate-buildtree.txt"; exit 48; }

say "=== probe binary (dispatch-path probe; execution = phase C, GPU window) ==="
bash p007_ablate/probe/build_probe.sh "$R/p007ablate" "$S/s705_probe"
pe=$?
say "probe build exit=$pe (expect 0)"
[ $pe -eq 0 ] || { say "FATAL probe build"; exit 49; }
sha256sum "$S/s705_probe" > "$S/probe-sha.txt" 2>&1; cat "$S/probe-sha.txt"

say "=== post-state ==="
say "service: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "nest: branch=$(git -C "$R" branch --show-current) HEAD=$(git -C "$R" rev-parse HEAD) tracked-dirty=$(git -C "$R" status --porcelain --untracked-files=no | wc -l)"
say "=== PHASE B DONE ==="
