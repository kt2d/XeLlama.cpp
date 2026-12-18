#!/bin/bash
# S7-02 Phase 0 (Arc): pre-window guards + identities. STRICTLY READ-ONLY (no GPU compute, no git writes).
# FIX-LOG: v1 had pg=$(pgrep -c || echo 0) double-output bug (pgrep -c prints 0 AND exits 1);
# now uses the S6-04 proven form pcount=$(pgrep ... || true); pcount=${pcount:-0}.
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; rc=$?; set -u
[ $rc -eq 0 ] || { echo "FATAL setvars"; exit 1; }
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
BIN=$R/p007census2/bin/llama-server
LIB_SHA_EXPECT=cecd3ee728f849fde3fc20bfb375f4c608cff6256dd9a3afcf18bf1457ed57ef
ASK_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
L0=$P002/p004-run/run/tools/l0_vram.py
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
fail=0

say "=== guards (production protection, read-only) ==="
svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
echo "svc_is_active=$svc"
[ "$svc" = active ] && { echo "GUARD-FAIL: llama-server.service ACTIVE"; fail=1; }
pg=$(pgrep -xc llama-server 2>/dev/null || true); pg=${pg:-0}
echo "pgrep_llama_server=$pg"
[ "$pg" != 0 ] && { echo "GUARD-FAIL: llama-server process exists"; fail=1; }
fus=$(fuser /dev/dri/* 2>/dev/null || true)
echo "fuser_devdri=[$fus]"
[ -n "$fus" ] && { echo "GUARD-FAIL: /dev/dri consumer"; fail=1; }
l0=$(python3 "$L0" 2>/dev/null | tail -1)
echo "L0=$l0"
case "$l0" in
  OK\ used=*) used=${l0#*used=}; used=${used%% *}
    [ "$used" -le 1073741824 ] || { echo "GUARD-FAIL: GPU used=$used > 1 GiB"; fail=1; } ;;
  *) echo "GUARD-FAIL: L0 sampler"; fail=1 ;;
esac

say "=== modules (level_zero :gpu count + lspci BDF) ==="
sycl-ls 2>/dev/null | grep -i level_zero | grep -i ':gpu'
n=$(sycl-ls 2>/dev/null | grep -i level_zero | grep -ci ':gpu' || true)
echo "lz_gpu_count=$n"
[ "$n" = 2 ] || { echo "GUARD-FAIL: :gpu count != 2"; fail=1; }
lspci -nn 2>/dev/null | grep -iE 'vga|display'

say "=== bin identity (p007census2: --version + libllama.so sha) ==="
(cd /home/opencode && "$BIN" --version 2>&1 | grep -E 'version|branch')
got=$(sha256sum "$R/p007census2/bin/libllama.so" | cut -d' ' -f1)
echo "libllama_sha=$got expect=$LIB_SHA_EXPECT"
[ "$got" = "$LIB_SHA_EXPECT" ] || { echo "GUARD-FAIL: libllama.so drift"; fail=1; }
sha256sum "$R/p007census2/bin/libggml-sycl.so" 2>/dev/null
echo "server_sha=$(sha256sum "$BIN" | cut -d' ' -f1)"

say "=== nest clone git state (no writes) ==="
echo "branch=$(git -C "$R" branch --show-current)"
echo "HEAD=$(git -C "$R" rev-parse HEAD)"
echo "tracked_dirty_lines=$(git -C "$R" status --porcelain --untracked-files=no | wc -l)"
for b in p006-gdn-fuse p006-probe p007-census2; do echo "branch_$b=$(git -C "$R" rev-parse "$b" 2>/dev/null || echo missing)"; done

say "=== fixtures + ask.py (expectations from S7-01/S6-04 bundles) ==="
for f in "$P002/p005-run/s510/fixtures/greedy-a.txt" "$P002/p006-run/s604/fixtures/s604-40k.txt" "$P002/p007-run/fixtures/s701-108k.txt"; do
  echo "fixture $f"
  sha256sum "$f" 2>/dev/null || { echo "GUARD-FAIL: fixture missing $f"; fail=1; }
done
echo "  expect greedy-a    = 57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626"
echo "  expect s604-40k    = 136579bd7f13aca84fe12cd85677574a1f513f3d86c8365ec0519cb6f3e038fd"
echo "  expect s701-108k   = a2324a90c3bbe5f2d11284405e222fe6fe2f386d3ca71216bc94c3ae72ebcd02"
echo "ask.py present at p006-run/s604/tools:"
sha256sum "$P002/p006-run/s604/tools/ask.py" 2>/dev/null
echo "  expect ask.py      = $ASK_EXPECT"
[ "$(sha256sum "$P002/p006-run/s604/tools/ask.py" 2>/dev/null | cut -d' ' -f1)" = "$ASK_EXPECT" ] || { echo "GUARD-FAIL: ask.py drift"; fail=1; }

say "=== ports / disk / census dirs ==="
ss -ltn 2>/dev/null | grep -E ':18099|:18088' || echo "ports 18099/18088 free"
df -h /mnt/nvme | tail -1
mkdir -p "$P002/p007-run/s702"/{census,runs,tools,logs} && echo "s702 dirs ready"
ls "$P002/p007-run/s702/census" | wc -l | sed 's/^/census_dir_files_before=/'

say "=== PHASE 0 VERDICT fail=$fail ==="
exit $fail
