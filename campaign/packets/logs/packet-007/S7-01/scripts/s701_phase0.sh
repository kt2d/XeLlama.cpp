#!/bin/bash
# S7-01 Phase 0 (Arc): CURRENT-STATE SURVEY — strictly read-only, no GPU compute, no git writes.
# Targets: nest clone state (HEAD/branch/graft detector inputs), shared tree, build assets
# (p006base/p006census/p006probe identities), retained assets, guards, tokenizer availability.
# Run as: bash s701_phase0.sh   (login shell dash -> scp + bash)
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; rc=$?; set -u
[ $rc -eq 0 ] || { echo "FATAL setvars"; exit 1; }
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
L0=$P002/p004-run/run/tools/l0_vram.py
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }

say "=== guards / service (production protection, read-only) ==="
echo "svc_is_active=$(systemctl is-active llama-server.service 2>/dev/null || true)"
echo "pgrep_llama_server=$(pgrep -xc llama-server 2>/dev/null || echo 0)"
echo "fuser_devdri=[$(fuser /dev/dri/* 2>/dev/null || true)]"
[ -f "$L0" ] && echo "l0_tool=present" || echo "l0_tool=MISSING"
echo "L0=$(python3 "$L0" 2>/dev/null | tail -1)"

say "=== module enumeration (level_zero :gpu count + lspci BDF) ==="
sycl-ls 2>/dev/null | grep -i level_zero | grep -i ':gpu'
echo "lz_gpu_count=$(sycl-ls 2>/dev/null | grep -i level_zero | grep -ci ':gpu' || true)"
lspci -nn 2>/dev/null | grep -iE 'vga|display'

say "=== nest clone: git state (no writes) ==="
echo "branch=$(git -C "$R" branch --show-current)"
echo "HEAD=$(git -C "$R" rev-parse HEAD)"
echo "tracked_dirty_lines=$(git -C "$R" status --porcelain --untracked-files=no | wc -l)"
echo "untracked_top=$(git -C "$R" status --porcelain | grep -c '^??' || true)"
echo "rev_list_count_HEAD=$(git -C "$R" rev-list --count HEAD)"
echo "shallow_file_lines=$(wc -l < "$R/.git/shallow" 2>/dev/null || echo none)"
for b in p006-gdn-fuse p006-probe p007-census2 campaign-2026-12; do
  echo "branch_$b=$(git -C "$R" rev-parse "$b" 2>/dev/null || echo missing)"
done
git -C "$R" log --oneline -3

say "=== shared tree (read-only, expected untouched) ==="
echo "shared_HEAD=$(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
echo "shared_branch=$(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp branch --show-current 2>&1)"

say "=== build asset identities (standing practice: --version + libllama.so sha) ==="
for d in p006base p006census p006probe; do
  echo "-- $d --"
  if [ -x "$R/$d/bin/llama-server" ]; then
    (cd /home/opencode && "$R/$d/bin/llama-server" --version 2>/dev/null | grep -E 'version|branch' | head -2)
    sha256sum "$R/$d/bin/libllama.so."* 2>/dev/null
  else
    echo "MISSING bin/llama-server"
  fi
done

say "=== retained assets (ledger: existence + key shas, no --version spam) ==="
for d in bbase bafter bafter-p003 p004log p005base p005s1 p005s2 p005s3; do
  f="$R/$d/bin/llama-server"
  [ -e "$f" ] && echo "$d: present $(sha256sum "$f" | cut -c1-16)..." || echo "$d: absent"
done
ls -d "$R"/p00*/ "$R"/b*/ 2>/dev/null
ls "$P002/p004-run/" "$P002/p005-run/" "$P002/p006-run/" 2>/dev/null | head -20
echo "s604_fixture: $(sha256sum "$P002/p006-run/s604/fixtures/s604-40k.txt" 2>/dev/null || echo MISSING)"
echo "replay_runner: $(sha256sum "$P002/p004-run/run-p004-replay.sh" 2>/dev/null | cut -c1-16)..."

say "=== models / disk / ports / tokenizer availability ==="
ls -la /mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf \
       /mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf 2>/dev/null
ls "$R/p006census/bin/" 2>/dev/null | grep -i tokenize || echo "llama-tokenize: not in p006census/bin (expected, EXAMPLES=OFF)"
grep -c 'vocab_only' "$R/include/llama.h" 2>/dev/null | sed 's/^/llama.h_vocab_only_hits=/'
df -h /mnt/nvme | tail -1
ss -ltn 2>/dev/null | grep -E ':18099|:18088' || echo "ports 18099/18088 free"
say "=== PHASE 0 DONE (read-only survey) ==="
