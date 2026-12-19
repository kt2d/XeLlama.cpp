#!/bin/bash
cd /mnt/nvme/XeLlama.cpp/.packet002/repo || exit 1
B=p006base/bin; C=p006census/bin
echo "== bin dir listings (base) =="; ls $B | sort | head -20
echo "== string diff of libllama.so (base vs census) =="
diff <(strings -a "$B/libllama.so.1.1.0") <(strings -a "$C/libllama.so.1.1.0") | head -40
echo "== string diff line count =="
diff <(strings -a "$B/libllama.so.1.1.0") <(strings -a "$C/libllama.so.1.1.0") | grep -c '^[<>]'
echo "== string diff of libllama-common (base vs census) =="
diff <(strings -a "$B/libllama-common.so.1.1.0") <(strings -a "$C/libllama-common.so.1.1.0") | head -20
