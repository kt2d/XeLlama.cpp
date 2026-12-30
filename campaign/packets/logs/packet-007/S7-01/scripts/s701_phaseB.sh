#!/bin/bash
# S7-01 Phase B (Arc): build p007census2 (JIT, same cmake flags as p006census -> bin diff is
# patch-derived), bin identity, OFF-by-default structural note, offline classifier coverage
# test (CPU only, links libggml-base). GPU NOT touched: compile/link + llama-server --version
# once (cwd=/home/opencode, precedent). set +u guard around setvars (lesson).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s701
PATCH=${PATCH:?set PATCH to expected p007-census2 sha}
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
cd "$R" || exit 40
say "start: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD)"
[ "$(git branch --show-current)" = "p007-census2" ] || { say "FATAL: wrong branch"; exit 44; }
[ "$(git rev-parse HEAD)" = "$PATCH" ] || { say "FATAL: HEAD != patch"; exit 44; }
[ -e p007census2 ] && { say "FATAL: p007census2 already exists (expect fresh dir)"; exit 45; }
# assets before ledger (existing build dirs must not move)
sha256sum "$R/p006census/bin/"libllama.so.* "$R/p006probe/bin/"libllama.so.* \
          "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" \
          "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" > "$S/assets-before.txt" 2>&1
sha256sum "$P002/p006-run/s604/fixtures/s604-40k.txt" "$P002/p004-run/run-p004-replay.sh" >> "$S/assets-before.txt" 2>&1
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
say "toolchain: $(cmake --version | head -1) | $(icpx --version | head -1)"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true
say "JIT: GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
t0=$(date +%s)
say "configure p007census2 (same flags as p006census) ..."
cmake -S . -B p007census2 -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p007census2-configure.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -E "GGML_SYCL_TARGET|CMAKE_BUILD_TYPE" "$R/p007census2-configure.log" | head -3
[ $ce -eq 0 ] || { say "FATAL configure; log tail:"; tail -20 "$R/p007census2-configure.log"; exit 45; }
say "build -j 8 (precedent full ~242s) ..."
cmake --build p007census2 -j 8 > "$R/p007census2-build.log" 2>&1
be=$?; t2=$(date +%s)
say "BUILD exit=$be in $((t2-t1))s (acceptance: exit 0)"
say "build errors: $(grep -c 'error:' "$R/p007census2-build.log") | warnings total: $(grep -c 'warning:' "$R/p007census2-build.log")"
# instrument-origin warnings: only lines caused by OUR code (p007 symbols/tags). The TU also
# emits pre-existing deprecated-barrier noise identical to the p006census build (noise band).
grep -E "warning:" "$R/p007census2-build.log" | grep -E "p007|TAG_P007|launch_timer|class_of" > "$S/warnings-instrument.txt" 2>&1
say "instrument-origin warnings: $(wc -l < "$S/warnings-instrument.txt") (expect 0)"
[ "$(wc -l < "$S/warnings-instrument.txt")" = "0" ] || { say "FATAL: instrument warnings"; cat "$S/warnings-instrument.txt"; exit 47; }
grep -c "ggml-sycl.cpp:.*warning:" "$R/p007census2-build.log" > "$S/warnings-ggmlsycl-count.txt" || true
say "pre-existing ggml-sycl.cpp TU warning lines: $(cat "$S/warnings-ggmlsycl-count.txt") (noise; compare p006census band ~[15,819-15,828] total)"
tail -2 "$R/p007census2-build.log"
[ $be -eq 0 ] || { say "FATAL build; log tail:"; grep -n "error:" "$R/p007census2-build.log" | head -20; tail -30 "$R/p007census2-build.log"; exit 46; }
say "=== bin identity (standing practice: --version + libllama.so sha256) ==="
(cd /home/opencode && "$R/p007census2/bin/llama-server" --version > "$S/version.txt" 2>&1)
say "version exit=$?"
cat "$S/version.txt"
sha256sum "$R/p007census2/bin/llama-server" "$R/p007census2/bin/"libllama.so* "$R/p007census2/bin/"libggml-sycl.so* > "$S/bin_identity_build.txt" 2>&1
cat "$S/bin_identity_build.txt"
say "=== relation to p006census (measured, no preset identity) ==="
say "expected from source: patch touches only ggml/ + p007_census2/ -> llama/common sources identical;"
say "but build-info embeds git rev-list count (here +1 vs bba7cbd4e) and COMMIT_SHA -> libllama.so WILL differ."
for f in $(cd "$R/p006census/bin" && ls libllama.so.1.* 2>/dev/null | head -1); do
  a=$(sha256sum "$R/p006census/bin/$f" | cut -d' ' -f1)
  b=$(sha256sum "$R/p007census2/bin/$f" | cut -d' ' -f1)
  [ "$a" = "$b" ] && say "$f: identical to p006census" || say "$f: differs p006census=$a p007=$b (expected: build-number/commit-sha embedding)"
done
sha256sum "$R/p006census/bin/"libggml-sycl.so* "$R/p007census2/bin/"libggml-sycl.so* > "$S/ggml-sycl-shas.txt" 2>&1
cat "$S/ggml-sycl-shas.txt"
sha256sum "$R/p007census2-configure.log" "$R/p007census2-build.log" > "$S/buildlog-shas.txt" 2>&1
cat "$S/buildlog-shas.txt"
say "=== offline classifier coverage test (CPU only, no GPU, no server) ==="
[ -x p007census2/ggml/src/libggml-base.so ] || true
bash p007_census2/build_test.sh "$R/p007census2" "$S/coverage.txt"
cve=$?
say "coverage test exit=$cve (expect 0; table = $S/coverage.txt)"
[ $cve -eq 0 ] || { say "FATAL coverage test"; tail -30 "$S/coverage.txt"; exit 48; }
say "=== post-state ==="
sha256sum "$R/p006census/bin/"libllama.so.* "$R/p006probe/bin/"libllama.so.* \
          "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" \
          "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" > "$S/assets-after.txt" 2>&1
sha256sum "$P002/p006-run/s604/fixtures/s604-40k.txt" "$P002/p004-run/run-p004-replay.sh" >> "$S/assets-after.txt" 2>&1
diff "$S/assets-before.txt" "$S/assets-after.txt" && say "assets ledger: unchanged by build" || say "WARN: assets moved during build"
say "service: systemctl=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "nest: branch=$(git branch --show-current) HEAD=$(git rev-parse HEAD) tracked-dirty=$(git status --porcelain --untracked-files=no | wc -l)"
say "=== PHASE B DONE ==="
