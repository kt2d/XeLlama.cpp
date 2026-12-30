#!/bin/bash
# S7-01 dbg2: which ggml_type makes ggml_new_tensor_2d SIGFPE in this fork (side investigation
# for the coverage-test crash). Prints one line per type; the last printed line names the type.
set -u
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; set -u
R=/mnt/nvme/XeLlama.cpp/.packet002/repo
D=/mnt/nvme/XeLlama.cpp/.packet002/s701
gcc -std=c11 -c "$D/dbg/typeprobe.c" -I "$R/ggml/include" -o "$D/dbg/typeprobe.o" || exit 1
g++ -std=c++17 "$D/dbg/typeprobe.o" -L "$R/p007census2/bin" -l:libggml-base.so -o "$D/dbg/tp" || exit 1
export LD_LIBRARY_PATH="$R/p007census2/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
script -qec "$D/dbg/tp" "$D/dbg/tp.out" > /dev/null 2>&1
echo "rc=$?"; tail -6 "$D/dbg/tp.out"
