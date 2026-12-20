#!/bin/bash
# [TAG_P009] S9-07 post-window snapshot: guards + instrument 5-sha re-hash + JIT + L0 (Arc, bash).
# LESSON (W2 blemish re-confirmed): run as `bash /abs/path/s907_postwindow.sh` AFTER verifying the
# file exists at this exact path (remote login shell is dash; inline ssh multi-line = empty vars).
set -u
source "$(cd "$(dirname "$0")" && pwd)/s907_lib.sh"
{
echo "== W3 post-window snapshot utc=$(date -u +%FT%TZ) =="
echo "svc=$(systemctl is-active llama-server.service 2>/dev/null)"
p=$(pgrep -xc llama-server 2>/dev/null || true); echo "pgrep_llama_server=${p:-0} fuser=[$(fuser /dev/dri/* 2>/dev/null)]"
echo "instrument 5-sha (window tail):"
for f in llama-server libllama.so.1.1.0 libllama-common.so.1.1.0 libggml.so.1.1.1 libggml-sycl.so.1.1.1; do sha256sum "$BINDIR/$f"; done
echo "L0=$(python3 "$L0TOOL" 2>/dev/null | tail -1)"
echo "jit: files=$(find "$HOME/.cache/neo_compiler_cache" -type f 2>/dev/null | wc -l) kb=$(du -sk "$HOME/.cache/neo_compiler_cache" 2>/dev/null | cut -f1)"
} | tee "$S907DIR/post_window_snapshot.txt"
echo "$(date -u +%FT%TZ) S907 post-window snapshot taken" >> "$S907DIR/timeline.txt"
guards
echo POST_GUARDS_GREEN
