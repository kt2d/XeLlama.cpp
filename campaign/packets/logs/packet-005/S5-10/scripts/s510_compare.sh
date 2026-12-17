#!/bin/sh
# S5-10 offline both-arms accuracy comparison (canonical gate-1 mechanism:
# greedy content sha256 + needle 3 arms agreement from requests.jsonl;
# logprob sha as auxiliary). usage: sh s510_compare.sh OUT ARM1 ARM2
# Exit 0 = all ids agree; 2 = any DIFFER (stop condition candidate).
set -u
OUT=$1; A1=$2; A2=$3
python3 - "$OUT" "$A1" "$A2" <<'PY'
import json, sys
out, a1, a2 = sys.argv[1:4]
def load(arm):
    p = "%s/%s/accuracy/requests.jsonl" % (out, arm)
    d = {}
    with open(p, encoding="utf-8") as f:
        for x in f:
            if x.strip():
                r = json.loads(x)
                d[r.get("id")] = r
    return d
r1, r2 = load(a1), load(a2)
fails = 0
ids = ["greedy-a", "greedy-b", "greedy-c",
       "needle-early-short", "needle-early-long", "needle-late-long"]
for i in ids:
    x, y = r1.get(i), r2.get(i)
    if x is None or y is None:
        print("[FAIL] %s: missing on %s" % (i, a1 if x is None else a2)); fails += 1; continue
    same = x.get("content_sha256") == y.get("content_sha256")
    lp = "-"
    if x.get("logprob_sha256") and y.get("logprob_sha256"):
        lp = "lp-match" if x["logprob_sha256"] == y["logprob_sha256"] else "LP-DIFF"
    print("[%s] %s: %s sha1=%s.. sha2=%s.. %s  (prompt_n %s/%s cache_n %s/%s)" % (
        "AGREE" if same else "DIFFER", i, "",
        (x.get("content_sha256") or "")[:12], (y.get("content_sha256") or "")[:12],
        lp, x.get("prompt_tokens"), y.get("prompt_tokens"),
        x.get("cache_n"), y.get("cache_n")))
    if not same: fails += 1
    if i.startswith("needle"):
        c1, c2 = x.get("needle_code_found"), y.get("needle_code_found")
        agree = c1 == c2
        print("       needle_code_found: %s=%s %s=%s -> %s" % (a1, c1, a2, c2,
              "AGREE" if agree else "DISAGREE"))
        if not agree: fails += 1
print("compare %s vs %s: %s (%d non-agree)" % (a1, a2, "PASS" if fails == 0 else "STOP-CONDITION-CANDIDATE", fails))
sys.exit(0 if fails == 0 else 2)
PY
