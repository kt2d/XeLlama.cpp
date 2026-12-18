#!/bin/bash
# S6-04 setup: tools extraction (ask.py from canonical harness, byte-identical donor),
# 40k fixture generation, dirs. No GPU.
set -u
SELF_DIR=$(cd "$(dirname "$0")" && pwd)   # resolve $0 before cd
P002=/mnt/nvme/XeLlama.cpp/.packet002
S604=$P002/p006-run/s604
CANON=$P002/s09-control/run-topk-mask-v3.sh
mkdir -p "$S604/tools" "$S604/fixtures" "$S604/census" "$S604/runs" "$S604/micro"
canon_sha=$(sha256sum "$CANON" | cut -d' ' -f1)
[ "$canon_sha" = b1fea5823ac42571857f7ba26f7f140f16d021953ec98d195890944967f51359 ] || { echo "BAD canonical harness sha: $canon_sha"; exit 1; }
# extract the PY_ASK block verbatim (drop the heredoc open/close lines)
sed -n "/^    cat > \"\$TOOLS\/ask.py\" <<'PY_ASK'\$/,/^PY_ASK\$/p" "$CANON" | sed '1d;$d' > "$S604/tools/ask.py"
[ -s "$S604/tools/ask.py" ] || { echo "ask.py extraction empty"; exit 1; }
python3 -m py_compile "$S604/tools/ask.py" || { echo "ask.py py_compile FAIL"; exit 1; }
echo "ask.py extracted ($(wc -l < "$S604/tools/ask.py") lines) sha256=$(sha256sum "$S604/tools/ask.py" | cut -d' ' -f1)"
python3 "$SELF_DIR/s604_gen40k.py"
# keep a local copy of the fixture generator + record shas
cp -f "$SELF_DIR/s604_gen40k.py" "$S604/tools/"
sha256sum "$S604/fixtures/s604-40k.txt" "$S604/tools/ask.py" "$S604/tools/s604_gen40k.py" > "$S604/tools/setup-shas.txt"
cat "$S604/tools/setup-shas.txt"
echo "SETUP_DONE"
