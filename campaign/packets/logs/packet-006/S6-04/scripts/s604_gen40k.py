import hashlib
# s604_gen40k.py -- deterministic ~40k-token fixture in the canonical v3.1 filler style.
# Geometry: canonical filler() = ~30 tok/line (session-step0: 2065 lines ~= 61,961 tokens
# measured, packet-002/004 sessions). 1335 lines ~= 40.1k tokens. Actual prompt_n is read
# back from the server response (requests.jsonl prompt_n) as the shape evidence.
def filler(n_lines, start=0):
    return "".join(
        "Entry %05d: the warehouse ledger lists crates, barrels, "
        "and pallets moved between the north and south depots.\n" % i
        for i in range(start, start + n_lines))

GQ = ("\nQuestion: of all entries listed above, what is moved between "
      "the depots according to entry %05d? Summarize in exactly three "
      "sentences.\nAnswer:")

text = filler(1335, 950000) + (GQ % 950010)
out = "/mnt/nvme/XeLlama.cpp/.packet002/p006-run/s604/fixtures/s604-40k.txt"
open(out, "w", encoding="utf-8").write(text)
print("wrote %s bytes=%d sha256=%s" % (out, len(text),
      hashlib.sha256(text.encode()).hexdigest()))
