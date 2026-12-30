import os
out = os.environ["OUT"]
appends = int(os.environ.get("SESSION_APPENDS", "3"))
CODE = os.environ["NEEDLE_CODE"]
NEEDLE = ("IMPORTANT RECORD: the vault access code is %s. "
          "Remember this code exactly.\n" % CODE)
QUESTION = ("\nQuestion: what is the vault access code stated in the "
            "record above? Answer with the code only.\nAnswer:")

def filler(n_lines, start=0):
    # ~16 tokens/line of varied, numbered text (v2 filler, unchanged)
    return "".join(
        "Entry %05d: the warehouse ledger lists crates, barrels, "
        "and pallets moved between the north and south depots.\n" % i
        for i in range(start, start + n_lines))

GQ = ("\nQuestion: of all entries listed above, what is moved between "
      "the depots according to entry %05d? Summarize in exactly three "
      "sentences.\nAnswer:")

# --- needle arms: exact v2 geometry (comparable with past runs) ---
open(out + "/needle-early-short.txt", "w").write(
    filler(20) + NEEDLE + filler(120, 1000) + QUESTION)
open(out + "/needle-early-long.txt", "w").write(
    filler(60) + NEEDLE + filler(1110, 2000) + QUESTION)
open(out + "/needle-late-long.txt", "w").write(
    filler(1110, 5000) + NEEDLE + filler(60, 9000) + QUESTION)

# --- greedy fixed corpus (both-arms token-identity evidence) ---
open(out + "/greedy-a.txt", "w").write(filler(25, 20000) + (GQ % 20000))
open(out + "/greedy-b.txt", "w").write(filler(130, 30000) + (GQ % 30010))
open(out + "/greedy-c.txt", "w").write(filler(390, 40000) + (GQ % 40000))

# --- fallback workload (small, touches prefill + decode steps) ---
open(out + "/fb-short.txt", "w").write(filler(130, 60000) + (GQ % 60005))
open(out + "/fb-append.txt", "w").write(
    filler(130, 60000) + filler(260, 61000) + (GQ % 60005))

# --- session: initial ~32k + incremental appends (~8k each) ---
base = filler(2065, 500000)
open(out + "/session-step0.txt", "w").write(base)
SQ = ("\nNew instruction: the ledger entries above were loaded in several "
      "batches. State what the most recent batch moved, then count the "
      "entries mentioning pallets in one short sentence.\nAnswer:")
text = base
for k in range(1, max(appends, 3) + 1):
    text = text + filler(516, 700000 + k * 10000)
    open(out + "/session-step%d.txt" % k, "w").write(text + SQ)
print("fixtures written under %s (code=%s)" % (out, CODE))
