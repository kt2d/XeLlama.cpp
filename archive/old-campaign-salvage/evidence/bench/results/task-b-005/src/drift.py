#!/usr/bin/env python3
# TASK-B-005 — same-window anchor drift rule (DESIGN §8.3):
# tail-vs-head median-of-samples drift > 1.0 % pp or > 0.5 % tg => window invalid.
import json, sys, statistics as st

def med_ts(f):
    rows = json.load(open(f))
    s = rows[0].get("samples_ts")
    if not s:
        s = [rows[0]["avg_ts"]]
    return st.median(s)

head_pp, tail_pp, head_tg, tail_tg = (med_ts(x) for x in sys.argv[1:5])
dp = abs(tail_pp - head_pp) / head_pp * 100.0
dt = abs(tail_tg - head_tg) / head_tg * 100.0
ok = dp <= 1.0 and dt <= 0.5
print(f"ANCHOR_DRIFT pp={dp:.4f}% (lim 1.0) tg={dt:.4f}% (lim 0.5) {'PASS' if ok else 'FAIL'}")
sys.exit(0 if ok else 1)
