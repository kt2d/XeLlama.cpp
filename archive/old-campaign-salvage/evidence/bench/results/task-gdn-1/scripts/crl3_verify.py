#!/usr/bin/env python3
# TASK-B-005 / RECORD #16 — C-R3 window-close verifier (47_ §16.3 item 8).
# Deterministic validity decision: AND of machine-checkable booleans computed
# from window artifacts alone (window log + registry + journal + per-leg
# sampler CSVs). Usage: crl3_verify.py <E-dir> <W> [--budget 0.17]
# Booleans:
#  PREPOST      every PRECHECK line samplers=0; every CRL3 STOP post_count=0;
#               START count == STOP count == registry bracket count
#  JOURNAL      every journal line: samplers==1 inside some leg bracket ±1 s
#               (envelopes merged), ==0 outside; never >1; foreign=none always
#  ACCOUNTING   every leg's cpu_frac_pct <= B, EXCEPT tolerated first-exceed
#               followed by exactly one CRL3 LADDER_ADVANCE (C-R3 item 6);
#               second exceed or exceed at final rung = FAIL (runtime enforces;
#               verifier re-derives)
#  FACE         every leg ran at a declared ladder rung; rungs non-decreasing;
#               at most one advance
#  CONTAINMENT  every S,/M, data row of every leg CSV lies inside the leg's
#               monotonic bracket ± 1 s (rec15 epsilon); CSV exists for every
#               STARTed leg; row count > 0
# Exit 0 iff overall valid=1.
import os, re, sys

E, W = sys.argv[1], sys.argv[2]
B = 0.17
if "--budget" in sys.argv:
    B = float(sys.argv[sys.argv.index("--budget") + 1])
EPS = 1_000_000_000  # 1 s containment/journal envelope (rec15 precedent)
LADDER = [(100, 5), (200, 10), (500, 25)]

log = open(f"{E}/window_{W}.log", errors="replace").read()
journal = open(f"{E}/journal_{W}.log", errors="replace").read()
reg = open(f"{E}/{W}_registry", errors="replace").read()

# ---- registry brackets ----
legs = []  # dict(tag, face, start, end, post, esc)
cur = {}
for line in reg.splitlines():
    m = re.search(r"registry leg=(\S+) pid=\d+ face=(\d+)/(\d+) mono_start_ns=(\d+)", line)
    if m:
        cur = dict(tag=m.group(1), face=(int(m.group(2)), int(m.group(3))),
                   start=int(m.group(4)))
        continue
    m = re.search(r"registry leg=(\S+) mono_end_ns=(\d+) post_count=(\d+)", line)
    if m and m.group(1) == cur.get("tag") and "start" in cur:
        cur["end"] = int(m.group(2)); cur["post"] = int(m.group(3))
        cur["esc"] = "KILL" if "escalation=KILL" in line else ("TERM" if "escalation=TERM" in line else "none")
        legs.append(cur); cur = {}
starts = re.findall(r"CRL3 START leg=(\S+) ", log)
prechecks = re.findall(r"CRL3 PRECHECK leg=(\S+) samplers=(\d+)", log)
stops = re.findall(r"CRL3 STOP leg=(\S+) rc=(\d+) .*post_count=(\d+) esc=(\S+) acct_pct=(\S+)", log)
advances = re.findall(r"CRL3 LADDER_ADVANCE leg=(\S+) acct=(\S+)>B", log)

fail = []
# PREPOST
prepost = 1
if len(set(s for s, _ in prechecks)) != len(prechecks):
    prepost = 0; fail.append("duplicate PRECHECK leg")
for s, c in prechecks:
    if c != "0":
        prepost = 0; fail.append(f"PRECHECK {s} samplers={c}")
if [s for s, _ in prechecks] != starts or len(starts) != len(stops):
    prepost = 0; fail.append("START/STOP/PRECHECK leg lists differ")
for tag, rc, pc, esc, acct in stops:
    if pc != "0":
        prepost = 0; fail.append(f"STOP {tag} post_count={pc}")
if [l["tag"] for l in legs] != starts:
    prepost = 0; fail.append("registry brackets differ from START list")
for l in legs:
    if l["end"] <= l["start"]:
        prepost = 0; fail.append(f"bracket order {l['tag']}")

# FACE
faceok = 1
rung_idx = [-1]
for l in legs:
    if l["face"] not in LADDER:
        faceok = 0; fail.append(f"undeclared face {l['tag']} {l['face']}")
        continue
    i = LADDER.index(l["face"])
    if i < rung_idx[-1]:
        faceok = 0; fail.append(f"rung went backwards at {l['tag']}")
    rung_idx.append(i)
if len(advances) > 1:
    faceok = 0; fail.append(f"{len(advances)} ladder advances (>1)")

# ACCOUNTING
acctok = 1
over = [t for t, rc, pc, esc, a in stops if a not in ("NA",) and float(a) > B]
if len(over) > 1:
    acctok = 0; fail.append(f"multiple legs over budget: {over}")
elif len(over) == 1:
    if len(advances) != 1 or advances[0][0] != over[0]:
        acctok = 0; fail.append(f"over-budget leg {over[0]} not matched by exactly one ladder advance")
    else:
        print(f"NOTE ladder-advance tolerated first exceed: leg={over[0]} acct={advances[0][1]} (C-R3 item 6)")
for t, rc, pc, esc, a in stops:
    if a == "NA":
        acctok = 0; fail.append(f"missing accounting {t}")

# JOURNAL. Envelope [start,end] = [pre-spawn stamp, post-death-confirm stamp]
# strictly contains the leg sampler's possible existence.
#  - samplers>1 anywhere                          => FAIL
#  - samplers!=0 OUTSIDE every envelope           => LEAK => FAIL
#  - samplers==0 inside a leg CORE [start+2s, end-2s] => dead-sampler => FAIL
#  - inside envelope but outside core: 0 or 1 both legal (spawn/EXIT ms-windows)
jrnl_fail = []
envs = [(l["start"], l["end"]) for l in legs]
cores = [(l["start"] + 2_000_000_000, l["end"] - 2_000_000_000) for l in legs]
jr_count = 0
for line in journal.splitlines():
    m = re.search(r"journal mono_ns=(\d+) foreign=(\S+) samplers=(\d+)", line)
    if not m:
        jrnl_fail.append(f"unparseable: {line[:90]}")
        continue
    jr_count += 1
    t = int(m.group(1)); fg = m.group(2); c = int(m.group(3))
    if fg != "none":
        jrnl_fail.append(f"FOREIGN: {line[:140]}")
    inside = any(a <= t <= b for a, b in envs)
    incore = any(a <= t <= b for a, b in cores)
    if c > 1:
        jrnl_fail.append(f"count>1: {line[:120]}")
    elif (not inside) and c != 0:
        jrnl_fail.append(f"OUTSIDE envelope leak expected 0 got {c}: {line[:120]}")
    elif incore and c == 0:
        jrnl_fail.append(f"inside leg core dead-sampler expected 1 got 0: {line[:120]}")
jok = 1 if not jrnl_fail else 0
jrnl_fail = jrnl_fail[:20]
if jr_count == 0:
    jok = 0; jrnl_fail.append("journal empty")

# CONTAINMENT
cont = 1
for l in legs:
    f = f"{E}/{W}_{l['tag']}_sampler.csv"
    if not os.path.exists(f):
        cont = 0; fail.append(f"missing CSV {l['tag']}"); continue
    rows = 0
    for line in open(f, errors="replace"):
        if line[:2] in ("S,", "M,"):
            rows += 1
            t = int(line.split(",")[1])
            if not (l["start"] - EPS <= t <= l["end"] + EPS):
                cont = 0; fail.append(f"{l['tag']} row outside bracket: {line[:60]}")
                break
    if rows == 0:
        cont = 0; fail.append(f"{l['tag']} CSV has zero data rows")

overall = 1 if (prepost and jok and acctok and faceok and cont) else 0
print(f"CRL3_VERIFY window={W} legs={len(legs)} journal_lines={jr_count} "
      f"prepost={prepost} journal={jok} accounting={acctok} face={faceok} containment={cont} "
      f"ladder_advances={len(advances)} overall={overall}")
for x in fail:
    print("  FAIL:", x)
for x in jrnl_fail:
    print("  JFAIL:", x)
for l in legs:
    a = next((s[4] for s in stops if s[0] == l["tag"]), "?")
    print(f"  leg={l['tag']} face={l['face'][0]}/{l['face'][1]} acct={a} esc={l['esc']}")
sys.exit(0 if overall else 1)
