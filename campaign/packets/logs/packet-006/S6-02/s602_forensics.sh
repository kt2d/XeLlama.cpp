#!/bin/bash
# S6-02: explain p006census-vs-p006base bin diff (patch touches only ggml-sycl.cpp + p006_census/).
cd /mnt/nvme/XeLlama.cpp/.packet002/repo || exit 1
B=p006base/bin; C=p006census/bin
echo "== extended sha ledger (both bins) =="
for f in llama-server libllama.so.1.1.0 libllama-common.so.1.1.0 libggml.so.0.13.2 libggml-base.so.0.13.2 libggml-sycl.so.1.1.1; do
  a=$(sha256sum "$B/$f" 2>/dev/null | cut -d' ' -f1); b=$(sha256sum "$C/$f" 2>/dev/null | cut -d' ' -f1)
  [ -z "$a" ] && { echo "$f MISSING-BASE"; continue; }
  [ -z "$b" ] && { echo "$f MISSING-CENSUS"; continue; }
  if [ "$a" = "$b" ]; then echo "$f SAME $a"; else echo "$f DIFF base=$a census=$b"; fi
done
echo "== libllama.so forensics: base vs census =="
LB=$B/libllama.so.1.1.0; LC=$C/libllama.so.1.1.0
echo "size: $(stat -c%s "$LB") vs $(stat -c%s "$LC")"
cmp -l "$LB" "$LC" > /tmp/s602_lb_diff.txt 2>/dev/null; echo "differing bytes: $(wc -l < /tmp/s602_lb_diff.txt)"
echo "text size: $(size -A "$LB" | awk '/^\.text/{print $2}') vs $(size -A "$LC" | awk '/^\.text/{print $2}')"
echo "rodata size: $(size -A "$LB" | awk '/^\.rodata/{print $2}') vs $(size -A "$LC" | awk '/^\.rodata/{print $2}')"
nm -D "$LB" | awk '{print $2, $3}' > /tmp/nm_b.txt; nm -D "$LC" | awk '{print $2, $3}' > /tmp/nm_c.txt
echo "dynamic symbol set diff lines: $(diff /tmp/nm_b.txt /tmp/nm_c.txt | grep -c '^[<>]')"
echo "build-id base: $(readelf -n "$LB" | grep -i 'build id')"
echo "build-id census: $(readelf -n "$LC" | grep -i 'build id')"
echo "-- first/last differing byte offsets --"; head -2 /tmp/s602_lb_diff.txt; tail -2 /tmp/s602_lb_diff.txt
echo "-- grep commit/census strings in libllama (expect 0) --"
strings "$LC" | grep -c bba7cbd4e; strings "$LC" | grep -c GGML_SYCL_GRAPH_CENSUS
echo "-- build-info style strings near version stamp in libllama-common (census) --"
strings "$C/libllama-common.so.1.1.0" | grep -E "1\.1\.0-dev|bba7cbd4e" | head -4
