#!/bin/bash
# S5-10 phase0 — read-only audit on the Arc host (no GPU run started).
# Order: self-path -> setvars (set +u guard) -> guards -> bin identities
#        -> module measurement -> replay harness + assets -> shared trees.
# Never writes anything under /mnt/nvme/XeLlama.cpp (shared tree) except the
# dedicated .packet002/p005-run/s510 working dir (evidence-free scratch).
set -u
SELF=$(readlink -f "$0" 2>/dev/null || true)
SETVARS=${SETVARS:-/opt/intel/oneapi/setvars.sh}
if [ -f "$SETVARS" ]; then set +u; source "$SETVARS" --force >/dev/null 2>&1 || { echo "FATAL setvars"; exit 1; }; set -u; else echo "FATAL setvars missing"; exit 1; fi
echo "[P005A] GGML_SYCL_DEVICE_ARCH before unset = [${GGML_SYCL_DEVICE_ARCH:-UNSET}] (JIT, explicit unset as defense)"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true

P005=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P005/repo
W4=$P005/p004-run
S510=$P005/p005-run/s510
L0TOOL=$W4/run/tools/l0_vram.py
FATAL=0
note(){ echo "[P005A] $*"; }
bad(){ echo "[P005A][BAD] $*"; FATAL=1; }

note "host=$(hostname) date=$(date -u +%FT%TZ) uname=$(uname -r)"

# ---------- guards (production protection; R1) ----------
svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
note "guards: llama-server.service=$svc"
[ "$svc" = active ] && bad "llama-server.service ACTIVE -> no GPU run may start (owner decision)"
pcount=$(pgrep -xc llama-server 2>/dev/null || true); pcount=${pcount:-0}
note "guards: pgrep -xc llama-server = $pcount"
[ "$pcount" != 0 ] && bad "a llama-server process exists"
fus=$(fuser /dev/dri/* 2>/dev/null || true)
note "guards: fuser /dev/dri/* = [${fus:-empty}]"
[ -n "$fus" ] && bad "/dev/dri consumer: $fus"
if [ -f "$L0TOOL" ]; then
  l0=$(python3 "$L0TOOL" 2>/dev/null | tail -1)
  note "guards: L0 = $l0"
  case "$l0" in OK\ used=*)
    used=${l0#*used=}; used=${used%% *}
    [ "$used" -le 1073741824 ] || bad "GPU not idle: used=$used > 1 GiB"
    ;; *) bad "L0 sampler failed: $l0" ;;
  esac
else
  bad "L0 tool missing at $L0TOOL"
fi

# ---------- module measurement (level_zero :gpu count + physical BDF) ----------
note "modules: sycl-ls level_zero :gpu lines (count is the judge; NOT total sycl-ls lines):"
sycl-ls 2>/dev/null | grep -i 'level_zero' | grep -i ':gpu' | sed 's/^/    /'
ngpu=$(sycl-ls 2>/dev/null | grep -i 'level_zero' | grep -ci ':gpu' || true)
note "modules: level_zero :gpu count = $ngpu (expect 2)"
[ "$ngpu" = 2 ] || bad "level_zero :gpu count=$ngpu != 2"
note "modules: lspci physical BDFs:"
lspci -nn 2>/dev/null | grep -iE 'vga|display' | sed 's/^/    /'
lspci -nn 2>/dev/null | grep -qE '^06:00\.0.*DG2' || bad "A770 (06:00.0 DG2) not in lspci"
lspci -nn 2>/dev/null | grep -qE '^10:00\.0' || bad "10:00.0 (B60) not in lspci"

# ---------- bin identities (handoff values; mismatch = stop before any run) ----------
check_bin(){ # dir expect_server_sha expect_libllama_sha expect_build_commit
  local d=$1 es=$2 el=$3 ec=$4 sv ll ls
  sv=$(sha256sum $REPO/$d/bin/llama-server 2>/dev/null | cut -d' ' -f1)
  ll=$(sha256sum $REPO/$d/bin/libllama.so 2>/dev/null | cut -d' ' -f1)
  note "bin $d: --version = [$($REPO/$d/bin/llama-server --version 2>&1 | head -1)]"
  note "bin $d: llama-server=$sv"
  note "bin $d: libllama.so=$ll"
  [ "$sv" = "$es" ] || bad "bin $d llama-server sha mismatch: $sv != $es"
  [ "$ll" = "$el" ] || bad "bin $d libllama.so sha mismatch: $ll != $el"
  note "bin $d: identity MATCH (expect build@commit $ec)"
}
check_bin p005base 0971fd3802711ab1453239a72d0ad4f08df87368b0f3c42aaf299c77aada8c65 \
                  2e06be6a7410b12e43f1ae8440ab5f0b223bfe41f1a3a36dd1d2df69fe8daa13 "12976@d957b22e2"
check_bin p005s1   98e6b9f4371653a7faaa341f3d6cdd733ae61bbd47dffdf3c17f8fdb6681ad80 \
                  398088a0682fe6677d3e8a01586e752af58e5d0e6763e9f7e8364f03caecb037 "12978@d54627ec7"
check_bin p005s2   27670ff0a91916bc1c095f4f7cae6265814ba04863ac8bb35d0fc0f289eee2cd \
                  7d2b269fa327252097566f8ff89f93e6e2089c4b547efa9b7ac4816967674aef "12979@e2a328591"
check_bin p005s3   218cd5b2e4406199eb233b97eff14de2bf50ebb5d3e38e22af664cc00a151f44 \
                  520106fb49155346771b640a4dee75e3a0f17c991f139d372051c31dc1dfff30 "12980@341a3e925"
ls=$S510; note "p005s3 libggml-sycl.so = $(sha256sum $REPO/p005s3/bin/libggml-sycl.so | cut -d' ' -f1)"
sha256sum $REPO/p005s3/bin/libggml-sycl.so | grep -q '^910a43174dc43cf033f386b51a7e3da74291a8fed042276dca5434d26dbf276e' \
  || bad "p005s3 libggml-sycl.so sha mismatch"

# ---------- replay harness + invariant assets ----------
note "replay harness ($W4):"
sha256sum $W4/orch_p004_replay.sh $W4/run-p004-replay.sh 2>/dev/null | sed 's/^/    /'
sha256sum $W4/orch_p004_replay.sh 2>/dev/null | grep -q '^0b5fc4d78b4a5d77c31861b682dab11794f06d89daa6a211f6189f417f8ec594' \
  || bad "orch sha mismatch vs canonical 0b5fc4d7.."
sha256sum $W4/run-p004-replay.sh 2>/dev/null | grep -q '^e7640305d9207feb5ab9756715af7892b29fad497a0819a4bb230866d0baec37' \
  || bad "harness(p004-replay) sha mismatch vs e7640305.."
note "invariant assets:"
sha256sum $REPO/bbase/bin/llama-server 2>/dev/null | grep -q '^3047c467a3999275d4bc00292253338497c40595a9417aa2b235cc94e2ea04ed' \
  && note "bbase llama-server sha MATCH (3047c467..ea04ed)" || bad "bbase sha mismatch/missing"
sha256sum $REPO/bafter-p003/bin/llama-server 2>/dev/null | grep -q '^3321b51ee10c9da74afd7e726f46028e7828d05a59d45465f61f0d21b823122f' \
  && note "bafter-p003 llama-server sha MATCH (3321b51e..)" || bad "bafter sha mismatch/missing"
ls -l /mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf \
      /mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf | sed 's/^/    /'

# ---------- shared trees read-only ----------
note "shared tree HEAD: $(git -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>/dev/null)"
[ "$(git -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>/dev/null)" = 431b7ccf488da084f5689ec07ee78adc39789754 ] \
  || bad "shared tree HEAD != 431b7ccf4.."
note "nest clone p005-xmx tip: $(git -C $REPO rev-parse p005-xmx 2>/dev/null)"
[ "$(git -C $REPO rev-parse p005-xmx 2>/dev/null)" = 341a3e925489ee4b873edfcb99bf9adcd74bda04 ] \
  || bad "p005-xmx tip != 341a3e925.."

# ---------- working dirs ----------
mkdir -p "$S510" || bad "cannot create $S510"
note "s510 working dir: $S510"
ls -l "$S510" 2>/dev/null | sed 's/^/    /'
# accuracy harness copy must match the local sha
[ -f "$S510/run-p005-accuracy.sh" ] && sha256sum "$S510/run-p005-accuracy.sh" | sed 's/^/    /'

note "phase0 verdict: FATAL=$FATAL (0 = all read-only checks passed)"
exit $FATAL
