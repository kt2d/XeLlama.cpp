#!/usr/bin/env python3
# S-09 control: step0..step3 content_sha256 matrix across
#   S-05 baseline run, S-05 after run, ctrl1, ctrl2.
#   ctrl1/ctrl2 = baseline binary (bbase@714a139ec) run twice on the
#   byte-identical S-05 session fixtures. Together with the S-05 baseline
#   run this gives 3 independent bbase samples per step.
# Run from this directory:  python3 sha_matrix.py
import json, os, sys

def shas(path):
    d = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.strip():
                r = json.loads(line)
                d[r["id"]] = r.get("content_sha256") or "ERR"
    return d

runs = [
    ("S05-baseline", "../S-05-run/run/baseline/session/requests.jsonl"),
    ("S05-after",    "../S-05-run/run/after/session/requests.jsonl"),
    ("ctrl1",        "run/ctrl1/session/requests.jsonl"),
    ("ctrl2",        "run/ctrl2/session/requests.jsonl"),
]
data = {}
for name, p in runs:
    if not os.path.exists(p):
        sys.exit("missing: " + p)
    data[name] = shas(p)

steps = ["step0", "step1", "step2", "step3"]
print("STEP\tRUN\tCONTENT_SHA256")
for name, _ in runs:
    for s in steps:
        print("%s\t%s\t%s" % (s, name, data[name].get(s, "-")))

print("\nSTEP\tBBASE_SAMPLES\tDISTINCT_BBASE\tCTRL1_VS_CTRL2\tBBASE_RUNS_MATCHING_S05_AFTER_SHA")
for s in steps:
    bbase = [data["S05-baseline"][s], data["ctrl1"][s], data["ctrl2"][s]]
    after = data["S05-after"][s]
    distinct = len(set(bbase))
    cvc = "STABLE" if data["ctrl1"][s] == data["ctrl2"][s] else "MOVES"
    after_hits = sum(1 for x in bbase if x == after)
    print("%s\t3\t%d\t%s\t%d/3" % (s, distinct, cvc, after_hits))
