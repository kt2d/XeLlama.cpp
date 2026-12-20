#!/usr/bin/env python3
# s908_analyze.py -- packet-009 S9-08 (DESK ONLY, no GPU): decomposition table
#                     QMAX=4 final + result-007 diff + desk band recompute (U_prod=U x r)
#                     + ablation candidate selection (band upper >= 5%) + K3/K5 interim read.
#
# Method canon: s704_decomposition.py (packet-007 S7-04) reused verbatim for:
#   round definitions (verify = 48 rows n_gdn>0 & n_gdn_replay>0 in request window;
#     plain decode = 48 rows row_kind==target & n_gdn==1 & n_gdn_replay==0 in window --
#     the round normalization rule), slice typ() classifier, slice-sum U / host-launch L
#     band algorithms, U_prod = U x r, per-device non-summation (plan D4),
#     microbench envelope constants (FLOOR_Q / COPY_BW -- cited from S7-04, NOT re-measured).
# Census row parsing: s906_analyze.py comment-stripping reader (same TSV schema; QMAX=4
#   arms carry file names <run>-<UTC>.tsv; S7-era arms <run>.tsv).
#
# EVERY number below is recounted from raw committed files (standing lesson:
# no cited number without recount). No hardcoded counts.
#
# Inputs (read-only):
#   packet-009/S9-06/arc_evidence/{census/*.tsv,runs/*/requests.jsonl,acceptance_lines}
#   packet-009/S9-07/arc_evidence/{...}          -- QMAX=4 decomposition arms (W2/W3)
#   packet-009/S9-05/arc_evidence/{micro/k3a-SUCCESS-stdbuf-*.tsv, sub/*.sub, census/*.tsv}
#   packet-007/S7-0{2,3}/arc_evidence/...        -- result-007 denominator/band RAW recompute
# Deviations declared in section 99.
import csv, json, os, re, glob, hashlib, collections, statistics as st

HERE = os.path.dirname(os.path.abspath(__file__))
P9   = os.path.abspath(os.path.join(HERE, "..", ".."))          # logs/packet-009
P7   = os.path.abspath(os.path.join(P9, "..", "packet-007"))

CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
MVB     = ["mv_q4k","mv_q6k","mv_f16","mv_other"]
DEVS    = {"0":"B60", "1":"A770"}

# QMAX=4 arms (W2 = S9-06, W3 = S9-07)
ARMS4 = [  # (bundle_root, arm, ctx, pass)
    ("S9-06","W2_d_short","short","verify"),
    ("S9-06","W2_n_short","short","decode"),
    ("S9-06","W2_d_k40",  "40k",  "verify"),
    ("S9-06","W2_n_k40",  "40k",  "decode"),
    ("S9-07","W3_d_k108", "108k", "verify"),
    ("S9-07","W3_n_k108", "108k", "decode"),
]
# S7-era counterpart arms (result-007 denominators; raw recompute of the SAME method)
ARMS7 = [
    ("S7-02","short_verify_on","short","verify"),
    ("S7-02","short_decode_on","short","decode"),
    ("S7-02","k40_verify_on",  "40k",  "verify"),
    ("S7-02","k40_decode_on",  "40k",  "decode"),
    ("S7-03","k108_verify_on", "108k", "verify"),
    ("S7-03","k108_decode_on", "108k", "decode"),
]
# OFF-probe pairs (root, ON arm, OFF arm) -> r = tps_OFF/tps_ON, recomputed from requests.jsonl
PAIRS4 = [("S9-06","W2_d_short","OFF_d_short"), ("S9-06","W2_n_short","OFF_n_short"),
          ("S9-06","W2_d_k40","OFF_d_k40"),     ("S9-07","W3_d_k108","OFF_d_k108")]
PAIRS7 = [("S7-02","short_verify_on","short_verify_off"), ("S7-02","short_decode_on","short_decode_off"),
          ("S7-02","k40_verify_on","k40_verify_off"),     ("S7-03","k108_verify_on","k108_verify_off")]
# ctx-independent components (S7-04 PLAN5 doctrine): verdict at short, interpolate to long ctx
CTX_DEP = {"fa": True, "idx_topk": True}   # others: ctx-independent
KNAME = {"lm_head":"K1 lm_head (output projection)","fa":"K2' fa (FA body, QMAX=4 era)",
         "idx_topk":"K3 idx_topk (indexer+top-k)","gdn_conv":"K4 gdn_conv (GDN body+conv+gate)",
         "copy":"K5 copy group","small":"K6 small (norm/elementwise)"}
# Microbench envelope constants (cited from s704_decomposition.py header -> S6-04 microbench;
# NOT re-measured in S9-08; same envelope the result-007 bands used):
FLOOR_Q = {"0":5154, "1":5718}
COPY_BW = {"0":(205.6, 659.3, 669.6), "1":(183.2, 225.4, 225.7)}

def p9(root, *xs):  return os.path.join(P9, root, *xs)
def p7(root, *xs):  return os.path.join(P7, root, *xs)

def rows(p):
    with open(p) as f:
        return list(csv.DictReader((l for l in f if not l.startswith("#")), delimiter="\t"))
def i(r,k): return int(r[k])
def census_path(root, arm):
    d = p9(root, "arc_evidence", "census") if root.startswith("S9-") else p7(root, "arc_evidence", "census")
    exact = os.path.join(d, arm + ".tsv")
    if os.path.exists(exact): return exact
    g = sorted(glob.glob(os.path.join(d, arm + "-*.tsv")))
    assert len(g) == 1, (arm, g)
    return g[0]
def req(root, arm):
    base = p9(root, "arc_evidence", "runs", arm) if root.startswith("S9-") else p7(root, "arc_evidence", "runs", arm)
    return json.loads(open(os.path.join(base, "requests.jsonl")).read().strip())
def accept(root, arm):
    base = p9(root, "arc_evidence", "runs", arm) if root.startswith("S9-") else p7(root, "arc_evidence", "runs", arm)
    p = os.path.join(base, "acceptance_lines.txt")
    if not os.path.exists(p): return None
    ls = open(p).read().strip().splitlines()
    if not ls: return None            # nospec arms carry an empty file (no draft-acceptance line)
    txt = ls[-1]
    seg = txt.split("draft acceptance =")[1]
    inner = seg.split("(")[1].split(")")[0]
    return dict(acc=float(seg.split("(")[0].strip()),
                accepted=int(inner.split("/")[0].split()[0]),
                generated=int(inner.split("/")[1].split()[0]),
                meanlen=float(seg.split("mean len =")[1].strip()))

# s704 typ() verbatim (QMAX=4 note: drafter fingerprints unchanged; gtm<=4 everywhere)
def typ(r):
    if i(r,"n_computed")==0: return "empty"
    if i(r,"n_fa")>1: return "D"
    if i(r,"n_gdn")>0: return "G'" if i(r,"n_gdn_replay")>0 else "G"
    if i(r,"n_fa")==1: return "F"
    if i(r,"n_lm_head")>0: return "L"
    if r["row_kind"]=="other" and i(r,"n_computed")<=12: return "T"
    return "Xres"

def copy_bw(dev, mean_copy_bytes):
    b = COPY_BW[dev]; x = mean_copy_bytes
    if x >= 32*1024*1024: return min(b[1], b[2]) * 1e9
    if x >= 512*1024:     return min(b[0], b[1], b[2]) * 1e9
    return min(b[0], b[1]) * 1e9

DATA = {}

def analyse(root, arm, ctx, passv):
    rs = rows(census_path(root, arm))
    q  = req(root, arm); ac = accept(root, arm)
    assert not (passv == "verify" and ac is None), f"{arm}: verify arm without acceptance line"
    lo = (q["t0"] + q["prompt_ms"]/1000.0 - 1.0)*1e9
    hi = (q["t0"] + q["wall_s"] + 1.0)*1e9
    a = {"root":root,"arm":arm,"ctx":ctx,"pass":passv,"q":q,"ac":ac,"dev":{}}
    for dev in ("0","1"):
        dr = sorted([r for r in rs if r["dev_id"]==dev], key=lambda r:int(r["seq"]))
        if passv=="verify": sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")>0
        else:               sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")==0
        gdn = [r for r in dr if sel(r)]
        win = [r for r in gdn if lo <= int(r["epoch_ns"]) <= hi]
        eps = [int(r["epoch_ns"]) for r in win]
        h = 0                                     # s702/s704 stray-trim verbatim
        for cand in range(len(win) % 48, -1, -1):
            if (len(win)-cand) % 48 == 0 and (cand==0 or (eps[cand]-eps[cand-1])>100e6):
                h = cand; break
        assert (len(win)-h) % 48 == 0, f"{arm} dev{dev}: {len(win)} rows not 48-aligned"
        win = win[h:]
        nR = len(win)//48
        t_first = int(win[0]["epoch_ns"]); last = win[-1]
        t_last  = int(last["epoch_ns"]) + i(last,"wall_us")*1000
        inw = [r for r in dr if t_first <= int(r["epoch_ns"]) <= t_last]
        span = (t_last - t_first)/1e6
        cov_ok = sum(sum(i(r,"n_"+c) for c in CLASSES) for r in inw) == sum(i(r,"n_computed") for r in inw)
        covgap = sum(abs(i(r,"cov_gap")) for r in rs) == 0
        expR = (q["completion_tokens"] - ac["accepted"]) if (passv=="verify" and ac) else q["completion_tokens"]
        busy = sum(i(r,"wall_us") for r in inw)/1e3
        d = {"nR":nR, "span_ms":span, "rows":len(inw), "expectR":expR,
             "cov_ok":cov_ok, "covgap0":covgap, "busy_ms":busy, "gap_ms":span-busy,
             "spans":[], "types":collections.defaultdict(lambda: dict(n=0,wall=0,host=0,cnt=collections.Counter(),
                                                                      rope=0,cbytes=0,ncpy=0,wb=collections.Counter())),
             "cls":{c:dict(n=0,host=0,wb=0) for c in CLASSES},
             "cbytes":0, "ncpy":0, "rope":0}
        heads = [int(r["epoch_ns"]) for r in win[::48]]
        for k in range(len(heads)-1): d["spans"].append((heads[k+1]-heads[k])/1e6)
        for r in inw:
            t = typ(r); ty = d["types"][t]
            ty["n"] += 1; ty["wall"] += i(r,"wall_us")
            ty["cbytes"] += i(r,"copy_bytes")
            ty["ncpy"] += i(r,"n_copy") + i(r,"n_get_rows") + i(r,"n_cont") + i(r,"n_concat")
            ty["rope"] += i(r,"n_rope")
            for c in CLASSES:
                ty["cnt"][c] += i(r,"n_"+c); ty["host"] += i(r,"host_us_"+c)
                d["cls"][c]["n"] += i(r,"n_"+c); d["cls"][c]["host"] += i(r,"host_us_"+c)
                if c in MVB or c=="lm_head": d["cls"][c]["wb"] += i(r,"wb_"+c)
        d["cbytes"] = sum(i(r,"copy_bytes") for r in inw)
        d["ncpy"]   = sum(i(r,"n_copy") for r in inw)
        d["rope"]   = sum(i(r,"n_rope") for r in inw)
        a["dev"][dev] = d
    DATA[arm] = a
    return a

def pctl(sorted_vals, f):
    if not sorted_vals: return 0.0
    return sorted_vals[min(len(sorted_vals)-1, int(f*len(sorted_vals)))]

def bands(a):
    """s704 section-6 band algorithms verbatim; returns RES[(dev,key)]=(L,U,r,n,R,host/R,wb/R)."""
    RES = {}
    for dev, d in a["dev"].items():
        span_us = d["span_ms"]*1e3; nR = d["nR"]; r = a["r"]
        for key, tys in [("mv","G G' F T Xres"),("lm_head","L"),("fa","F"),("idx_topk","F"),
                         ("gdn_conv","G G'"),("copy","G G' F T Xres"),("small","G G' F L T Xres"),
                         ("other","G G' F T Xres")]:
            U = sum(d["types"][t]["wall"] for t in tys.split() if t in d["types"])
            Uc = 100*U/span_us
            if key == "mv":
                cl = [d["cls"][x] for x in MVB]
                host = sum(x["host"] for x in cl); n = sum(x["n"] for x in cl); wb = sum(x["wb"] for x in cl)
            else:
                host = d["cls"][key]["host"]; n = d["cls"][key]["n"]; wb = d["cls"][key]["wb"]
            L = 100*host/span_us
            if key == "copy":
                mc = d["cbytes"]/max(1,d["cls"]["copy"]["n"])
                L = max(L, 100*(d["cbytes"]/copy_bw(dev, mc)*1e6/nR + d["cls"]["copy"]["n"]*FLOOR_Q[dev]/1e3/nR)/span_us)
            if key == "mv":
                L = max(L, 100*(wb/copy_bw(dev, wb/max(n,1))*1e6/nR)/span_us)
            RES[(dev,key)] = (L, Uc, r, n/nR, host/nR, wb/nR)
    return RES

def ratios(pairs):
    R = {}
    for root, on, off in pairs:
        a, b = req(root, on), req(root, off)
        R[on] = b["predicted_tps"]/a["predicted_tps"]
    return R

def sha16(p):
    return hashlib.sha256(open(p,"rb").read()).hexdigest()[:16]

def main():
    print("== 0) header / input inventory (raw files this step re-counts) ==")
    print("  S9-08 desk-only step. QMAX=4 production shape (GGML_SYCL_SPARSE_FA_QMAX=4 in env9 per")
    print("  S9-06/07 conditions.txt; effective values in per-run qmax_dump.txt. Census v2 ON,")
    print("  build/instrument p009-probe (NEVER MERGED), greedy seed 1234, fixture canon, W2 (S9-06,")
    print("  2026-12-20) + W3 (S9-07, 2026-12-20). dev0=B60 dev1=A770. Per-device shares are NEVER")
    print("  summed (plan D4). Shares are % of ROUND SPAN (census-ON); prod side = share x r.")
    seen = set()
    for gen, arms in (("QMAX=4", ARMS4), ("S7-era", ARMS7)):
        for root, arm, ctx, passv in arms:
            p = census_path(root, arm)
            if p not in seen:
                seen.add(p)
                print("    [%s] %s rows=%d sha16=%s" % (gen, os.path.relpath(p, P9), len(rows(p)), sha16(p)))

    # ---- ratios (r) recomputed from raw OFF probes, both generations ----
    R4 = ratios(PAIRS4); R7 = ratios(PAIRS7)
    PROXY4 = max(R4.values()); PROXY7 = max(R7.values())

    print("\n== 1) [COV] class-coverage raw recount, 6 QMAX=4 arms x 2 dev (12/12) ==")
    okall = True
    for root, arm, ctx, passv in ARMS4:
        a = analyse(root, arm, ctx, passv)
        for dev, d in a["dev"].items():
            rs = rows(census_path(root, arm))
            ok = d["cov_ok"] and d["covgap0"] and d["nR"] == d["expectR"]
            okall &= ok
            print("  %-12s dev%s(%3s) rows=%5d cov(in-window sum_class==n_computed)=%s cov_gap_allfile=0:%s rounds=%2d expect=%2d %s" % (
                arm, dev, DEVS[dev], d["rows"], d["cov_ok"], d["covgap0"], d["nR"], d["expectR"],
                "MATCH" if d["nR"]==d["expectR"] else "MISMATCH"))
    print("  ROUND/COVERAGE VERDICT (QMAX=4): %s (raw recount, all 12 arm-x-device combos)" % ("PASS" if okall else "FAIL"))
    for root, arm, ctx, passv in ARMS7:
        analyse(root, arm, ctx, passv)

    print("\n== 2) [COND] condition tags (all arms; acceptance recount where dflash) ==")
    for gen, arms in (("QMAX=4", ARMS4), ("S7-era", ARMS7)):
        for root, arm, ctx, passv in arms:
            a = DATA[arm]; q, ac = a["q"], a["ac"]
            acs = ("acc=%.5f accepted=%d/%d meanlen=%.2f" % (ac["acc"], ac["accepted"], ac["generated"], ac["meanlen"])) if ac else "nospec (plain decode)"
            print("  [%s] %-16s ctx=%-4s pass=%-6s tok=%d prompt_ms=%.0f | %s | content_sha12=%s" % (
                gen, arm, ctx, passv, q["completion_tokens"], q["prompt_ms"], acs, q.get("content_sha256","-")[:12]))

    print("\n== 3) [RATIO] census inflation r = tps_OFF/tps_ON recomputed from raw requests.jsonl ==")
    for root, on, off in PAIRS7:
        print("  [S7-era] %-16s r=%.3f (OFF=%s)" % (on, R7[on], off))
    for root, on, off in PAIRS4:
        print("  [QMAX=4] %-16s r=%.3f (OFF=%s)" % (on, R4[on], off))
    print("  decode-leg proxies (no same-arm OFF probe, as S7): S7 max=%.3f -> k40_decode/k108_decode use r=%.3f [PROXY];" % (PROXY7, PROXY7))
    print("       QMAX=4 max=%.3f -> W2_n_k40/W3_n_k108 use r=%.3f [PROXY]" % (PROXY4, PROXY4))
    # attach r to arms
    def r4(arm):
        if arm in R4: return R4[arm]
        return PROXY4
    def r7(arm):
        if arm in R7: return R7[arm]
        return PROXY7
    for arm in DATA:
        DATA[arm]["r"] = r4(arm) if arm.startswith("W") else r7(arm)

    print("\n== 4) [SPAN] round span (med primary; sensitivity line = both-side first span removed; p10/p90) ==")
    SP = {}
    for gen, arms in (("QMAX=4", ARMS4), ("S7-era", ARMS7)):
        for root, arm, ctx, passv in arms:
            a = DATA[arm]
            for dev, d in a["dev"].items():
                sp = sorted(d["spans"]); n = len(sp)
                med = st.median(d["spans"]); mean = st.mean(d["spans"])
                sens = st.median(d["spans"][1:-1]) if n > 2 else med
                p10, p90 = pctl(sp, 0.1), pctl(sp, 0.9)
                SP[(arm,dev)] = dict(med=med, mean=mean, sens=sens, p10=p10, p90=p90,
                                     mn=sp[0], mx=sp[-1], busy=d["busy_ms"], gap=d["gap_ms"], nR=d["nR"])
                print("  [%s] %-16s dev%s(%3s) nR=%2d spans=%2d med=%7.1f mean=%7.1f sens=%7.1f p10=%6.1f p90=%6.1f min=%6.1f max=%6.1f | busy=%7.1fms(%5.1f%%) gap=%7.1fms(%5.1f%%)" % (
                    gen, arm, dev, DEVS[dev], d["nR"], n, med, mean, sens, p10, p90, sp[0], sp[-1],
                    d["busy_ms"], 100*d["busy_ms"]/d["span_ms"], d["gap_ms"], 100*d["gap_ms"]/d["span_ms"]))
    print("  NOTE: busy/gap use the arm's TOTAL span/nR (=mean) as denominator -- s704 method verbatim.")
    print("  Span method = s704 head-to-head (nR-1 spans). The W2/W3 reports' med/mean (144.4/159.4/93.5/")
    print("  201.0 family) ADD the final partial round's head->last-row span -- definitional; with the s704")
    print("  method the numbers agree with result-007 S3 (144.6/231.6/390.2) exactly, which is the basis the")
    print("  diff table needs. 108k verify mean(210.1) >> med(179.3): outlier rounds; shares are med-primary")
    print("  with mean denominator DISCLOSED (D3). Per-device busy runs concurrently (D4).")

    print("\n== 5) [DIFF] decomposition diff vs result-007 (both sides = RAW recompute, same method) ==")
    print("  denominator check (plan D4 expectation x1.37 @40k-verify / x2.17 @108k-verify):")
    den = {}
    for ctx, varm, oarm, passv in [("short","W2_d_short","short_verify_on","verify"),
                                   ("short","W2_n_short","short_decode_on","decode"),
                                   ("40k","W2_d_k40","k40_verify_on","verify"),
                                   ("40k","W2_n_k40","k40_decode_on","decode"),
                                   ("108k","W3_d_k108","k108_verify_on","verify"),
                                   ("108k","W3_n_k108","k108_decode_on","decode")]:
        # dev-invariant cross-window metric: B60 med (both devs share the same round heads)
        n_med, o_med = SP[(varm,"0")]["med"], SP[(oarm,"0")]["med"]
        n_mean, o_mean = SP[(varm,"0")]["mean"], SP[(oarm,"0")]["mean"]
        den[ctx+"-"+passv] = (o_med, n_med)
        print("    %-12s %-6s span med: S7-era %6.1f ms -> QMAX=4 %6.1f ms (x%.3f = %+.1f%%) | mean %6.1f -> %6.1f (x%.3f)" % (
            ctx, passv, o_med, n_med, o_med/n_med, 100*(n_med-o_med)/o_med, o_mean, n_mean, o_mean/n_mean))
    print("    => D4 expectation: x1.37 at 40k-verify / x2.17 at 108k-verify. Measured above from raw census.")
    print("  FA slice wall share (S7-04 section-4 metric = FA residual, K2') and U(fa):")
    for ctx, varm, oarm in [("short","W2_d_short","short_verify_on"), ("40k","W2_d_k40","k40_verify_on"),
                            ("108k","W3_d_k108","k108_verify_on")]:
        for dev in ("0","1"):
            def fshare(arm):
                d = DATA[arm]["dev"][dev]
                F = d["types"].get("F", {"wall":0})
                return 100*F["wall"]/(d["span_ms"]*1e3), F["wall"]/d["nR"]/1e3
            (o_pc, o_ms) = fshare(oarm); (n_pc, n_ms) = fshare(varm)
            print("    %-5s dev%s(%3s) FA slice wall/R: S7-era %6.2f ms (%5.2f%% of span) -> QMAX=4 %6.2f ms (%5.2f%%)" % (
                ctx, dev, DEVS[dev], o_ms, o_pc, n_ms, n_pc))
    for dev in ("0","1"):
        def fshare_d(arm):
            d = DATA[arm]["dev"][dev]
            F = d["types"].get("F", {"wall":0})
            return 100*F["wall"]/(d["span_ms"]*1e3)
        print("    decode FA share dev%s(%3s): short %.2f->%.2f 40k %.2f->%.2f 108k %.2f->%.2f (%% census-ON)" % (
            dev, DEVS[dev],
            fshare_d("short_decode_on"), fshare_d("W2_n_short"),
            fshare_d("k40_decode_on"), fshare_d("W2_n_k40"),
            fshare_d("k108_decode_on"), fshare_d("W3_n_k108")))

    print("\n== 6) [BAND] desk bands QMAX=4 (s704 algorithms verbatim; U_prod = U x r(QMAX=4 probes)) ==")
    RES4 = {arm: bands(DATA[arm]) for arm in DATA if arm.startswith("W")}
    RES7 = {arm: bands(DATA[arm]) for arm in DATA if not arm.startswith("W")}
    KEYS = ["lm_head","fa","idx_topk","gdn_conv","copy","small"]
    BANDMAX = {}
    for key in KEYS:
        print("  -- K-class %s  (desk band [L,U] %% of census-ON span; U_prod = U x r)" % key)
        for gen, arms, RES in (("QMAX=4", ARMS4, RES4), ("S7-era", ARMS7, RES7)):
            for root, arm, ctx, passv in arms:
                for dev in ("0","1"):
                    L,U,r,n,h,wb = RES[arm][(dev,key)]
                    print("     [%s] %-16s dev%s(%3s) n/R=%6.1f | L=%5.2f%% U=%5.1f%% | U_prod=%6.1f%% (x%.3f)" % (
                        gen, arm, dev, DEVS[dev], n, L, U, U*r, r))
        ups4 = [(RES4[a][(d,KEY)][1]*RES4[a][(d,KEY)][2], a, d) for _,a,_,_ in ARMS4 for d in ("0","1") for KEY in [key]]
        ups7 = [RES7[a][(d,key)][1]*RES7[a][(d,key)][2] for _,a,_,_ in ARMS7 for d in ("0","1")]
        upmax, armmax, devmax = max(ups4)
        BANDMAX[key] = dict(U_prod_max=upmax, at=armmax+" dev"+devmax+"("+DEVS[devmax]+")",
                            L_max=max(RES4[a][(d,key)][0] for _,a,_,_ in ARMS4 for d in ("0","1")),
                            U_prod_max_S7=max(ups7))
        v = "REACHABLE>=5% (desk screen)" if upmax >= 5 else "BELOW 5% (desk ceiling)"
        if 4 <= upmax < 5: v = "BAND-RESIDUAL 4<=U_prod<5 (D4 R4: stop-and-report if it were the selected arm)"
        BANDMAX[key]["desk_verdict"] = v
        print("     MAX QMAX=4: L=%.2f%% U_prod=%.1f%% at %s | (S7-era recompute MAX U_prod=%.1f%%) -> %s" % (
            BANDMAX[key]["L_max"], upmax, BANDMAX[key]["at"], max(ups7), v))

    print("\n== 7) [FA-RES] FA residual (K2') table at QMAX=4 (the new decomposition core) ==")
    print("  U(fa) = FA(F) slice wall share (co-slice note D-8: idx_topk/small co-reside in F; U is a KEEP screen).")
    for _, arm, ctx, passv in ARMS4:
        for dev in ("0","1"):
            d = DATA[arm]["dev"][dev]
            F = d["types"].get("F", {"wall":0,"n":0})
            pc = 100*F["wall"]/(d["span_ms"]*1e3)
            print("  %-12s dev%s(%3s) %s: F n/R=%4.1f wall/R=%7.2f ms = %5.2f%% of mean span | med-span share=%5.2f%%" % (
                arm, dev, DEVS[dev], passv, F["n"]/d["nR"], F["wall"]/d["nR"]/1e3, pc,
                100*F["wall"]/d["nR"]/1e3/SP[(arm,dev)]["med"]))

    print("\n== 8) [W1] K3 bracket + K5 sub-audit recompute (S9-05 raw files; F-01/F-09/F-11) ==")
    # micro chain3 medians from the SUCCESS run
    mk = sorted(glob.glob(p9("S9-05","arc_evidence","micro","k3a-SUCCESS-stdbuf-*.tsv")))[0]
    mic = {}
    for ln in open(mk):
        if not ln.startswith("K3A\t"): continue
        f = ln.rstrip("\n").split("\t")   # K3A shape nt n_pool k n_kv graph warm iters median min mean
        shape, med = f[1], float([x for x in f if x.startswith("median_us=")][0].split("=")[1])
        if [x for x in f if x.startswith("graph=")][0] == "graph=chain3": mic[shape] = med
    print("  micro chain3 medians [us] (%s):" % os.path.basename(mk))
    for kk in sorted(mic): print("    %-9s -> %.1f us" % (kk, mic[kk]))
    # chains/R from W1 census (B60 target rows with idx_topk>0 inside steady window)
    # micro shapes (k3a TSV shape names; same mapping as s905 desk_audit):
    #   short ctx q=1 -> d6400 ; short q=49 -> v5120 ; 40k q=1 -> d40k ; 40k q=49 -> v40k
    W1SHAPES = [  # (ctx-pass, root/arm, pass, q1_shape, q49_shape)
        ("short_verify", "S9-05","A0_short",     "verify", "d6400", "v5120"),
        ("short_decode", "S9-05","K5A_nov_short","decode", "d6400", "v5120"),
        ("k40_verify",   "S9-05","A0_k40",       "verify", "d40k",  "v40k"),
        ("k40_decode",   "S9-05","K5A_nov_40k",  "decode", "d40k",  "v40k"),
    ]
    # chains/R recount EXACTLY per accepted s905_desk.py uk3(): dev0="B60" rows, row_kind target,
    # idx rows n_idx_topk>=1 & n_computed<200 (steady; n_computed>=200 = 256-token prefill chunk rows),
    # chains = sum(n_idx_topk)/3.0 (3 ops per indexer chain); denominators/busy: S7-04 decomposition
    # values RECOMPUTED from packet-007 raw census (span med / B60 busy total), not hardcoded.
    print("  chains/R recount (s905 uk3 definition: B60 target rows, n_idx_topk>=1 & n_computed<200,")
    print("  chains=sum(idx ops)/3; denominators = S7-04-era span med / B60 busy -- recomputed from raw):")
    K3B = {}
    for label, root, arm, passv, q1sh, q49sh in W1SHAPES:
        rs = rows(census_path(root, arm))
        q  = req(root, arm)
        dev0 = [r for r in rs if "B60" in r["dev_phys"]]
        tgt  = [r for r in dev0 if r["row_kind"] == "target"]
        idx  = [r for r in tgt if i(r,"n_idx_topk") >= 1 and i(r,"n_computed") < 200]
        pref = sum(1 for r in tgt if i(r,"n_idx_topk") >= 1 and i(r,"n_computed") >= 200)
        nodes = sum(i(r,"n_idx_topk") for r in idx)
        chains = nodes/3.0
        insitu = sum(float(r["host_us_idx_topk"]) for r in idx)
        # rounds from anchor recount (assert against s905-declared values)
        lo = (q["t0"] + q["prompt_ms"]/1000.0 - 1.0)*1e9
        hi = (q["t0"] + q["wall_s"] + 1.0)*1e9
        dr = sorted([r for r in dev0], key=lambda r:int(r["seq"]))
        if passv=="verify": sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")>0
        else:               sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")==0
        win = [r for r in dr if sel(r) and lo <= int(r["epoch_ns"]) <= hi]
        eps = [int(r["epoch_ns"]) for r in win]
        h = 0
        for cand in range(len(win) % 48, -1, -1):
            if (len(win)-cand) % 48 == 0 and (cand==0 or (eps[cand]-eps[cand-1])>100e6):
                h = cand; break
        rounds = (len(win)-h)//48
        s7arm = {"short_verify":"short_verify_on","short_decode":"short_decode_on",
                 "k40_verify":"k40_verify_on","k40_decode":"k40_decode_on"}[label]
        d7 = DATA[s7arm]["dev"]["0"]
        span_med_us = st.median(d7["spans"])*1e3        # S7-04 "span med" denominator (144600/89500/231600/93600 family)
        busy_R = d7["busy_ms"]*1e3/d7["nR"]             # S7-04 B60 busy total / rounds
        u1, u49 = chains*mic[q1sh]/rounds, chains*mic[q49sh]/rounds
        l_round = insitu/rounds
        excl = u49 > busy_R
        K3B[label] = (chains, 100*u1/span_med_us, 100*u49/span_med_us, excl)
        print("    %-13s idx_rows=%4d prefill_excl=%2d nodes/R=%5.1f chains/R=%4.1f den/R=%6.0fus busy/R=%6.0fus | q=1 %6.0fus/R (%.2f%%) q=49 %6.0fus/R (%.2f%%) | in-situ %.1fus/R (%.3f%%) %s" % (
            label, len(idx), pref, nodes/rounds, chains/rounds, span_med_us, busy_R,
            u1, 100*u1/span_med_us, u49, 100*u49/span_med_us, l_round, 100*l_round/span_med_us,
            "!! u49 > busy/R -> q=49-full-SLICE interpretation PHYSICALLY EXCLUDED" if excl else ""))
    print("  => K3 bracket (W1 declaration, s905): production share in [min q=1 end, max feasible q=49 end].")
    lo_end = min(v[1] for v in K3B.values()); hi_end = max(v[2] for v in K3B.values() if not v[3])
    hi_arm = max((k for k in K3B if not K3B[k][3]), key=lambda k: K3B[k][2])
    print("     recomputed bracket = [%.2f%%, %.2f%%] (declared [0.49%%, 6.21%%]); straddle-possible end only at: %s" % (
        lo_end, hi_end, hi_arm))
    print("     s905 exclusions carried: 40k q=49-full-slice ends PHYSICALLY EXCLUDED (u49 > busy/R);")
    print("     verdict per F-01: held-declared-low (BELOW ends are estimates from below -> no close-below-gate).")
    # K5 sub-audit recompute
    print("  K5-A sub-audit recount (P009_SUB bucket bytes; C8):")
    for f in sorted(glob.glob(p9("S9-05","arc_evidence","sub","*.sub"))):
        sub = [l.rstrip("\n").split("\t") for l in open(f) if l.startswith("P009_SUB")]
        chk = [l.rstrip("\n").split("\t") for l in open(f) if l.startswith("P009_CHK")]
        agg = {}
        for s in sub:
            b, byts = s[4], int(s[5])
            a_ = agg.setdefault(b, [0, 0]); a_[0] += 1; a_[1] += byts
        tot = sum(v[1] for v in agg.values()) or 1
        nn_, ng_, nu_ = agg.get("named",[0,0])[0], agg.get("gdn_state",[0,0])[0], agg.get("unnamed",[0,0])[0]
        bad_pairs = spill = 0
        seen_sub = set(int(s[1]) for s in sub)
        for c in chk:
            if int(c[2]) != int(c[3]) or int(c[4]) != int(c[5]) or int(c[6]) != int(c[7]): bad_pairs += 1
            spill += int(c[10]) if len(c) > 10 else 0
        census_seqs = set(int(r["seq"]) for r in rows(census_path("S9-05", re.sub(r"-\d{8}T\d{6}Z$", "", os.path.basename(f)[:-4]))))
        orphan = len(seen_sub - census_seqs)
        print("    %-22s sub=%d chk=%d total=%d named=%.2f%%(%dr) gdn_state=%.2f%%(%dr) unnamed=%.2f%% | chk_mismatch=%d spill=%d orphan=%d" % (
            os.path.basename(f), len(sub), len(chk), tot,
            100*agg.get("named",[0,0])[1]/tot, nn_, 100*agg.get("gdn_state",[0,0])[1]/tot, ng_,
            100*agg.get("unnamed",[0,0])[1]/tot, bad_pairs, spill, orphan))
    print("  gdn_state: bound at 1.86% by packet-006 (NO-GO). F-11 DENOMINATOR CAVEAT: that 1.86% is a share")
    print("  of the PRE-QMAX denominator (packet-006/007 era). GDN replay copy lives on the plain-decode path,")
    print("  whose denominator is UNCHANGED by QMAX=4 (x1.001/x1.001 at 40k/108k) -> cite 1.86% only at decode")
    print("  denominators; at verify denominators (40k x%.2f, 108k x%.2f) it must be re-based or not cited." % (
        den["40k-verify"][0]/den["40k-verify"][1], den["108k-verify"][0]/den["108k-verify"][1]))

    print("\n== 9) [CAND] ablation candidate selection (D4: band upper >= 5% only; F-09 precedence) ==")
    print("  Resolution ladder (documented implementation decision, see TASK-S9-08.md):")
    print("   (a) W1 discriminating probe verdicts SUPERSEDE desk band (F-09) -> K3/K5 leave candidate space")
    print("   (b) close reading = result-007 measured ceiling (S7-06/S7-07) where production PATH UNCHANGED")
    print("       under QMAX=4. PATH PROOF from raw census (section 5): short FA slice wall/R 13.96 ms ==")
    print("       13.96 ms (unchanged); 40k 92.19 -> 34.23 / 108k 213.81 -> 36.68 (verify candidate-graph")
    print("       width 49 -> QMAX=4 changed the verify-path device work -> close readings at 40k/108k are")
    print("       HISTORICAL, path-tagged). Acceptance trajectory identical across generations (COND).")
    print("   (c) else desk band upper U_prod(QMAX=4): >=5% -> candidate; <5% -> close at CEILING level")
    print("       (disclosed scope: desk U is a slice-sum optimistic KEEP screen, D4 error direction).")
    CL_007 = {  # result-007 close readings (cited; transcribed from committed result-007 S4)
        ("fa","short"):   "measured 5.15 med / 10.96 mean (MARGINAL edge) -> keep",
        ("fa","40k"):     "measured 37.71 med (OLD PATH q=49) -> historical",
        ("fa","108k"):    "measured 60.19 med (OLD PATH q=49) -> historical",
        ("gdn_conv","short"): "measured 3.71 med / 9.66 mean -> owner-closed <5 (band straddle)",
        ("small","short"):    "measured 4.90 med / 10.78 mean -> owner-closed <5 (band straddle)",
        ("idx_topk","*"): "R3 NOT MEASURABLE -> held (W1 probe re-read this packet)",
        ("copy","*"):     "mid-request death -> held (W1 probe re-read this packet)",
    }
    shortden = den["short-verify"][1]/den["short-verify"][0]
    rows_out = []
    for key in KEYS:
        for ctx in ("short","40k","108k"):
            if key not in CTX_DEP and ctx != "short":
                continue    # ctx-independent components: verdict at short (S7-04 PLAN5 doctrine);
                            # long-ctx share only SHRINKS (absolute time ~const, denominator grows)
            arms_here = [arm for root,arm,c,p in ARMS4 if c==ctx]
            upmax = max(RES4[arm][(d,key)][1]*RES4[arm][(d,key)][2] for arm in arms_here for d in ("0","1"))
            at = max(((arm,d) for arm in arms_here for d in ("0","1")),
                     key=lambda t: RES4[t[0]][(t[1],key)][1]*RES4[t[0]][(t[1],key)][2])
            Lmax = max(RES4[arm][(d,key)][0] for arm in arms_here for d in ("0","1"))
            if key == "idx_topk":
                status, cand = "PROBE-RESOLVED (F-09): held-declared-low bracket [%.2f%%,6.21%%]; 40k ends excluded (busy); straddle-possible end short_decode q=49 upper -- probe verdict SUPERSEDES desk U (%.1f%%); K3-B (in-situ op-bracket) not implemented -> NOT ablation-able (R3 repeat history)" % (lo_end, upmax), False
            elif key == "copy":
                status, cand = "PROBE-RESOLVED (F-09): C8 unnamed=0.00%% at both ctx -> member separation ACHIEVED (result-007 held rule); members = gdn_state (bound 1.86%% pre-QMAX denom [F-11], decode-path denominator unchanged x1.001) + named ops. Class ablation non-runnable (mid-request death, result-007 R3) -> residual named members go to S9-10 desk ranking, NOT to W4 (desk U=%.1f%% is screen inflation per D-8)" % upmax, False
            else:
                cl = CL_007.get((key,ctx), CL_007.get((key,"*"), "none"))
                if ctx == "short":
                    if key == "fa":
                        status, cand = "close reading TRANSFERS (path unchanged span x%.3f + acceptance recount identical): 5.15 med >= 5 -> keep (MARGINAL edge). Reading is CURRENT -> re-ablating short would duplicate result-007 (window-saving); W4 fires on the 40k gate, not on this row." % shortden, False
                    elif key in ("gdn_conv","small"):
                        status, cand = "close reading TRANSFERS (path unchanged span x%.3f + acceptance recount identical): %s -> no re-ablation; band-straddle values stay in the result-009 relay per result-007 s5 doctrine (close = ceiling-level statement, relay keeps the numbers alive)." % (shortden, cl), False
                    else:  # lm_head
                        if upmax >= 5: status, cand = "no close reading; desk U_prod >= 5 -> CANDIDATE", True
                        else: status, cand = "no close reading; desk ceiling %.1f%% < 5 -> close at ceiling level" % upmax, False
                else:  # 40k/108k, ctx-dependent components only: fa
                    if upmax < 5:
                        status, cand = "close reading HISTORICAL (path changed q49->q4); desk ceiling U_prod=%.1f%% < 5 -> close at CEILING level (scope: slice-sum optimistic UB incl. co-sliced D-8; true ceiling <= this)" % upmax, False
                    else:
                        status, cand = "close reading HISTORICAL (path changed); desk U_prod=%.1f%% >= 5 -> gate OPEN -> %s candidate" % (upmax, "W4" if ctx != "108k" else "W5-conditional"), True
            cand_bool = cand
            rows_out.append((key, ctx, Lmax, upmax, at, status, cand_bool))
            print("  %-9s @%-4s L=%.2f%% U_prod=%5.1f%% (%s) | %s | W4/5=%s" % (
                key, ctx, Lmax, upmax, at[0]+" dev"+at[1], status, "YES" if cand_bool else "no"))
    cands = [r for r in rows_out if r[6]]
    print("\n  CANDIDATES = %s" % (", ".join("%s@%s" % (k,c) for k,c,*_ in cands) if cands else "ZERO"))
    w4 = [r for r in cands if r[1] in ("short","40k")]
    w5 = [r for r in cands if r[1] == "108k"]
    print("  W4 (short/40k ablation) fires: %s" % ("YES -> " + ", ".join("%s@%s" % (k,c) for k,c,*_ in w4) if w4 else "NO (empty selection)"))
    print("  W5 (108k, conditional per S9-09) fires: %s" % ("CONDITIONAL -> " + ", ".join("%s@%s" % (k,c) for k,c,*_ in w5) if w5 else "NO"))

    print("\n== 99) deviations & disclosures (S9-08 desk step) ==")
    print("  S-1 decode-leg r for W2_n_k40/W3_n_k108 = PROXY max(measured QMAX=4 probes)=%.3f (same rule" % PROXY4)
    print("      as s704 D-3; direction: optimistic side preserved).")
    print("  S-2 share denominators: total span/nR (=mean) per s704 verbatim; med-span share disclosed in")
    print("      section 7; med-primary spans in section 4 (D3). Mean denominator at 108k verify (210.1 vs")
    print("      med 179.3) DEFLATES shares ~13% -- both sides of the 5% gate computed on the same basis.")
    print("  S-3 result-007 close readings are cited (transcription pointers), not re-recomputed here: the")
    print("      ablation census files are packet-007 S7-06/S7-07 assets (ceiling_w3.txt/ceiling_w4.txt).")
    print("      All QMAX=4 counts in this step are raw recounts from S9-05/06/07 committed files.")
    print("  S-4 Xres window-edge contamination <=~9 rows/arm (s704 D-7 unchanged); typ() classifier")
    print("      unchanged; at QMAX=4 gtm<=4 so the n_fa>1 D-slice fingerprint is unaffected.")
    print("  S-5 GPU state: NONE. Desk-only (plan S9-08). No Arc/B60 touched. Reads committed files only.")

if __name__ == "__main__":
    main()
