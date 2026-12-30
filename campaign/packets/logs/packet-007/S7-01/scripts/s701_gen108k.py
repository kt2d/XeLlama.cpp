#!/usr/bin/env python3
# s701_gen108k.py -- deterministic 108k-class fixture, canonical v3.1 filler style
# (same family as packet-006 S6-04 s604_gen40k.py: 1335 lines measured 40,087 prompt_tokens
#  server-side => 30.028 tok/line; requests.jsonl k40_verify_on, logs/packet-006/S6-04).
# Geometry (MEASURED 2026-12-18 Arc, llama-tokenize --show-count): 3639 lines measured 112,847
# tokens => ~30.99 tok/line (this filler sentence tokenizes denser than the S6-04 40k filler's
# 30.028 tok/line: 40,087 measured for 1335 lines, reproduced exactly by the same counter).
# 3520 filler lines ~= 3520*30.99 = 109,085 + question/BOS (~30) ~= 109,115: inside BOTH
# 108,000+-2% ([105,840..110,160]) and 108*1024=110,592+-2% ([108,380..112,804]).
import hashlib
import sys

def filler(n_lines, start=0):
    return "".join(
        "Entry %05d: the warehouse ledger lists crates, barrels, "
        "and pallets moved between the north and south depots.\n" % i
        for i in range(start, start + n_lines))

GQ = ("\nQuestion: of all entries listed above, what is moved between "
      "the depots according to entry %05d? Summarize in exactly three "
      "sentences.\nAnswer:")

out = sys.argv[1] if len(sys.argv) > 1 else "/mnt/nvme/XeLlama.cpp/.packet002/p007-run/fixtures/s701-108k.txt"
text = filler(3520, 2000000) + (GQ % 2000010)
with open(out, "w", encoding="utf-8") as fh:
    fh.write(text)
print("wrote %s bytes=%d sha256=%s" % (out, len(text), hashlib.sha256(text.encode()).hexdigest()))
