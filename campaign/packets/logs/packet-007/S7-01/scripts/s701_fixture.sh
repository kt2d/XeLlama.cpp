#!/bin/bash
# S7-01 fixture (Arc): generate the 108k-class fixture + measure token counts with the
# production tokenizer. NO GPU: tokenizer load only (guards re-checked at the end).
# Run as: bash s701_fixture.sh   (login shell is dash -> scp this file and run with bash)
set -u
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1; set -u  # libsvml et al for llama-tokenize
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s701
FIX=$P002/p007-run/fixtures
FIX40=$P002/p006-run/s604/fixtures/s604-40k.txt
MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
mkdir -p "$S" "$FIX"

say "guards before: svc=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"

# --- token counter: the production llama-tokenize tool (built in bin/, EXAMPLES flags aside it
#     ships in these arms; proper link chain; same tokenizer as the server) ---
TOKBIN=""
for c in "$R/p006census/bin/llama-tokenize" "$R/p007census2/bin/llama-tokenize"; do
  [ -x "$c" ] && TOKBIN=$c
done
B="$R/p007census2"
[ -n "$TOKBIN" ] || { say "FATAL: no llama-tokenize binary"; exit 41; }
say "token counter: llama-tokenize ($TOKBIN)"
# --show-count prints the total token count (LLAMA_EXAMPLE_TOKENIZE defaults parse_special=ON;
# add_bos follows the model config exactly like the server prefill path, common/arg.cpp:1396)
count_tokens() { LD_LIBRARY_PATH="$B/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$TOKBIN" -m "$MODEL" -f "$1" --show-count 2>/dev/null | grep -oE '[0-9]+' | tail -1; }
say "secondary tool s701_tokcount.cpp is kept in scripts/ for reference only (g++ link against the"
say "SYCL/MKL chain needs icpx; llama-tokenize is authoritative here)"

# --- generate the 108k fixture ---
python3 "$SELF_DIR/s701_gen108k.py" "$FIX/s701-108k.txt" | tee "$S/fixture-108k-gen.txt"
sha256sum "$FIX/s701-108k.txt" "$SELF_DIR/s701_gen108k.py" > "$S/fixture-shas.txt"

# --- measure ---
N108=$(count_tokens "$FIX/s701-108k.txt")
say "tokens(108k fixture) = $N108"
echo "tokens_108k=$N108 counter=llama-tokenize(--show-count)" > "$S/fixture-tokens.txt"
# calibration: retained S6-04 40k fixture, server-measured reference 40,087 prompt_tokens
if [ -f "$FIX40" ]; then
  N40=$(count_tokens "$FIX40")
  say "tokens(40k fixture, calibration) = $N40 (server reference 40087)"
  echo "tokens_40k=$N40 server_ref=40087 counter=llama-tokenize(--show-count)" > "$S/fixture-tokens-calibration.txt"
  sha256sum "$FIX40" >> "$S/fixture-shas.txt"
fi
cat "$S/fixture-tokens.txt" >> "$S/fixture-shas.txt"

# --- acceptance S7-01 item 2: 108k+-2% (both readings) ---
if [ -n "$N108" ] && [ "$N108" -ge 108380 ] && [ "$N108" -le 110160 ]; then
  say "108k+-2% range check (108380..110160): PASS"
else
  say "FATAL: token count out of 108k+-2% range: $N108 (adjust line count in s701_gen108k.py)"
  exit 44
fi

say "guards after: svc=$(systemctl is-active llama-server 2>&1) pgrep=$(pgrep -x llama-server 2>/dev/null | wc -l)"
say "=== FIXTURE DONE ==="
