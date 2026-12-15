#!/bin/bash
# S-05 window orchestrator - packet-002 GPU measurement (single serial stream)
# Order per 10_plan.md D5 (accuracy -> fallback -> session -> vram) with an
# inter-arm accuracy checkpoint (stop condition: accuracy diverges -> halt).
set -u
W=/mnt/nvme/XeLlama.cpp/.packet002/s05-window
cd "$W" || exit 1
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || { echo "setvars failed"; exit 1; }; set -u
export MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
export DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
export OUT=$W/run
export CMP_OUT=$W/run/compare
export BUILD_MODE='JIT (GGML_SYCL_DEVICE_ARCH unset; S-01 blocked -> JIT default per 10_plan.md D3/R3; production AOT/JIT UNCONFIRMED - assumption)'
ts(){ echo "[WIN $(date -u +%FT%TZ)] $*"; }

pgrep -x llama-server >/dev/null && { ts "FATAL: a llama-server is already running - refusing window"; exit 1; }
ts "WINDOW START (llama-server confirmed not running)"

runarm(){ _arm=$1; _bin=$2; _note=$3; _phase=$4
  ts "START arm=$_arm phase=$_phase"
  ARM=$_arm BIN="$_bin" ARM_NOTES="$_note" sh run-topk-mask-v3.sh "$_phase"
  _rc=$?
  ts "END arm=$_arm phase=$_phase rc=$_rc"
  [ $_rc -eq 0 ] || { ts "ABORT: harness failed rc=$_rc arm=$_arm phase=$_phase"; exit 3; }
}

BASE=/mnt/nvme/XeLlama.cpp/.packet002/repo/bbase/bin/llama-server
AFTER=/mnt/nvme/XeLlama.cpp/.packet002/repo/bafter/bin/llama-server
NOTE_BASE='bin=bbase@714a139ec (baseline = campaign-2026-12 tip; built 2026-12-15 S-02, JIT)'
NOTE_AFTER='bin=bafter@9b26302a8 (top-k-mask = cherry-pick fd214da4e; built 2026-12-15 S-02, JIT)'

runarm baseline "$BASE" "$NOTE_BASE" accuracy
runarm after    "$AFTER" "$NOTE_AFTER" accuracy

ts "ACCURACY CHECKPOINT begin (stop condition = both-arms divergence)"
python3 - <<'PY'
import json, sys
def load(p):
    d = {}
    for x in open(p, encoding="utf-8"):
        if x.strip():
            r = json.loads(x)
            d[r["id"]] = r
    return d
b = load("run/baseline/accuracy/requests.jsonl")
a = load("run/after/accuracy/requests.jsonl")
ids = sorted(set(b) | set(a))
bad = []
for i in ids:
    s1 = (b.get(i) or {}).get("content_sha256")
    s2 = (a.get(i) or {}).get("content_sha256")
    ok = s1 is not None and s1 == s2
    print("CHECK id=%s base=%s after=%s %s" % (i, (s1 or "MISSING")[:12], (s2 or "MISSING")[:12], "OK" if ok else "DIVERGE"))
    if not ok:
        bad.append(i)
print("CHECK n_ids=%d diverging=%d" % (len(ids), len(bad)))
sys.exit(1 if bad or len(ids) < 6 else 0)
PY
if [ $? -ne 0 ]; then ts "STOP CONDITION HIT: accuracy diverges - remaining phases NOT run"; exit 2; fi
ts "ACCURACY CHECKPOINT PASS - continuing with mechanism/speed/capacity"

runarm baseline "$BASE" "$NOTE_BASE" fallback
runarm after    "$AFTER" "$NOTE_AFTER" fallback
runarm baseline "$BASE" "$NOTE_BASE" session
runarm after    "$AFTER" "$NOTE_AFTER" session
runarm baseline "$BASE" "$NOTE_BASE" vram
runarm after    "$AFTER" "$NOTE_AFTER" vram

ts "START compare (offline)"
sh run-topk-mask-v3.sh compare
ts "compare rc=$?"

echo "[WIN $(date -u +%FT%TZ)] assert/UR aggregation (all server logs):" > assert_ur.txt
for f in $(find run -name server.log | sort); do
  n=$(grep -c -E "GGML_ASSERT|UR_RESULT_ERROR" "$f" 2>/dev/null || true)
  echo "  $f: $n" >> assert_ur.txt
done
cat assert_ur.txt
ts "WINDOW PHASES DONE"
