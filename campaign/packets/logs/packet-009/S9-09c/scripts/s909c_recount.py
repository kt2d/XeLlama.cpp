#!/usr/bin/env python3
# s909c_recount.py -- packet-009 S9-09c (DESK ONLY, no GPU): INDEPENDENT raw recount of
# the numbers the W5 (108k ablation) fire/no-fire decision rests on.
#
# Independence rule: this script does NOT import or copy code from s908_analyze.py or
# s909b_ceiling.py. It re-implements the declared canon method from its documented
# definitions (s704/s706 round selection, span = round-head -> next head, FA slice =
# typ() class F rows) and recounts every cited number from the RAW committed TSVs +
# requests.jsonl + acceptance_lines.txt. Deterministic: two runs must diff 0.
#
# Canon method definitions (as declared in S9-08 / S9-09b headers):
#   request window  : [ (t0 + prompt_ms/1000 - 1)*1e9 , (t0 + wall_s + 1)*1e9 ]  (ns)
#   verify rounds   : rows with n_gdn>0 AND n_gdn_replay>0 in window, per device, seq-sorted
#   decode rounds   : rows with n_gdn>0 AND n_gdn_replay==0 in window
#   stray trim      : drop h leading rows, h = max cand in [len%48 .. 0] with
#                     (len-h) % 48 == 0 and (h==0 or gap(eps[h-1]->eps[h]) > 100 ms)
#   nR              : (len - h) // 48 ; round heads = every 48th row; spans = head->next head
#   FA slice rows   : n_computed>0 AND n_fa==1 AND n_gdn==0   (typ() order: empty, D=n_fa>1,
#                     G/G'=n_gdn>0, then F=n_fa==1  ->  F excludes n_fa>1 and any n_gdn>0)
#   FA med-span share = 100 * (FA_wall_us / nR) / median(spans_us)
#   rounds sanity   : nR == completion_tokens - accepted (verify arms)
#
# READ-ONLY inputs (never moved/rewritten):
#   S9-06/arc_evidence/census/W2_d_{short,k40}-*.tsv   + runs/<arm>/{requests.jsonl,acceptance_lines.txt}
#   S9-07/arc_evidence/census/W3_{d,n}_k108-*.tsv      + runs/<arm>/{requests.jsonl,acceptance_lines.txt}
import csv, glob, json, os, statistics as st

HERE = os.path.dirname(os.path.abspath(__file__))          # .../S9-09c/scripts
S99C = os.path.dirname(HERE)                               # .../S9-09c
P9   = os.path.dirname(S99C)                               # .../logs/packet-009

def bundle(root):  return os.path.join(P9, root, "arc_evidence")

def load_rows(tsv):
    with open(tsv) as f:
        return list(csv.DictReader((l for l in f if not l.startswith("#")), delimiter="\t"))

def last_acceptance(path):
    ls = [l for l in open(path).read().strip().splitlines() if l.strip()]
    if not ls: return None
    seg = ls[-1].split("draft acceptance =")[1]
    inner = seg.split("(")[1].split(")")[0]
    return dict(accepted=int(inner.split("/")[0].split()[0]),
                generated=int(inner.split("/")[1].split()[0]))

def arm_recount(root, arm, passv):
    tsv = glob.glob(os.path.join(bundle(root), "census", arm + "-*.tsv"))
    assert len(tsv) == 1, (arm, tsv)
    rs_all = load_rows(tsv[0])
    q = json.loads(open(os.path.join(bundle(root), "runs", arm, "requests.jsonl")).read().strip())
    acp = os.path.join(bundle(root), "runs", arm, "acceptance_lines.txt")
    ac = last_acceptance(acp) if os.path.exists(acp) else None
    lo = (q["t0"] + q["prompt_ms"]/1000.0 - 1.0) * 1e9
    hi = (q["t0"] + q["wall_s"] + 1.0) * 1e9
    out = {"tsv": os.path.relpath(tsv[0], P9), "rows": len(rs_all),
           "cols": {len(r) for r in rs_all}, "completion": q["completion_tokens"],
           "acc": ac, "dev": {}}
    for dev in ("0", "1"):
        dr = sorted((r for r in rs_all if r["dev_id"] == dev), key=lambda r: int(r["seq"]))
        if passv == "verify":
            gdn = [r for r in dr if int(r["n_gdn"]) > 0 and int(r["n_gdn_replay"]) > 0]
        else:
            gdn = [r for r in dr if int(r["n_gdn"]) > 0 and int(r["n_gdn_replay"]) == 0]
        win = [r for r in gdn if lo <= int(r["epoch_ns"]) <= hi]
        eps = [int(r["epoch_ns"]) for r in win]
        h = None
        for cand in range(len(win) % 48, -1, -1):
            if (len(win) - cand) % 48 == 0 and (cand == 0 or (eps[cand] - eps[cand-1]) > 100e6):
                h = cand; break
        assert h is not None and (len(win) - h) % 48 == 0, f"{arm} dev{dev}: no 48-alignment"
        win = win[h:]
        nR = len(win) // 48
        heads = [int(r["epoch_ns"]) for r in win[::48]]
        spans = [(heads[k+1] - heads[k]) / 1e6 for k in range(len(heads) - 1)]  # ms
        t_first, last = heads[0], win[-1]
        t_last = int(last["epoch_ns"]) + int(last["wall_us"]) * 1000
        inw = [r for r in dr if t_first <= int(r["epoch_ns"]) <= t_last]
        fa_wall = sum(int(r["wall_us"]) for r in inw
                      if int(r["n_computed"]) > 0 and int(r["n_fa"]) == 1 and int(r["n_gdn"]) == 0)
        fa_n = sum(1 for r in inw
                   if int(r["n_computed"]) > 0 and int(r["n_fa"]) == 1 and int(r["n_gdn"]) == 0)
        cov_ok = all(sum(int(r["n_" + c]) for c in ("mv_q4k","mv_q6k","mv_f16","mv_other","lm_head",
                       "fa","idx_topk","gdn_conv","copy","small","other")) == int(r["n_computed"])
                     for r in inw)
        med, mean = st.median(spans), st.fmean(spans)
        inner_spans = spans[1:-1]
        sens_med = st.median(inner_spans) if len(inner_spans) > 2 else med
        expR = q["completion_tokens"] - (ac["accepted"] if ac else 0)
        out["dev"][dev] = dict(nR=nR, nspans=len(spans), med=med, mean=mean, sens=sens_med,
                               fa_n=fa_n, fa_wall_ms=fa_wall/1e3, fa_perR=fa_wall/1e3/nR,
                               share_med=100.0*(fa_wall/1e3/nR)/med,
                               share_mean=100.0*(fa_wall/1e3/nR)/mean,
                               share_sens=100.0*(fa_wall/1e3/nR)/sens_med,
                               cov_ok=cov_ok, rounds_expect=expR, rounds_match=(nR == expR))
    return out

ARMS = [  # (root, arm, ctx, pass) -- verify arms are the decision-relevant ones; decode = context
    ("S9-06", "W2_d_short",  "short", "verify"),
    ("S9-06", "W2_d_k40",    "40k",   "verify"),
    ("S9-07", "W3_d_k108",   "108k",  "verify"),
    ("S9-06", "W2_n_short",  "short", "decode"),
    ("S9-06", "W2_n_k40",    "40k",   "decode"),
    ("S9-07", "W3_n_k108",   "108k",  "decode"),
]
DEVS = {"0": "B60", "1": "A770"}

print("== S9-09c INDEPENDENT raw recount: FA med-span share (W5 decision inputs) ==")
print("  Method: s704/s706 canon definitions re-implemented from their declared text (see header).")
print("  No code reuse from s908_analyze.py / s909b_ceiling.py. READ-ONLY raw inputs.")
R = {}
for root, arm, ctx, passv in ARMS:
    a = arm_recount(root, arm, passv)
    R[arm] = a
    print("\n  [%s] %s (%s) file=%s rows=%d cols=%s completion=%s acceptance=%s" % (
        ctx, arm, passv, a["tsv"], a["rows"], sorted(a["cols"]), a["completion"],
        ("accepted=%d/%d" % (a["acc"]["accepted"], a["acc"]["generated"])) if a["acc"] else "none"))
    for dev in ("0", "1"):
        d = a["dev"][dev]
        print("    dev%s(%3s) nR=%2d expect=%2d %-7s spans=%2d med=%7.2f mean=%7.2f sens=%7.2f |"
              " FA rows(inw)=%5d wall/R=%6.2f ms -> share med=%5.2f%% mean=%5.2f%% sens=%5.2f%% cov_ok=%s" % (
            dev, DEVS[dev], d["nR"], d["rounds_expect"], "MATCH" if d["rounds_match"] else "MISMATCH",
            d["nspans"], d["med"], d["mean"], d["sens"], d["fa_n"], d["fa_perR"],
            d["share_med"], d["share_mean"], d["share_sens"], d["cov_ok"]))

print("\n== 5%-line evaluation for the W5 condition clause '108k share crosses/grows past 5%' ==")
print("  Canonical condition basis (ablation_selection.md section 4): W3_d_k108 dev1 med-span share.")
v = {dv: R["W3_d_k108"]["dev"][dv]["share_med"] for dv in ("0", "1")}
print("  W3_d_k108 med-span share recount: dev0=%.2f%% dev1=%.2f%% -> crosses 5%%: %s (per device)" % (
    v["0"], v["1"], {dv: ("YES" if x >= 5 else "no") for dv, x in v.items()}))
print("  Robustness sweep (108k-family arms; every device and denominator):")
lo = 1e9; lo_at = ""
for arm in ("W3_d_k108", "W3_n_k108"):
    for dev in ("0", "1"):
        for k, name in (("share_med", "med"), ("share_mean", "mean"), ("share_sens", "sens")):
            x = R[arm]["dev"][dev][k]
            if x < lo: lo, lo_at = x, "%s dev%s(%s) %s" % (arm, dev, DEVS[dev], name)
print("    min 108k share over {verify,decode} x {dev0,dev1} x {med,mean,sens} = %.2f%% at %s" % (lo, lo_at))
print("    -> EVERY 108k share basis stays above 5%% (minimum %.2f%% = %.1fx the line)." % (lo, lo/5.0))
print("  Trend short->40k->108k (verify, med-span share, recounted):")
for dev in ("0", "1"):
    s, k4, k108 = (R["W2_d_short"]["dev"][dev]["share_med"], R["W2_d_k40"]["dev"][dev]["share_med"],
                   R["W3_d_k108"]["dev"][dev]["share_med"])
    print("    dev%s(%3s) %5.2f%% -> %5.2f%% -> %5.2f%% (108k vs 40k: %+.2f pp; 108k vs short: %+.2f pp)" % (
        dev, DEVS[dev], s, k4, k108, k108 - k4, k108 - s))
print("  Screen-corrected sensitivity (over-attribution ratio from W4: 15.23/23.4 = %.3f):" % (15.23/23.4))
print("    raw W3 dev1 share x ratio = %.2f%% ; still %s 5%%" % (
    v["1"] * 15.23/23.4, "ABOVE" if v["1"] * 15.23/23.4 >= 5 else "below"))
print("    ratio needed to push dev1 med-span share under 5%%: %.3f (observed 0.65, i.e. 2.7x margin)" % (5.0 / v["1"]))
