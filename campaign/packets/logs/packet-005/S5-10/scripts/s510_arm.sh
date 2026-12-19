#!/bin/bash
# S5-10 window A accuracy arm driver (A1/A2/A3/A4).
# usage: s510_arm.sh <ARMNAME> <BIN-subdir> <VERB:3|4>
# Every arm: guards (read-only) -> module measurement -> bin sha re-check ->
# accuracy phase of run-p005-accuracy.sh (production shape, env 8 vars) ->
# guards + module measurement -> evidence extraction. Aborts on any guard fail.
set -u
ARM=${1:?usage: s510_arm.sh ARM BINDIR VERB}
BINDIR=${2:?}
VERB=${3:?}
SELF=$(readlink -f "$0" 2>/dev/null || true)
SETVARS=${SETVARS:-/opt/intel/oneapi/setvars.sh}
if [ -f "$SETVARS" ]; then set +u; source "$SETVARS" --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; else echo "FATAL setvars missing"; exit 1; fi
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true   # JIT

P005=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P005/repo
W4=$P005/p004-run
S510=$P005/p005-run/s510
L0TOOL=$W4/run/tools/l0_vram.py
H=$S510/run-p005-accuracy.sh
note(){ echo "[S510-$ARM] $*"; }
bad(){ echo "[S510-$ARM][BAD] $*"; exit 2; }

guards(){ # read-only production protection (R1)
  local svc pcount fus l0 used
  svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
  [ "$svc" = active ] && bad "guards: llama-server.service ACTIVE (run window lost; do not start)"
  pcount=$(pgrep -xc llama-server 2>/dev/null || true); pcount=${pcount:-0}
  [ "$pcount" != 0 ] && bad "guards: llama-server process exists ($pcount)"
  fus=$(fuser /dev/dri/* 2>/dev/null || true)
  [ -n "$fus" ] && bad "guards: /dev/dri consumer: $fus"
  l0=$(python3 "$L0TOOL" 2>/dev/null | tail -1)
  case "$l0" in OK\ used=*)
    used=${l0#*used=}; used=${used%% *}
    [ "$used" -le 1073741824 ] || bad "guards: GPU not idle used=$used > 1 GiB"
    ;; *) bad "guards: L0 sampler failed: $l0" ;;
  esac
  note "guards OK: svc=$svc pgrep=0 fuser=empty L0_used=$used"
}
modules(){ # per-run A770+B60 measurement: level_zero :gpu count + lspci BDF
  local n
  n=$(sycl-ls 2>/dev/null | grep -i level_zero | grep -ci ':gpu' || true)
  note "modules: level_zero :gpu count=$n (expect 2)"
  sycl-ls 2>/dev/null | grep -i level_zero | grep -i ':gpu' | sed 's/^/    /'
  lspci -nn 2>/dev/null | grep -iE 'vga|display' | sed 's/^/    /'
  [ "$n" = 2 ] || bad "modules: level_zero :gpu count=$n != 2"
}

# bin identity + notes per arm (handoff values = bin_identity.txt of S5-01/04/06/08)
case "$BINDIR" in
  p005base) EXP_SERVER=0971fd3802711ab1453239a72d0ad4f08df87368b0f3c42aaf299c77aada8c65
            EXP_LL=2e06be6a7410b12e43f1ae8440ab5f0b223bfe41f1a3a36dd1d2df69fe8daa13
            IDN="build 12976@d957b22e2 (baseline, S5-01)" ;;
  p005s1)   EXP_SERVER=98e6b9f4371653a7faaa341f3d6cdd733ae61bbd47dffdf3c17f8fdb6681ad80
            EXP_LL=398088a0682fe6677d3e8a01586e752af58e5d0e6763e9f7e8364f03caecb037
            IDN="build 12978@d54627ec7 (stage1, S5-04)" ;;
  p005s2)   EXP_SERVER=27670ff0a91916bc1c095f4f7cae6265814ba04863ac8bb35d0fc0f289eee2cd
            EXP_LL=7d2b269fa327252097566f8ff89f93e6e2089c4b547efa9b7ac4816967674aef
            IDN="build 12979@e2a328591 (stage2, S5-06)" ;;
  p005s3)   EXP_SERVER=218cd5b2e4406199eb233b97eff14de2bf50ebb5d3e38e22af664cc00a151f44
            EXP_LL=520106fb49155346771b640a4dee75e3a0f17c991f139d372051c31dc1dfff30
            IDN="build 12980@341a3e925 (stage3, S5-08)" ;;
  *) bad "unknown BINDIR $BINDIR" ;;
esac
got=$(sha256sum "$REPO/$BINDIR/bin/llama-server" | cut -d' ' -f1)
gotll=$(sha256sum "$REPO/$BINDIR/bin/libllama.so" | cut -d' ' -f1)
[ "$got" = "$EXP_SERVER" ] || bad "bin sha drift $BINDIR llama-server: $got != $EXP_SERVER"
[ "$gotll" = "$EXP_LL" ] || bad "bin sha drift $BINDIR libllama.so: $gotll != $EXP_LL"
note "bin re-check MATCH: $BINDIR ($IDN) libllama=$gotll"

# fixture comparability: 6 accuracy fixtures must equal S-05 bundle bytes
if [ -f "$S510/fixtures/needle-early-long.txt" ]; then
  ( cd "$S510/fixtures" && sha256sum -c - <<'EOF'
57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626  greedy-a.txt
818023aa894897e1eb9302ceb7b2a1f7eb1787bf76f2e309b388f7ac68e10ecb  greedy-b.txt
95501be6ca7e9c30bb11c48463e46889d052f61299b5aa8c4c0487c11ac159c7  greedy-c.txt
1ac318359c078788eb4816a3b1f14de893a1fa22cefb6c22b5f44df2cceaff59  needle-early-short.txt
584deed6772efd1ee1e2fa0e7dec6f5ea84d0931b6fe038ce680aebef54bee05  needle-late-long.txt
d17d1d08604d79dcfdd496f1b2feba7e077f2cfe1a758ee2c260d2a4fb9103f7  needle-early-long.txt
EOF
  ) || bad "fixture sha mismatch vs S-05 bundle"
  note "fixtures verified == S-05 bundle bytes"
fi

guards; modules
note "==== $ARM accuracy START (bin=$BINDIR VERB=$VERB, production shape, env8, ub=2048 ctx=262144)"
cd "$HOME" || exit 1   # outside any git tree -> conditions.txt has no stale git= line
ARM="$ARM" BIN="$REPO/$BINDIR/bin/llama-server" OUT="$S510" VERB="$VERB" \
  MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf \
  DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf \
  PORT=18099 CTX=262144 BUILD_MODE='JIT (owner-confirmed 2026-12-16)' \
  ARM_NOTES="bin=$BINDIR@$IDN libllama=$gotll; VERB=$VERB; accuracy phase only" \
  sh "$H" accuracy; rc=$?
note "==== $ARM accuracy END rc=$rc"
guards; modules

D=$S510/$ARM/accuracy
note "requests.jsonl lines: $(grep -c '' $D/requests.jsonl 2>/dev/null || echo MISSING)"
note "--- summary.txt ---"; cat "$D/summary.txt" 2>/dev/null
note "--- assert/UR scan ---"; grep -c -E "GGML_ASSERT|UR_RESULT_ERROR" "$D/server.log" 2>/dev/null || echo 0
note "--- indexer_k evidence (free capture) ---"
grep -c 'indexer_k' "$D/server.log" 2>/dev/null || echo "indexer_k mentions: 0"
grep -m 12 -E 'indexer_k' "$D/server.log" 2>/dev/null | sed 's/^/    /'
note "--- LIGHTNING_INDEXER INFO lines (CR-07-03: expect 0 / 7 / 255 at default env) ---"
grep -E 'GGML_SYCL_LIGHTNING_INDEXER' "$D/server.log" 2>/dev/null | sed 's/^/    /' || echo "none visible"
[ -f "$D/server.log" ] && gzip -kf "$D/server.log"
note "arm done. sha256:"
( cd "$D" && sha256sum requests.jsonl summary.txt conditions.txt 2>/dev/null; sha256sum server.log.gz 2>/dev/null ) | sed 's/^/    /'
exit $rc
