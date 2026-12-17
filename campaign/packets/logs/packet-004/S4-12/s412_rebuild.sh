#!/bin/bash
# S4-12 p004log rebuild: p004-capacity tip (env non-empty fix on top of 0adf435ae)
# nest clone .packet002/repo ; JIT (owner-confirmed 2026-12-16) ; LLAMA_BUILD_SERVER=ON
# clean rebuild (S4-01 precedent: rm -rf p004log; configure; build -j8). ~240s.
# GPU NOT touched: compile/link + llama-server --version (1x, like S4-01) only.
# Predicate logic-tested via a tiny standalone binary extracted from source (NOT llama-server).
LOGDIR=/mnt/nvme/XeLlama.cpp/.packet002/s412
OUT=$LOGDIR/s412-build-output.txt
exec > "$OUT" 2>&1
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
BUNDLE=$P002/s412/p004-capacity-eb42a7239.bundle
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
say "=== S4-12 rebuild start ==="
say "shared tree HEAD: $(git -C /mnt/nvme/XeLlama.cpp rev-parse HEAD) (read-only; expect 431b7ccf4...)"
say "nest HEAD before: $(cd $R && git rev-parse HEAD)"
say "nest tracked-dirty lines: $(cd $R && git status --porcelain | grep -v '^??' | wc -l)"
say "-- bin sha BEFORE rebuild (expect 47e6b477... for p004log) --"
sha256sum "$R/p004log/bin/llama-server" 2>/dev/null || say "p004log/bin/llama-server missing"
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server"
say "pre service: $(systemctl is-active llama-server) | pgrep llama-server count: $(pgrep -c -f llama-server || true)"
# ROOT CAUSE (S4-01): setvars.sh references unset vars; under set -u bash exits silently. Guard:
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
say "toolchain: $(cmake --version | head -1) | $(icpx --version | head -1)"
unset GGML_SYCL_DEVICE_ARCH
say "JIT (owner-confirmed 2026-12-16): GGML_SYCL_DEVICE_ARCH=[${GGML_SYCL_DEVICE_ARCH-<unset>}]"
cd "$R"
git fetch "$BUNDLE" +p004-capacity:refs/heads/p004-capacity
say "fetched p004-capacity = $(git rev-parse p004-capacity)"
git checkout --detach p004-capacity 2>&1 | tail -2
say "HEAD now: $(git rev-parse HEAD)"
say "diff 0adf435ae..HEAD:"
git diff 0adf435ae HEAD --stat | tail -3
say "-- predicate logic test (extracted verbatim from src/llama-context.cpp; standalone, no GPU, not llama-server) --"
mkdir -p "$LOGDIR/predtest"
sed -n '/static const bool enable/,/}();/p' "$R/src/llama-context.cpp" > "$LOGDIR/predtest/predicate_snippet.txt"
cat "$LOGDIR/predtest/predicate_snippet.txt"
{ echo '#include <cstdio>'; echo '#include <cstdlib>'; echo 'int main(){'; cat "$LOGDIR/predtest/predicate_snippet.txt"; echo 'printf("enable=%d\n",(int)enable); return 0;'; } > "$LOGDIR/predtest/predtest.cpp"
CXX=g++; command -v "$CXX" >/dev/null || CXX=icpx
"$CXX" -std=c++17 -o "$LOGDIR/predtest/predtest" "$LOGDIR/predtest/predtest.cpp" && say "predtest compiled with $CXX"
env -u LLAMA_RESERVE_TENSOR_LOG "$LOGDIR/predtest/predtest" | sed 's/^/predtest unset -> /'
LLAMA_RESERVE_TENSOR_LOG= "$LOGDIR/predtest/predtest" | sed 's/^/predtest empty -> /'
LLAMA_RESERVE_TENSOR_LOG=1 "$LOGDIR/predtest/predtest" | sed 's/^/predtest one  -> /'
say "clean rebuild: rm -rf p004log && configure && build -j8"
rm -rf "$R/p004log"
t0=$(date +%s)
cmake -S . -B p004log -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON > "$R/p004log-configure-s412.log" 2>&1
ce=$?; t1=$(date +%s)
say "configure exit=$ce in $((t1-t0))s"
grep -E "GGML_SYCL_TARGET" "$R/p004log-configure-s412.log" | head -2
say "build -j 8 (expect ~240s; raw log: $R/p004log-build-s412.log) ..."
cmake --build p004log -j 8 > "$R/p004log-build-s412.log" 2>&1
be=$?; t2=$(date +%s)
say "build exit=$be in $((t2-t1))s"
say "build errors: $(grep -c 'error:' "$R/p004log-build-s412.log") | warnings: $(grep -c 'warning:' "$R/p004log-build-s412.log") (S4-01 noise band 15,819-15,828)"
tail -2 "$R/p004log-build-s412.log"
say "-- bin sha AFTER rebuild --"
sha256sum "$R/p004log/bin/llama-server" "$R/p004log/bin/libllama.so" 2>/dev/null
sha256sum "$R/p004log/bin/libggml-sycl.so."* 2>/dev/null
say "llama-server --version (cwd=/home/opencode, outside git tree; GPU untouched):"
(cd /home/opencode && "$R/p004log/bin/llama-server" --version 2>&1 | head -3)
say "grep patch tag in libllama.so: $(strings "$R/p004log/bin/libllama.so" | grep -c LLAMA_RESERVE_TENSOR_LOG)"
say "post: HEAD=$(git rev-parse HEAD) p004-capacity=$(git rev-parse p004-capacity)"
say "post shared tree HEAD: $(git -C /mnt/nvme/XeLlama.cpp rev-parse HEAD)"
say "post bbase/bafter-p003 (expect unchanged):"
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server"
say "post service: $(systemctl is-active llama-server) | pgrep llama-server count: $(pgrep -c -f llama-server || true)"
say "=== ALL DONE ==="
