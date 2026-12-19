#!/bin/bash
# S7-01 dbg: reproduce the classifier coverage-test crash (exit 136 under build_test.sh).
set -u
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; set -u
R=/mnt/nvme/XeLlama.cpp/.packet002/repo
D=/mnt/nvme/XeLlama.cpp/.packet002/s701
mkdir -p "$D/dbg"
echo "LD_LIBRARY_PATH present: ${LD_LIBRARY_PATH:+yes}"
g++ -std=c++17 -g -O0 "$R/p007_census2/test_classify.cpp" -I "$R/ggml/include" -I "$R/ggml/src" \
    -L "$R/p007census2/bin" -l:libggml-base.so -o "$D/dbg/tc" 2> "$D/dbg/compile.txt"
ce=$?; echo "compile rc=$ce"; tail -2 "$D/dbg/compile.txt"
[ $ce -eq 0 ] || exit 1
export LD_LIBRARY_PATH="$R/p007census2/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
# pty via script(1): stdout becomes line-buffered so the last line before the
# SIGFPE is visible even when the process dies (file redirection would lose the
# whole 4 KB buffer; that is what made the first diagnosis ambiguous).
script -qec "$D/dbg/tc" "$D/dbg/tty.txt" > /dev/null 2>&1
echo "run rc=$?"
tail -5 "$D/dbg/tty.txt"
