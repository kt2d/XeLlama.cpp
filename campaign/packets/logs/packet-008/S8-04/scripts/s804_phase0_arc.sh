#!/bin/bash
# S8-04 Phase 0 (Arc): guards + identities + dirs. READ-ONLY except mkdir/cp of tools (ask.py).
# usage (run via bash): bash s804_phase0_arc.sh [prewindow|postwindow]
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; rc=$?; set -u
[ $rc -eq 0 ] || { echo "FATAL setvars"; exit 1; }
PHASE=${1:-prewindow}
P002=/mnt/nvme/XeLlama.cpp/.packet002
S804DIR=$P002/p008-run/s804
R=$P002/repo
WT=$P002/wt-p008probe
BIN=$WT/p008probe/bin/llama-server
LIB_SHA_EXPECT=f92408eef76f9441b2c1f35439b77856471bd6a69d54bd223193c28ec8910ff1
SYCL_SHA_EXPECT=b36616573959790b3b333c9c4e3a77bab1c091bfe98af2ba33798c2b6174d6cb
SERVER_SHA_EXPECT=6880b78fe8a72c70a77ee961623562b2f96832001b73e5886fa133e38e402260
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

say "=== bin identity (p008-probe: --version + 3 sha256) ==="
(cd /home/opencode && "$BIN" --version 2>&1)
ver=$( (cd /home/opencode && "$BIN" --version 2>&1) | tr '\n' '|')
case "$ver" in *build\ 12989*) : ;; *) echo "GUARD-FAIL: version lacks build 12989"; fail=1 ;; esac
case "$ver" in *9d4a7a986*) : ;; *) echo "GUARD-FAIL: version lacks commit 9d4a7a986"; fail=1 ;; esac
got=$(sha256sum "$WT/p008probe/bin/libllama.so.1.1.0" | cut -d' ' -f1)
echo "libllama_sha=$got expect=$LIB_SHA_EXPECT"
[ "$got" = "$LIB_SHA_EXPECT" ] || { echo "GUARD-FAIL: libllama.so drift"; fail=1; }
got2=$(sha256sum "$WT/p008probe/bin/libggml-sycl.so.1.1.1" | cut -d' ' -f1)
echo "libggml_sycl_sha=$got2 expect=$SYCL_SHA_EXPECT"
[ "$got2" = "$SYCL_SHA_EXPECT" ] || { echo "GUARD-FAIL: libggml-sycl drift"; fail=1; }
got3=$(sha256sum "$BIN" | cut -d' ' -f1)
echo "llama_server_sha=$got3 expect=$SERVER_SHA_EXPECT"
[ "$got3" = "$SERVER_SHA_EXPECT" ] || { echo "GUARD-FAIL: llama-server drift"; fail=1; }

say "=== nest clone git state (no writes) ==="
echo "branch=$(git -C "$R" branch --show-current)"
echo "HEAD=$(git -C "$R" rev-parse HEAD)"
echo "tracked_dirty_lines=$(git -C "$R" status --porcelain --untracked-files=no | wc -l)"
for b in p008-probe p007-census2 p007-ablate; do echo "branch_$b=$(git -C "$R" rev-parse "$b" 2>/dev/null || echo missing)"; done
[ "$(git -C "$R" rev-parse p008-probe 2>/dev/null)" = 9d4a7a986a5dcfbc334a77ac1388774228f931f0 ] || { echo "GUARD-FAIL: p008-probe ref drift"; fail=1; }
[ "$(git -C "$R" rev-parse p007-census2 2>/dev/null)" = 54dfcb425089ee7ff5104aa758c6c2d5db0596d3 ] || { echo "GUARD-FAIL: p007-census2 ref drift"; fail=1; }
echo "worktree_HEAD=$(git -C "$WT" rev-parse HEAD 2>/dev/null)"
echo "worktree_status=$(git -C "$WT" status --porcelain | tr '\n' ';')"

say "=== fixtures (108k is the W2 subject) + ask.py ==="
sha256sum "$P002/p007-run/fixtures/s701-108k.txt" "$P002/p005-run/s510/fixtures/greedy-a.txt"
echo "  expect s701-108k = a2324a90c3bbe5f2d11284405e222fe6fe2f386d3ca71216bc94c3ae72ebcd02 (109,158 tok)"
echo "  expect greedy-a  = 57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626"
[ "$(sha256sum "$P002/p007-run/fixtures/s701-108k.txt" | cut -d' ' -f1)" = a2324a90c3bbe5f2d11284405e222fe6fe2f386d3ca71216bc94c3ae72ebcd02 ] || { echo "GUARD-FAIL: 108k fixture drift"; fail=1; }
[ "$(sha256sum "$P002/p005-run/s510/fixtures/greedy-a.txt" | cut -d' ' -f1)" = 57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626 ] || { echo "GUARD-FAIL: short fixture drift"; fail=1; }
wc -c "$P002/p007-run/fixtures/s701-108k.txt"
sha256sum "$P002/p006-run/s604/tools/ask.py"
echo "  expect ask.py   = $ASK_EXPECT"

say "=== NEO JIT cache snapshot (D1 host-only invariant; expect 398 files / 731680 kB) ==="
find "$HOME/.cache/neo_compiler_cache" -type f 2>/dev/null | wc -l | sed 's/^/jit_files=/'
du -sk "$HOME/.cache/neo_compiler_cache" 2>/dev/null | cut -f1 | sed 's/^/jit_kb=/'

say "=== ports / disk / dirs ==="
ss -ltn 2>/dev/null | grep -E ':18099' || echo "port 18099 free"
df -h /mnt/nvme | tail -1
mkdir -p "$S804DIR"/{census,runs,tools,logs,guards}
if [ ! -f "$S804DIR/tools/ask.py" ]; then
  cp "$P002/p006-run/s604/tools/ask.py" "$S804DIR/tools/ask.py"
  echo "ask.py copied from p006-run/s604/tools"
fi
got4=$(sha256sum "$S804DIR/tools/ask.py" | cut -d' ' -f1)
echo "s804_tools_ask.py=$got4"
[ "$got4" = "$ASK_EXPECT" ] || { echo "GUARD-FAIL: s804 ask.py != donor sha"; fail=1; }
ls "$S804DIR/census" | wc -l | sed 's/^/census_dir_files_='"$PHASE"'=/'

say "=== PHASE 0 ($PHASE) VERDICT fail=$fail ==="
exit $fail
