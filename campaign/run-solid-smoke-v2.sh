#!/bin/sh
# run-solid-smoke-v2.sh - solid-backends base smoke: DFlash production
# shape server + needle checks (campaign premise-sheet v1, pre-baseline)
#
# Checks:
#   1. server loads at full production shape (262144 ctx, tensor split
#      -ts 6,4, KV q8_0/q4_0, DFlash ownhead drafter, n-max 3)
#   2. short generation is sane and the speculative path actually ran
#      ("draft acceptance" line in the server log)
#   3. needle, late position, ~34k total        -> must PASS
#   4. needle, early position, ~4k total        -> must PASS (control)
# v2: v1 needle arms failed by script design - 24 predicted tokens were
# consumed by <think> before the code was emitted, and filler ran
# ~29 tokens/line (long arms were 46,447, not ~34k). v2 disables
# thinking via chat template kwargs and rescales the filler.
#   5. needle, early (<8,192) + total >~28,672  -> known anomaly zone,
#      reported only, NOT a smoke failure
#
# Run from ~/XeLlama.cpp (solid-backends or campaign branch checked out
# and built) with sh. Production llama-server must be STOPPED first
# (VRAM); the script refuses to start while one is running.
#
#   sh ../works/run-solid-smoke-v2.sh
#
# Env overrides: MODEL, DRAFTER, BIN, PORT (default 18099), OUT.
# Expected wall time (estimate): load 1-3 min, short gen <1 min,
# needle prefills (4k + 34k + 34k) 2-4 min. Total ~5-8 min.
# Longest silence: model load / one 34k prefill, ~1-2 min each.

set -u

MODEL=${MODEL:-../llama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf}
DRAFTER=${DRAFTER:-../llama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf}
BIN=${BIN:-../XeLlama.cpp/sycl/bin/llama-server}
PORT=${PORT:-18099}
OUT=${OUT:-solid-smoke-out}

# production env (premise-sheet v1)
export GGML_SYCL_SPARSE_FA=1
export GGML_SYCL_FA_DPAS_SG8=1
export GGML_SYCL_SPARSE_FA_PREFILL=32
export GGML_SYCL_FA_ONEDNN=0
export GGML_SYCL_DPAS_GEMM=0
export LLAMA_SERVER_SLOTS_DEBUG=1

die() { echo "ABORT: $*" >&2; exit 1; }

SRV_PID=""
cleanup() {
    if [ -n "$SRV_PID" ]; then
        kill "$SRV_PID" 2>/dev/null
        wait "$SRV_PID" 2>/dev/null
        SRV_PID=""
    fi
}
trap cleanup EXIT INT TERM

echo "=== preflight ==="
command -v python3 >/dev/null 2>&1 || die "python3 not found"
command -v curl >/dev/null 2>&1 || die "curl not found"
[ -x "$BIN" ] || die "llama-server not executable: $BIN"
[ -f "$MODEL" ] || die "target model not found: $MODEL"
[ -f "$DRAFTER" ] || die "drafter GGUF not found: $DRAFTER"
if pgrep -x llama-server >/dev/null 2>&1; then
    die "a llama-server is already running - stop production first (VRAM)"
fi
if git rev-parse --abbrev-ref HEAD >/dev/null 2>&1; then
    echo "branch: $(git rev-parse --abbrev-ref HEAD) @ $(git rev-parse --short HEAD)"
    case "$(git rev-parse --abbrev-ref HEAD)" in
        solid-backends|campaign-*) ;;
        *) echo "WARNING: not on solid-backends / campaign-* - continuing anyway" ;;
    esac
fi
mkdir -p "$OUT" || die "cannot create $OUT"
echo "MODEL=$MODEL"
echo "DRAFTER=$DRAFTER"
echo "BIN=$BIN PORT=$PORT OUT=$OUT"

# --- fixtures -------------------------------------------------------------
cat > "$OUT/make_fixtures.py" <<'PYEOF'
import os
out = os.environ["OUT"]
CODE = "KX-7391-QZ"
NEEDLE = ("IMPORTANT RECORD: the vault access code is %s. "
          "Remember this code exactly.\n" % CODE)
QUESTION = ("\nQuestion: what is the vault access code stated in the "
            "record above? Answer with the code only.\nAnswer:")

def filler(n_lines, start=0):
    # ~16 tokens/line of varied, numbered text
    return "".join(
        "Entry %05d: the warehouse ledger lists crates, barrels, "
        "and pallets moved between the north and south depots.\n" % i
        for i in range(start, start + n_lines))

# short control: needle early, ~4k total (250 lines)
open(out + "/needle-early-short.txt", "w").write(
    filler(20) + NEEDLE + filler(120, 1000) + QUESTION)
# anomaly zone: needle at ~1k, ~34k total (2125 lines)
open(out + "/needle-early-long.txt", "w").write(
    filler(60) + NEEDLE + filler(1110, 2000) + QUESTION)
# late control: needle near the end, ~34k total
open(out + "/needle-late-long.txt", "w").write(
    filler(1110, 5000) + NEEDLE + filler(60, 9000) + QUESTION)
open(out + "/short.txt", "w").write(
    "The capital of Japan is Tokyo. The capital of France is")
print("fixtures written, code =", CODE)
PYEOF
OUT="$OUT" python3 "$OUT/make_fixtures.py" || die "fixture generation failed"

cat > "$OUT/ask.py" <<'PYEOF'
import json, os, sys, urllib.request
port = os.environ["PORT"]
name, prompt_file, n_predict = sys.argv[1], sys.argv[2], int(sys.argv[3])
prompt = open(prompt_file, encoding="utf-8").read()
if name.startswith("needle"):
    body = json.dumps({
        "messages": [{"role": "user", "content": prompt}],
        "max_tokens": n_predict, "temperature": 0,
        "cache_prompt": False,
        "chat_template_kwargs": {"enable_thinking": False},
    }).encode()
    url = "http://127.0.0.1:%s/v1/chat/completions" % port
else:
    body = json.dumps({
        "prompt": prompt, "n_predict": n_predict, "temperature": 0,
        "cache_prompt": False,
    }).encode()
    url = "http://127.0.0.1:%s/completion" % port
req = urllib.request.Request(url, data=body,
    headers={"Content-Type": "application/json"})
with urllib.request.urlopen(req, timeout=1800) as r:
    resp = json.load(r)
if name.startswith("needle"):
    content = resp["choices"][0]["message"].get("content") or ""
    usage = resp.get("usage", {})
    timings = resp.get("timings", {})
    print("%s: prompt_tokens=%s completion_tokens=%s predicted_tps=%s"
          % (name, usage.get("prompt_tokens"),
             usage.get("completion_tokens"),
             timings.get("predicted_per_second")))
else:
    content = resp.get("content", "")
    timings = resp.get("timings", {})
    print("%s: prompt_n=%s predicted_n=%s predicted_tps=%s"
          % (name, timings.get("prompt_n"), timings.get("predicted_n"),
             timings.get("predicted_per_second")))
print("%s output: %r" % (name, content[:200]))
if name.startswith("needle"):
    ok = "KX-7391-QZ" in content
    print("%s: %s" % (name, "PASS" if ok else "FAIL"))
    sys.exit(0 if ok else 3)
sys.exit(0 if content.strip() else 3)
PYEOF

# --- server ---------------------------------------------------------------
echo ""
echo "=== starting server (production shape) ==="
"$BIN" -m "$MODEL" -md "$DRAFTER" \
    --spec-type draft-dflash --spec-draft-n-max 3 \
    --spec-draft-n-ubatch 256 -devd SYCL0 -ngld 99 \
    -ngl 99 -sm tensor -ts 6,4 \
    -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 \
    -b 4096 -ub 2048 -c 262144 \
    --ctx-checkpoints 4 --checkpoint-min-step 8192 \
    --jinja --host 127.0.0.1 --port "$PORT" \
    > "$OUT/server.log" 2>&1 &
SRV_PID=$!

i=0
while [ $i -lt 360 ]; do
    if curl -s "http://127.0.0.1:$PORT/health" 2>/dev/null | grep -q '"status":"ok"'; then
        break
    fi
    kill -0 "$SRV_PID" 2>/dev/null || { tail -30 "$OUT/server.log"; die "server exited during load"; }
    sleep 2
    i=$((i + 1))
done
[ $i -lt 360 ] || { tail -30 "$OUT/server.log"; die "server not healthy after ~12 min"; }
echo "server healthy"

FAIL=0
run_arm() {
    echo ""
    echo "=== $1 ==="
    PORT="$PORT" python3 "$OUT/ask.py" "$1" "$OUT/$1.txt" "$2"
    rc=$?
    if [ $rc -ne 0 ] && [ "$3" = "must" ]; then FAIL=1; fi
    if [ $rc -ne 0 ] && [ "$3" = "report" ]; then
        echo "($1 failure is the known anomaly zone - reported, not a smoke failure)"
    fi
}

run_arm short 48 must
run_arm needle-early-short 24 must
run_arm needle-late-long 24 must
run_arm needle-early-long 24 report

echo ""
echo "=== DFlash evidence ==="
if grep -i "draft acceptance" "$OUT/server.log" | tail -4; then
    :
else
    echo "NO draft acceptance line - speculative path not evidenced"
    FAIL=1
fi
grep -c -E "GGML_ASSERT|UR_RESULT_ERROR" "$OUT/server.log" | \
    sed 's/^/assert\/UR error lines: /'

echo ""
if [ $FAIL -eq 0 ]; then
    echo "SMOKE PASS (anomaly-zone arm reported above)"
else
    echo "SMOKE FAIL - see $OUT/server.log"
fi
exit $FAIL
