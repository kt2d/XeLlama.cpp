#!/bin/bash
# S7-07 Phase 0 (Arc): pre/post-window guards + identities. STRICTLY READ-ONLY w.r.t. git and the
# production service (L0 sampler only reads device state); creates its own .packet002 work dirs
# and copies the pinned ask.py from the S7-06 tools dir (sha re-checked). Guards failure =>
# do NOT start the window (report owner via Row).
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; rc=$?; set -u
[ $rc -eq 0 ] || { echo "FATAL setvars"; exit 1; }
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
BIN=$R/p007ablate/bin/llama-server
LIB_SHA_EXPECT=922346dfea550a4d20eea6ed733331a377fa1fe68f8712da52f4ad35ab615731
VER_EXPECT='build 12989, commit 7eca679bb'
ASK_EXPECT=189320e8cc42bb45d4c13071b98f28b365a4dff073813006e5696c0ae379cdec
FIX108_EXPECT=a2324a90c3bbe5f2d11284405e222fe6fe2f386d3ca71216bc94c3ae72ebcd02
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
case "$(cd /home/opencode && "$BIN" --version 2>&1)" in
  *"$VER_EXPECT"*) echo "version_match=yes" ;;
  *) echo "GUARD-FAIL: --version mismatch (expect '$VER_EXPECT')"; fail=1 ;;
esac
sha256sum "$R/p007ablate/bin/libggml-sycl.so" 2>/dev/null
echo "server_sha=$(sha256sum "$BIN" | cut -d' ' -f1)  # informational only; identity = --version + libllama.so"

say "=== nest clone git state (no writes) ==="
echo "branch=$(git -C "$R" branch --show-current)"
echo "HEAD=$(git -C "$R" rev-parse HEAD)"
echo "tracked_dirty_lines=$(git -C "$R" status --porcelain --untracked-files=no | wc -l)"
for b in p007-census2 p007-ablate p006-gdn-fuse; do echo "branch_$b=$(git -C "$R" rev-parse "$b" 2>/dev/null || echo missing)"; done

say "=== fixture 108k + ask.py ==="
sha256sum "$P002/p007-run/fixtures/s701-108k.txt" 2>/dev/null || { echo "GUARD-FAIL: fixture missing"; fail=1; }
echo "  expect s701-108k   = $FIX108_EXPECT"
[ "$(sha256sum "$P002/p007-run/fixtures/s701-108k.txt" 2>/dev/null | cut -d' ' -f1)" = "$FIX108_EXPECT" ] || fail=1
mkdir -p "$P002/p007-run/s707"/{census,runs,logs,tools}
[ -f "$P002/p007-run/s707/tools/ask.py" ] || cp "$P002/p007-run/s706/tools/ask.py" "$P002/p007-run/s707/tools/ask.py"
echo "ask.py (s707/tools, copied from s706):"
sha256sum "$P002/p007-run/s707/tools/ask.py" 2>/dev/null
echo "  expect ask.py      = $ASK_EXPECT"
[ "$(sha256sum "$P002/p007-run/s707/tools/ask.py" 2>/dev/null | cut -d' ' -f1)" = "$ASK_EXPECT" ] || { echo "GUARD-FAIL: ask.py missing/drift in s707/tools"; fail=1; }

say "=== ports / disk / s707 dirs ==="
ss -ltn 2>/dev/null | grep -E ':18099' || echo "port 18099 free"
df -h /mnt/nvme | tail -1
free -k | awk 'NR==2{print "buff_cache_kb="$6}'
echo "census_dir_files_before=$(ls "$P002/p007-run/s707/census" | wc -l)"
echo "env_check: P007_ABLATE_current_shell=${P007_ABLATE:-<unset correct>}"
[ -n "${P007_ABLATE:-}" ] && { echo "GUARD-FAIL: P007_ABLATE set in shell - unset before window"; fail=1; }
echo "neo JIT cache: $(find $HOME/.cache/neo_compiler_cache -type f 2>/dev/null | wc -l) files / $(du -sk $HOME/.cache/neo_compiler_cache 2>/dev/null | cut -f1) kB (S7-03 steady: 398 / 731680)"

say "=== PHASE 0 VERDICT fail=$fail ==="
exit $fail
