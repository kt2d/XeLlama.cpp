#!/bin/bash
# S7-06 Phase 0 (Arc): pre-window guards + identities. STRICTLY READ-ONLY (no git writes; L0 sampler
# only reads device state). Guards failure => do NOT start the window (report owner via Row).
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; rc=$?; set -u
[ $rc -eq 0 ] || { echo "FATAL setvars"; exit 1; }
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
BIN=$R/p007ablate/bin/llama-server
LIB_SHA_EXPECT=922346dfea550a4d20eea6ed733331a377fa1fe68f8712da52f4ad35ab615731
VER_EXPECT='build 12989, commit 7eca679bb'
ASK_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
L0=$P002/p004-run/run/tools/l0_vram.py
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
fail=0

say "=== guards (production protection, read-only; production llama-server must be INACTIVE) ==="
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
    [ "$used" -le 1073741824 ] || { echo "GUARD-FAIL: GPU used=$used > 1 GiB (baseline ~62 MB)"; fail=1; } ;;
  *) echo "GUARD-FAIL: L0 sampler"; fail=1 ;;
esac

say "=== modules (level_zero :gpu count + lspci BDF) ==="
sycl-ls 2>/dev/null | grep -i level_zero | grep -i ':gpu'
n=$(sycl-ls 2>/dev/null | grep -i level_zero | grep -ci ':gpu' || true)
echo "lz_gpu_count=$n"
[ "$n" = 2 ] || { echo "GUARD-FAIL: :gpu count != 2"; fail=1; }
lspci -nn 2>/dev/null | grep -iE 'vga|display'

say "=== bin identity (p007ablate NEVER MERGE instrument: --version + libllama.so sha) ==="
(cd /home/opencode && "$BIN" --version 2>&1 | grep -E 'version|branch')
got=$(sha256sum "$R/p007ablate/bin/libllama.so" | cut -d' ' -f1)
echo "libllama_sha=$got expect=$LIB_SHA_EXPECT"
[ "$got" = "$LIB_SHA_EXPECT" ] || { echo "GUARD-FAIL: libllama.so drift"; fail=1; }
case "$(grep -o "$VER_EXPECT" <<<"$(cd /home/opencode && "$BIN" --version 2>&1)" || true)" in
  "$VER_EXPECT") echo "version_match=yes" ;;
  *) echo "GUARD-FAIL: --version mismatch (expect '$VER_EXPECT')"; fail=1 ;;
esac
sha256sum "$R/p007ablate/bin/libggml-sycl.so" 2>/dev/null
echo "server_sha=$(sha256sum "$BIN" | cut -d' ' -f1)  # informational only; identity = --version + libllama.so"

say "=== nest clone git state (no writes) ==="
echo "branch=$(git -C "$R" branch --show-current)"
echo "HEAD=$(git -C "$R" rev-parse HEAD)"
echo "tracked_dirty_lines=$(git -C "$R" status --porcelain --untracked-files=no | wc -l)"
for b in p007-census2 p007-ablate p006-gdn-fuse; do echo "branch_$b=$(git -C "$R" rev-parse "$b" 2>/dev/null || echo missing)"; done

say "=== fixtures + ask.py ==="
for f in "$P002/p005-run/s510/fixtures/greedy-a.txt" "$P002/p006-run/s604/fixtures/s604-40k.txt"; do
  echo "fixture $f"; sha256sum "$f" 2>/dev/null || { echo "GUARD-FAIL: fixture missing $f"; fail=1; }
done
echo "  expect greedy-a    = 57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626"
echo "  expect s604-40k    = 136579bd7f13aca84fe12cd85677574a1f513f3d86c8365ec0519cb6f3e038fd"
echo "ask.py (copied to s706/tools):"
sha256sum "$P002/p007-run/s706/tools/ask.py" 2>/dev/null
echo "  expect ask.py      = $ASK_EXPECT"
[ "$(sha256sum "$P002/p007-run/s706/tools/ask.py" 2>/dev/null | cut -d' ' -f1)" = "$ASK_EXPECT" ] || { echo "GUARD-FAIL: ask.py missing/drift in s706/tools"; fail=1; }

say "=== ports / disk / s706 dirs ==="
ss -ltn 2>/dev/null | grep -E ':18099' || echo "port 18099 free"
df -h /mnt/nvme | tail -1
mkdir -p "$P002/p007-run/s706"/{census,runs,logs} && echo "s706 dirs ready"
echo "census_dir_files_before=$(ls "$P002/p007-run/s706/census" | wc -l)"
echo "env_check: P007_ABLATE_current_shell=${P007_ABLATE:-<unset correct>}"

say "=== PHASE 0 VERDICT fail=$fail ==="
exit $fail
