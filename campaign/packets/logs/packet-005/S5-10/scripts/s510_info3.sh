#!/bin/bash
# S5-10 CR-07-03 evidence probe — backend-init INFO 3 lines (LIGHTNING_INDEXER
# 0 / TYPES 7 / SHAPES 255) at p005s3 with DEFAULT indexer env.
# Why this probe: the server's log pipeline structurally drops the ggml-init
# INFO block (measured: 0 "Build with Macros" lines in every llama-server log
# of this campaign, incl. -lv 4/5 and --log-debug variants). This probe links
# p005s3's OWN libggml (rpath) and calls the public device enumeration, which
# initializes the backend registry -> dlopens p005s3 libggml-sycl (stage/ dir
# symlinks) -> ggml_check_sycl() runs the exact INFO block with ggml's default
# stderr logger. Device enumeration ONLY: no model,
# no allocation, no kernels (same class of operation as llama-server
# --list-devices). Guards run first.
set -u
P005=/mnt/nvme/XeLlama.cpp/.packet002
REPO=$P005/repo
S510=$P005/p005-run/s510
W4DIR=$P005/p004-run
note(){ echo "[S510-INFO3] $*"; }
bad(){ echo "[S510-INFO3][BAD] $*"; exit 2; }

# guards (read-only, same procedure)
svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
[ "$svc" = active ] && bad "llama-server.service ACTIVE"
pcount=$(pgrep -xc llama-server 2>/dev/null || true); [ "${pcount:-0}" != 0 ] && bad "llama-server process exists"
fus=$(fuser /dev/dri/* 2>/dev/null || true); [ -n "$fus" ] && bad "/dev/dri consumer: $fus"
l0=$(python3 $W4DIR/run/tools/l0_vram.py 2>/dev/null | tail -1)
note "guards: svc=$svc pgrep=${pcount:-0} fuser=${fus:-empty} L0=$l0"
used=$(echo "$l0" | sed -E 's/.*used=([0-9]+).*/\1/'); [ "${used:-999999999999}" -le 1073741824 ] || bad "GPU busy used=$used"

# bin identity re-check (probe links these exact libs)
sha256sum $REPO/p005s3/bin/libggml-sycl.so | grep -q '^910a43174dc43cf033f386b51a7e3da74291a8fed042276dca5434d26dbf276e' || bad "p005s3 libggml-sycl sha drift"
sha256sum $REPO/p005s3/bin/libllama.so  | grep -q '^520106fb49155346771b640a4dee75e3a0f17c991f139d372051c31dc1dfff30' || bad "p005s3 libllama sha drift"
note "p005s3 lib identity MATCH (libggml-sycl 910a4317.. / libllama 520106fb..)"

set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; set -u
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true

mkdir -p "$S510/info3probe" "$S510/info3probe/stage" || exit 1
ln -sf "$REPO"/p005s3/bin/lib*.so "$S510/info3probe/stage/" 2>/dev/null || true
cat > "$S510/info3probe/probe.cpp" <<'CPP'
// minimal trigger for ggml_check_sycl() INFO block: the ggml public device
// enumeration initializes the backend registry, which scans the executable's
// directory (stage/) for libggml-*.so and dlopens the SYCL backend ->
// ggml_check_sycl(). No allocations, no queues, no kernels.
extern "C" unsigned int ggml_backend_dev_count(void);
int main() { return (int)(ggml_backend_dev_count() & 255u) > 0 ? 0 : 1; }
CPP
icpx -O0 "$S510/info3probe/probe.cpp" -o "$S510/info3probe/stage/probe" \
  -L$REPO/p005s3/bin -Wl,-rpath,$REPO/p005s3/bin -lggml || bad "probe compile failed"
note "probe built in stage/ (icpx; stage has symlinks to p005s3 lib*.so)"

# run with the harness-exported production env (same 8 vars as arms),
# indexer env UNSET (= default), GGML_SYCL_DEBUG unset.
note "=== probe stdout+stderr (production env8, LIGHTNING env unset): ==="
env -u GGML_SYCL_DEBUG \
  GGML_SYCL_SPARSE_FA=1 GGML_SYCL_FA_DPAS_SG8=1 GGML_SYCL_SPARSE_FA_PREFILL=32 \
  GGML_SYCL_FA_ONEDNN=0 GGML_SYCL_DPAS_GEMM=0 LLAMA_SERVER_SLOTS_DEBUG=1 \
  LLAMA_DFLASH_DEV=0 ZES_ENABLE_SYSMAN=1 \
  LD_LIBRARY_PATH=$REPO/p005s3/bin:$LD_LIBRARY_PATH \
  "$S510/info3probe/stage/probe" 2>&1 | tee "$S510/info3probe/probe_out.txt" | \
  grep -E "LIGHTNING|Build with Macros|Running with Env" | sed 's/^/    /'
note "=== 3-line verdict: ==="
grep -E "GGML_SYCL_LIGHTNING_INDEXER" "$S510/info3probe/probe_out.txt" | sed 's/^/    /'
n=$(grep -c "GGML_SYCL_LIGHTNING_INDEXER" "$S510/info3probe/probe_out.txt")
[ "$n" = 3 ] && note "INFO 3 lines present (n=3)" || bad "INFO lines n=$n != 3"
grep -q "GGML_SYCL_LIGHTNING_INDEXER: 0"        "$S510/info3probe/probe_out.txt" || bad "INDEXER default != 0"
grep -q "GGML_SYCL_LIGHTNING_INDEXER_XMX_TYPES: 7"    "$S510/info3probe/probe_out.txt" || bad "TYPES default != 7"
grep -q "GGML_SYCL_LIGHTNING_INDEXER_XMX_SHAPES: 255" "$S510/info3probe/probe_out.txt" || bad "SHAPES default != 255"
note "CR-07-03 positive evidence: INDEXER=0 / TYPES=7 / SHAPES=255 at default env (opt-in default OFF at behavior level)"
exit 0
