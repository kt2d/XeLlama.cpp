# compare.py OUT ARM1 ARM2 CMP_OUT WORSE_LIMIT_PCT SLOPE_WARN_KIB
# Offline gate evidence. ARM1=baseline, ARM2=after. Exit 0 if all gates pass.
import json, os, re, sys
out, a1, a2, cmp_out = sys.argv[1:5]
worse_limit = float(sys.argv[5])
slope_warn = float(sys.argv[6])
os.makedirs(cmp_out, exist_ok=True)
lines = []
fails = 0

def load(p):
    if not os.path.exists(p):
        return None
    with open(p, encoding="utf-8") as f:
        return [json.loads(x) for x in f if x.strip()]

def recs(arm, phase):
    return load("%s/%s/%s/requests.jsonl" % (out, arm, phase))

def by_id(rs):
    return {r.get("id"): r for r in (rs or [])}

def gate(title, ok, evidence):
    global fails
    tag = "PASS" if ok else "FAIL"
    if ok is None:
        tag = "CANNOT-EVALUATE"
    if tag != "PASS":
        fails += 1
    lines.append("[%s] %s" % (tag, title))
    for e in evidence:
        lines.append("    %s" % e)

# --- gate 1: accuracy (greedy token identity + needle both-arms agreement)
g1_ev, g1_ok = [], True
r1, r2 = by_id(recs(a1, "accuracy")), by_id(recs(a2, "accuracy"))
if r1 is None or r2 is None or not r1 or not r2:
    gate("accuracy: requests.jsonl missing on one arm", False,
         ["arm1=%s arm2=%s" % (bool(r1), bool(r2))])
else:
    ids = sorted(set(r1) | set(r2))
    for i in ids:
        x, y = r1.get(i), r2.get(i)
        if x is None or y is None:
            g1_ok = False
            g1_ev.append("%s: missing on %s" % (i, a1 if x is None else a2))
            continue
        same = (x.get("content_sha256") == y.get("content_sha256"))
        lp = "-"
        if x.get("logprob_sha256") and y.get("logprob_sha256"):
            lp = ("lp-match" if x["logprob_sha256"] == y["logprob_sha256"]
                  else "LP-DIFF")
        g1_ev.append("%s: %s sha1=%s.. sha2=%s.. %s" % (
            i, "AGREE" if same else "DIFFER",
            (x.get("content_sha256") or "")[:12],
            (y.get("content_sha256") or "")[:12], lp))
        if not same:
            g1_ok = False
    gate("accuracy: greedy corpus + needle 3 arms - both-arms agreement "
         "(anomaly arm judged by agreement, not must-PASS)", g1_ok, g1_ev)
    code_ev = []
    for i in ids:
        if not i.startswith("needle"):
            continue
        c1 = r1.get(i, {}).get("needle_code_found")
        c2 = r2.get(i, {}).get("needle_code_found")
        code_ev.append("%s: code %s=%s %s=%s" % (i, a1, c1, a2, c2))
    lines.append("[INFO] needle code presence:")
    for e in code_ev:
        lines.append("    %s" % e)

# --- gate 2: mechanism (CPU fallback gone -> fused kernel runs on SYCL)
def fb_summary(arm):
    p = "%s/%s/fallback/summary.txt" % (out, arm)
    if not os.path.exists(p):
        return None
    d = {}
    with open(p, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"(\w+)=(-?\d+)", line.strip())
            if m:
                d[m.group(1)] = int(m.group(2))
    return d
f1, f2 = fb_summary(a1), fb_summary(a2)
if not f1 or not f2:
    gate("mechanism: fallback summary missing", False,
         ["arm1=%s arm2=%s" % (f1, f2)])
else:
    hits1 = f1.get("topk_hits", -1)
    hits2 = f2.get("topk_hits", -1)
    ok = hits1 == 0 and hits2 > 0
    gate("mechanism: SYCL top_k_mask op executions %s=%d -> %s=%d "
         "(baseline 0 = CPU fallback; after >0 = fused kernel)"
         % (a1, hits1, a2, hits2), ok,
         ["sycl_op_calls %s=%d %s=%d (workload identity check)"
          % (a1, f1.get("sycl_op_calls", -1), a2, f2.get("sycl_op_calls", -1)),
          "op histograms: %s/%s/fallback/op_histogram.txt vs %s" %
          (out, a1, out + "/" + a2 + "/fallback/op_histogram.txt")])

# --- gate 3: session total time not worse
def session_total(arm):
    p = "%s/%s/session/session_summary.txt" % (out, arm)
    if not os.path.exists(p):
        return None
    with open(p, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"TOTAL_SESSION wall_s=([\d.]+) n_requests=(\d+)",
                         line)
            if m:
                return float(m.group(1)), int(m.group(2))
    return None
t1, t2 = session_total(a1), session_total(a2)
if not t1 or not t2:
    gate("speed: session summary missing", False,
         ["arm1=%s arm2=%s" % (t1, t2)])
else:
    pct = (t2[0] - t1[0]) / t1[0] * 100.0
    gate("speed: session total time %.1fs -> %.1fs (%+.2f%%, limit %+.1f%%)"
         % (t1[0], t2[0], pct, worse_limit), pct <= worse_limit,
         ["includes initial prefill + >=2 incremental prefills + decode; "
          "per-step table + acceptance/mean len in */session/"
          "session_summary.txt (unnamed tok/s comparison is invalid "
          "per premise-sheet)"])

# --- capacity: VRAM slope per ub level
def slopes(arm):
    res = {}
    vdir = "%s/%s/vram" % (out, arm)
    if not os.path.isdir(vdir):
        return None
    for lvl in sorted(os.listdir(vdir)):
        p = os.path.join(vdir, lvl, "slope.txt")
        if os.path.exists(p):
            with open(p, encoding="utf-8") as f:
                m = re.search(r"slope_kib_per_token=([\d.NA-]+)", f.read())
            if m and m.group(1) != "NA":
                res[lvl] = float(m.group(1))
    return res or None
s1, s2 = slopes(a1), slopes(a2)
if not s1 or not s2:
    gate("capacity: VRAM slopes missing", False,
         ["arm1=%s arm2=%s" % (s1, s2)])
else:
    ev, cap_ok = [], True
    for lvl in sorted(set(s1) | set(s2)):
        v1, v2 = s1.get(lvl), s2.get(lvl)
        if v1 is None or v2 is None:
            cap_ok = False
            ev.append("%s: missing on one arm" % lvl)
            continue
        d = v2 - v1
        flag = "  <== MOVED (sel-mask side; separate-report trigger)" \
            if abs(d) > slope_warn else ""
        if abs(d) > slope_warn:
            cap_ok = False
        ev.append("%s: %.2f -> %.2f KiB/token  delta=%+.2f%s"
                  % (lvl, v1, v2, d, flag))
    gate("capacity: VRAM slope unchanged within %.1f KiB/token "
         "(expected unchanged; moved => sel-mask cut-out report)"
         % slope_warn, cap_ok, ev)

lines.append("")
lines.append("compare exit: %s (%d non-PASS gate(s))"
             % ("PASS" if fails == 0 else "REVIEW", fails))
text = "\n".join(lines) + "\n"
with open(os.path.join(cmp_out, "verdict.txt"), "w") as f:
    f.write(text)
print(text, end="")
sys.exit(1 if fails else 0)
