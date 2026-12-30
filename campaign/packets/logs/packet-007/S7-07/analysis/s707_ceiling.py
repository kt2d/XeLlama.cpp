#!/usr/bin/env python3
# s707_ceiling.py -- packet-007 S7-07 W4 (108k) ablation ceiling analysis (DESK ONLY, no GPU).
#
# Reproduce:
#   cd campaign/packets/logs/packet-007/S7-07
#   python3 analysis/s707_ceiling.py > analysis/ceiling_w4.txt 2>&1
# Reads (raw files; every count is recounted here -- standing lesson Notes 事実4):
#   arc_evidence/census/k108_{base,K2_fa}.tsv        (W4 arms, census v2 + abl_* tail, 59 cols;
#                                                     k108_warm is census OFF = NON-measurement)
#   arc_evidence/runs/{requests.jsonl,acceptance_lines.txt,firing_signature.txt}
#   ../S7-03/arc_evidence/census/k108_verify_on.tsv  (C4 baseline, census2 build 12988@54dfcb425)
#   ../S7-03/arc_evidence/runs/k108_verify_on/requests.jsonl
#   ../S7-06/arc_evidence/census/{short_base,short_K2_fa,k40_base,k40_K2_fa}.tsv (trend recompute)
#   ../S7-06/arc_evidence/runs/{short_base,short_K2_fa,k40_base,k40_K2_fa}/requests.jsonl
#
# Round definition + span: S7-02 finalized verify definition reused VERBATIM from s706_ceiling.py
# (48 consecutive rows n_gdn>0 & n_gdn_replay>0 inside the request window; spans = round-head
# epoch_ns to next head). The predicate uses as-built prepass counts, structurally invariant under
# dispatch-level ablation (S7-05 README), so round selection is valid on ablated arms too.
#
# Ceiling (plan 10_plan.md v1 §D4): ceiling_c = (span_base - span_arm(c)) / span_base, BOTH arms
# census-ON, same window (matched), span median primary (mean + symmetric drop-first sensitivity
# disclosed). CodeReview carries C1/C2/C3/C4/C5 applied as in S7-06; S7-06 lessons applied:
# per-round normalization for C2 (round counts differ across arms), 5% band rule ±0.5pp MARGINAL.
import csv, json, os, statistics as st, collections, hashlib

HERE = os.path.dirname(os.path.abspath(__file__))              # .../S7-07/analysis
S07  = os.path.dirname(HERE)                                    # .../S7-07
P7   = os.path.dirname(S07)                                     # .../logs/packet-007
CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
ABL = {"fa":32, "idx_topk":64, "gdn_conv":128, "copy":256, "small":512}
DEVS = {"0":"B60", "1":"A770"}

# W4 run table (Row dispatch 2026-12-18 = plan S7-07 table minus K3 idx_topk: R3 retreat confirmed
# in S7-06, load precedes context scaling -> no retry, plan R3 no re-hash; owner may order otherwise).
ARMS = [
    ("k108_base",   "108k", None, 0),
    ("k108_K2_fa",  "108k", "fa", 32),
]
W2 = ("../S7-03/arc_evidence/census/k108_verify_on.tsv",
      "../S7-03/arc_evidence/runs/k108_verify_on/requests.jsonl", "k108_verify_on")
W3 = {"short":   ("../S7-06/arc_evidence/census/%s.tsv", "../S7-06/arc_evidence/runs/%s/requests.jsonl"),
      "40k":     ("../S7-06/arc_evidence/census/%s.tsv", "../S7-06/arc_evidence/runs/%s/requests.jsonl")}

def rows(p):
    with open(p) as f: return list(csv.DictReader(f, delimiter="\t"))
def i(r,k): return int(r[k])

def req(p):
    recs = [json.loads(l) for l in open(p)]
    return recs[-1] if recs else {}

def accept(run, base=S07):
    p = os.path.join(base, "arc_evidence/runs", run, "acceptance_lines.txt")
    if not os.path.exists(p): return None
    txt = open(p).read().strip()
    if not txt: return None
    txt = txt.splitlines()[-1]
    seg = txt.split("draft acceptance =")[1]
    inner = seg.split("(")[1].split(")")[0]
    return dict(acc=float(seg.split("(")[0].strip()),
                accepted=int(inner.split("/")[0].split()[0]),
                generated=int(inner.split("/")[1].split()[0]),
                meanlen=float(seg.split("mean len =")[1].strip()))

def rounds_spans(rs, reqfile):
    """verify-round selection verbatim from s706_ceiling.py; returns per-device dict or None."""
    q = req(reqfile)
    if "error" in q or "prompt_ms" not in q:
        return None   # crashed arm (ask.py error record) -> no request window, no rounds
    lo = (q["t0"] + q["prompt_ms"]/1000.0 - 1.0)*1e9
    hi = (q["t0"] + q["wall_s"] + 1.0)*1e9
    out = {}
    for dev in ("0","1"):
        dr = sorted([r for r in rs if r["dev_id"]==dev], key=lambda r:int(r["seq"]))
        gdn = [r for r in dr if i(r,"n_gdn")>0 and i(r,"n_gdn_replay")>0]
        win = [r for r in gdn if lo <= int(r["epoch_ns"]) <= hi]
        eps = [int(r["epoch_ns"]) for r in win]
        h = 0
        for cand in range(len(win) % 48, -1, -1):
            if (len(win)-cand) % 48 == 0 and (cand==0 or (eps[cand]-eps[cand-1])>100e6):
                h = cand; break
        if (len(win)-h) % 48 != 0: return None
        win = win[h:]
        nR = len(win)//48
        t_first = int(win[0]["epoch_ns"])
        last = win[-1]
        t_last  = int(last["epoch_ns"]) + i(last,"wall_us")*1000
        inw = [r for r in dr if t_first <= int(r["epoch_ns"]) <= t_last]
        heads = [int(r["epoch_ns"]) for r in win[::48]]
        spans = [(heads[k+1]-heads[k])/1e6 for k in range(len(heads)-1)]
        out[dev] = dict(nR=nR, nspans=len(spans), inw=inw, spans=spans)
    return out

def med(xs): return st.median(xs) if xs else float("nan")

DATA = {}
def load(run, ctx, tok, mask, base=S07):
    tsv = os.path.join(base, "arc_evidence/census", run + ".tsv")
    if not os.path.exists(tsv): return None
    rs = rows(tsv)
    reqf = os.path.join(base, "arc_evidence/runs", run, "requests.jsonl")
    rr = rounds_spans(rs, reqf) if os.path.exists(reqf) else None
    a = {"run":run, "ctx":ctx, "tok":tok, "mask":mask, "rs":rs,
         "ac":accept(run, base),
         "q":req(reqf) if os.path.exists(reqf) else {}, "dev":{}}
    a["c1"] = dict(rows=len(rs),
                   cols={len(r) for r in rs},
                   mask_ok=all(int(r["abl_mask"])==mask for r in rs),
                   bad_mask_rows=sum(1 for r in rs if int(r["abl_mask"])!=mask),
                   skipsum={c: sum(int(r["abl_skip_"+c]) for r in rs) for c in ABL},
                   covgap=sum(abs(i(r,"cov_gap")) for r in rs),
                   cov_ok=all(sum(i(r,"n_"+c) for c in CLASSES)==i(r,"n_computed") for r in rs))
    if rr:
        for dev,d in rr.items():
            inw = d["inw"]
            e = dict(nR=d["nR"], nspans=d["nspans"], spans=d["spans"], inw=inw,
                     med=med(d["spans"]), mean=(st.fmean(d["spans"]) if d["spans"] else float("nan")),
                     p10=(st.quantiles(d["spans"], n=10)[0] if len(d["spans"])>=10 else float("nan")),
                     p90=(st.quantiles(d["spans"], n=10)[8] if len(d["spans"])>=10 else float("nan")),
                     busy=sum(i(r,"wall_us") for r in inw)/1e3,
                     cls={c: sum(i(r,"n_"+c) for r in inw) for c in CLASSES},
                     fuse={c: sum(i(r,c) for r in inw) for c in ("fuse_alpha","fuse_convwin","fuse_gdn_cache","fuse_unary_mul")},
                     abl_inw={c: sum(int(r["abl_skip_"+c]) for r in inw) for c in ABL},
                     abl_by_kind=collections.Counter(),
                     rows=len(inw))
            for r in inw:
                if tok: e["abl_by_kind"][r["row_kind"]] += i(r,"abl_skip_"+tok)
            a["dev"][dev] = e
    DATA[run] = a
    return a

print("== 0) header / conditions ==")
print("  packet-007 S7-07 W4 (108k) ablation ceiling. bin identity: build 12989@7eca679bb + libllama.so")
print("  922346dfea..5731 (MEASUREMENT ONLY - NEVER MERGE; CodeReview pass #67 carries C1-C5 applied;")
print("  S7-06 lessons: per-round normalization, harness caps).")
print("  Firing basis (owner ruling 2026-12-18 cond.2): K2/fa share RISES with context -- S7-06 measured")
print("  fa ceiling short 5.15% -> 40k 37.71% (+32.56pp) -- condition MET (ceiling_w3.txt sec.8).")
print("  Run table: k108_warm (census OFF, NON-measurement JIT/load evidence for the NEW p007ablate bin;")
print("  zero-output probe) + k108_base + k108_K2_fa. K3 idx_topk NOT run: R3 retreat confirmed 2/2 in")
print("  S7-06 (died during LOAD; load precedes context scaling -> 108k retry would re-hash plan R3).")
print("  Fixture 108k sha a2324a90..ebcd02 (109,158 tok), verify (DFlash) production shape, greedy seed")
print("  1234, env8 premise-sheet v1; P007_ABLATE per arm in section 1 (C5).")
print("  ceiling_c = (span_base - span_arm)/span_base, span = round head->next head (census epoch_ns),")
print("  per device, NEVER summed across devices (plan D4). Both sides census-ON in the same window")
print("  (matched): census inflation cancels to first order; residual side stays CONSERVATIVE")
print("  (plan D4 error direction: ceiling undershoot). Implementation overhead NOT included:")
print("  real saving <= ceiling (optimistic-ceiling semantics).")

print("\n== 1) per-run condition tags (C5: P007_ABLATE real values) ==")
# warm arm (NON-measurement): report from its own evidence files
wp = os.path.join(S07, "arc_evidence/runs/k108_warm")
if os.path.exists(wp):
    probe = {}
    pp = os.path.join(wp, "census_off_probe.txt")
    if os.path.exists(pp):
        for line in open(pp):
            if "=" not in line: continue
            k = line.split("=")[0].strip(); probe[k] = line.split("=",1)[1].strip()
    print(f"  {'k108_warm':20s} ctx=108k  P007_ABLATE=(unset)   NON-measurement warmup (census OFF) | "
          f"probe: new_files={probe.get('census_dir_new_files','?')} banner_lines={probe.get('server_log_p006_census_lines','?')} "
          f"ablate_lines={probe.get('server_log_p007_ablate_lines','?')} completion_tokens={probe.get('workload_executed_completion_tokens','?')}")
for run, ctx, tok, mask in ARMS:
    a = load(run, ctx, tok, mask)
    if not a:
        print(f"  {run:20s} MISSING TSV"); continue
    ac = a["ac"]
    acs = ("acceptance=%.5f accepted=%d/%d meanlen=%.2f" % (ac["acc"], ac["accepted"], ac["generated"], ac["meanlen"])) if ac else "no acceptance line"
    print(f"  {run:20s} ctx={ctx:5s} P007_ABLATE={(tok or '(unset)'):9s} expected_abl_mask={mask:3d} rows={a['c1']['rows']:6d} | {acs}")

print("\n== 2) C1 firing-signature inspection (RECOUNTED from raw TSV, measured arms) ==")
c1all = True
for run, ctx, tok, mask in ARMS:
    a = DATA.get(run)
    if not a:
        r3 = os.path.exists(os.path.join(S07, "arc_evidence/runs", run, "ablation_not_possible.txt"))
        print(f"  {run:20s} {'R3-NO-DATA' if r3 else 'NO DATA'}")
        c1all &= r3
        continue
    c = a["c1"]
    other = {k:v for k,v in c["skipsum"].items() if (k != tok and v != 0)}
    r3 = os.path.exists(os.path.join(S07, "arc_evidence/runs", run, "ablation_not_possible.txt"))
    if tok:
        ok = c["mask_ok"] and c["skipsum"][tok] > 0 and not other and c["covgap"]==0 and c["cov_ok"] and c["cols"]=={59}
        state = "PASS-FIRING" if ok else "FAIL"
    else:
        ok = c["mask_ok"] and all(v==0 for v in c["skipsum"].values()) and c["covgap"]==0 and c["cov_ok"] and c["cols"]=={59}
        state = "PASS-BASE" if ok else "FAIL"
    if r3:
        state += " [R3 retreat: informational only, excluded from window verdict]"
        ok = True
    c1all &= ok
    fir = os.path.join(S07, "arc_evidence/runs", run, "firing_signature.txt")
    fver = "?"
    if os.path.exists(fir):
        for line in open(fir):
            if line.startswith("VERDICT"): fver = line.strip()
    sk = c["skipsum"][tok] if tok else sum(c["skipsum"].values())
    print(f"  {run:20s} {state:11s} mask_ok={c['mask_ok']} bad_rows={c['bad_mask_rows']} "
          f"skip[{tok or 'all-zero-required'}]={sk} "
          f"foreign_skips={other or '{}'} cov_gap={c['covgap']} cov_ok={c['cov_ok']} "
          f"cols={sorted(c['cols'])} | in-run gate: {fver}")
    if tok:
        print(f"  {'':20s}   abl_skip whole-file: " + " ".join(f"{k}={v}" for k,v in c["skipsum"].items()))
print("  C1 VERDICT:", "PASS all measured arms (no non-firing arm)" if c1all else "FAIL -> STOP REPORT REQUIRED")

print("\n== 3) C4 base reproduction vs S7-03 (census2 build 12988@54dfcb425, W2 k108_verify_on) ==")
print("  (OFF-completely-inactive field confirmation at production shape + day-cross drift disclosure;")
print("   p006 precedent +0.05..0.27%. Content identity: greedy content_sha256 recorded by ask.py.)")
rs2 = rows(os.path.join(S07, W2[0]))
w2 = rounds_spans(rs2, os.path.normpath(os.path.join(S07, W2[1])))
w2med = {dev: med(d["spans"]) for dev, d in w2.items()}
print(f"  W2 {W2[2]:16s} recomputed here: " + " ".join(f"dev{dv}({DEVS[dv]}) med={v:.2f}ms nR={w2[dv]['nR']}" for dv, v in w2med.items()))
sha_map = {}
for who, rq in [("W2 k108_verify_on", os.path.normpath(os.path.join(S07, W2[1]))),
                ("warm", os.path.join(S07, "arc_evidence/runs/k108_warm/requests.jsonl")),
                ("base", os.path.join(S07, "arc_evidence/runs/k108_base/requests.jsonl"))]:
    q = req(rq) if os.path.exists(rq) else {}
    csha = q.get("content_sha256","?")
    sha_map[who] = csha
    print(f"  content_sha256 {who:18s} = {csha}")
ids = set(v for v in sha_map.values() if v != "?")
verdict3 = "yes" if (len(ids)==1 and len(sha_map)==3) else ("n/a (incomplete)" if not ids else "NO -> report (ablate bin must behave as census2 build when P007_ABLATE unset)")
print(f"  content identical warm==base==W2 (ablate bin, P007_ABLATE unset, behaves as census2 build): {verdict3}")
print("  [fa arm output INVALID BY DESIGN -> expected to differ; not compared]")
for run, ctx, tok, mask in ARMS:
    if tok: continue
    a = DATA.get(run)
    if not a or not a["dev"]: continue
    for dev in ("0","1"):
        if dev not in a["dev"]: continue
        m, b = a["dev"][dev]["med"], w2med[dev]
        print(f"  W4 {run:10s} dev{dev}({DEVS[dev]:3s}) med={m:7.2f}ms vs W2 med={b:7.2f}ms -> "
              f"divergence {100.0*(m-b)/b:+.3f}%  rounds {a['dev'][dev]['nR']}")

print("\n== 4) ceiling table (span-ratio, per device; median primary; acceptance alongside) ==")
base = DATA.get("k108_base")
if base and base.get("dev"):
    print("  [108k] base arm rounds/spans (per device): " +
          " ".join(f"dev{dv}: nR={base['dev'][dv]['nR']} spans={base['dev'][dv]['nspans']} med={base['dev'][dv]['med']:.2f}ms mean={base['dev'][dv]['mean']:.2f}ms" for dv in ("0","1")))
for run, ctx, tok, mask in ARMS:
    if not tok: continue
    a = DATA.get(run)
    if not a or not a["dev"] or not a["dev"]["0"].get("spans"):
        print(f"    {run:20s} NOT MEASURABLE (insufficient rounds / R3)"); continue
    ac = a["ac"]
    for dev in ("0","1"):
        d, b = a["dev"][dev], base["dev"][dev]
        if not d["spans"]: continue
        cm, cmean = 100.0*(b["med"]-d["med"])/b["med"], 100.0*(b["mean"]-d["mean"])/b["mean"]
        sw, bw = d["spans"][1:], b["spans"][1:]   # first span = load-adjacent warm-up on EVERY arm
        cwof = 100.0*(st.median(bw)-st.median(sw))/st.median(bw) if sw and bw else float("nan")
        cmwof = 100.0*(st.fmean(bw)-st.fmean(sw))/st.fmean(bw) if sw and bw else float("nan")
        print(f"    {run:20s} dev{dev}({DEVS[dev]:3s}) med {b['med']:7.2f} -> {d['med']:7.2f} ms  "
              f"ceiling_med={cm:6.2f}%  ceiling_mean={cmean:6.2f}%  [arm p10/p90={d['p10']:.1f}/{d['p90']:.1f} nR={d['nR']}"
              + (f" acc={ac['acc']:.3f}/{ac['accepted']}:{ac['generated']} mlen={ac['meanlen']:.2f}]" if ac else "]"))
        print(f"    {'':20s}   sensitivity (drop first span BOTH sides symmetrically): "
              f"ceiling_med={cwof:6.2f}%  ceiling_mean={cmwof:6.2f}%")
print("  NOTES: (i) med/mean span ratio is the plan D4 canon; the sensitivity line is disclosed, NOT")
print("  the headline (first span carries load warm-up on every arm incl. base; n-asymmetry base 11 vs")
print("  arm spans inflates ceiling_mean; same disclosure pattern as ceiling_w3 sec.4).")
print("  (ii) base 108k verify = 12 rounds (completion 32 - accepted 20, S7-03 revalidated); ablated")
print("  arm collapses to acceptance 0 -> 1 token/round -> 32 rounds (instrument reading, not production).")

print("== 5) C2 fuse-column + class-count diff vs base, NORMALIZED PER ROUND (S7-06 lesson) ==")
print("  (Raw sums scale with round count (base 12 rounds vs ablated ~32), so the C2 test is per-round:")
print("   identical graph => per-round sums must match up to acceptance-path rounding.)")
F02 = {}
for run, ctx, tok, mask in ARMS:
    if not tok: continue
    a = DATA.get(run)
    if not a or not a.get("dev"): continue
    for dev in ("0","1"):
        d, b = a["dev"][dev], base["dev"][dev]
        fd = {k: d["fuse"][k]/d["nR"] - b["fuse"][k]/b["nR"] for k in d["fuse"]}
        nd = {k: d["cls"][k]/d["nR"] - b["cls"][k]/b["nR"] for k in CLASSES}
        nd = {k: v for k, v in nd.items() if abs(v) > 0.01}
        fsig = {k: v for k, v in fd.items() if abs(v) > 0.01}
        fmax = max((abs(v) for v in fd.values()), default=0.0)
        # W3 canon (ceiling_w3.txt sec.5/7): REAL F-02 = order-of-magnitude per-round fuse deltas
        # (K6 arm: alpha -48.00 / unary_mul -63.95). K2 arms at short/40k showed only
        # unary_mul +0.03/+0.05 -- acceptance-PATH-term scale, same sign/size on every K2 arm and
        # ctx-invariant (dev1 deltas here are byte-identical to W3 k40_K2_fa). Threshold at 1.0/round.
        real = fmax >= 1.0
        print(f"    {run:20s} dev{dev} rows/round {b['rows']/b['nR']:.1f}->{d['rows']/d['nR']:.1f} "
              f"fuse_delta/round " + " ".join(f"{k.replace('fuse_','')}={fd[k]:+.2f}" for k in sorted(fd)) +
              (f"  CLS_DELTA/round {({k: round(v,2) for k,v in nd.items()})}" if nd else "  class-sums-equal-per-round"))
        F02[run] = F02.get(run, False) or real
        if fsig and not real:
            print(f"    {'':20s}   -> tiny path-term-scale fuse residual ({fmax:.2f}/round; W3 K2 pattern +0.03..+0.05, "
                  f"real F-02 (K6) was tens) -> NOT F-02; class deltas are the accept->reject path term")
        elif real:
            print(f"    {'':20s}   -> ORDER-OF-MAGNITUDE fuse per-round diff -> REAL F-02 component present")
        elif nd:
            print(f"    {'':20s}   -> NONZERO per-round class diff only -> see sec.9 acceptance-path note (identical across arms = path term, not class term)")
print("  Second check (structural, row-level): per-row class means on GDN rows must equal base's.")
for run, ctx, tok, mask in ARMS:
    if not tok: continue
    a = DATA.get(run)
    if not a or not a.get("dev"): continue
    for dev in ("0","1"):
        d, b = a["dev"][dev], base["dev"][dev]
        def per_row(rowsel):
            c = collections.Counter()
            for r in rowsel:
                for cc in CLASSES: c[cc] += i(r,"n_"+cc)
            n = len(rowsel)
            return {k: round(v/n, 4) for k, v in sorted(c.items()) if v}, n
        dgdn = [r for r in d["inw"] if i(r,"n_gdn")>0]
        bgdn = [r for r in b["inw"] if i(r,"n_gdn")>0]
        pd_, _ = per_row(dgdn); pb_, _ = per_row(bgdn)
        same = (pd_ == pb_)
        print(f"    {run:20s} dev{dev} GDN-row per-row class means equal to base: {same}" + ("" if same else f"\n      arm={pd_}\n      base={pb_}"))

print("== 6) C3 row_kind skip attribution (in-window target-class skips, by census row_kind) ==")
for run, ctx, tok, mask in ARMS:
    if not tok: continue
    a = DATA.get(run)
    if not a or not a.get("dev"): continue
    for dev in ("0","1"):
        d = a["dev"][dev]
        kinds = dict(d["abl_by_kind"])
        tot = sum(kinds.values())
        print(f"    {run:20s} dev{dev}({DEVS[dev]:3s}) in-window abl_skip_{tok}: total={tot} " +
              " ".join(f"{k}={v}" for k, v in sorted(kinds.items())) +
              f"  | whole-file={a['c1']['skipsum'][tok]}")
print("  The ceiling therefore reads as 'target+drafter combined optimistic ceiling' (F-03/C3):")
print("  the drafter graph also loses fa nodes; same reading as K2 in ceiling_w3 sec.6.")

print("== 7) 5% line classification (fa @ 108k) ==")
print("  Rule (plan + S7-06 canon): median-primary; values list = [med,mean] x [dev0,dev1]. If the")
print("  MEDIAN pair straddles or sits within 0.5pp of the 5% line, flag MARGINAL (band edge) even")
print("  when the mechanical min>=5 rule says ABOVE -- span noise at base n=11 is ~+-1pp on medians.")
def classify(vals):
    vs = [v for v in vals if v == v]
    if not vs: return "NO-DATA"
    if min(vs) >= 5.0: return "clearly ABOVE 5%"
    if max(vs) < 5.0:  return "clearly BELOW 5%"
    return "BAND straddles 5% -> owner-wait candidate"
fa_vals = []
for run, ctx, tok, mask in ARMS:
    if not tok: continue
    a = DATA.get(run)
    if not a or not a.get("dev"): continue
    for dev in ("0","1"):
        if dev not in a["dev"] or not a["dev"][dev]["spans"]: continue
        fa_vals.append(100.0*(base["dev"][dev]["med"]-a["dev"][dev]["med"])/base["dev"][dev]["med"])
        fa_vals.append(100.0*(base["dev"][dev]["mean"]-a["dev"][dev]["mean"])/base["dev"][dev]["mean"])
cls = classify(fa_vals)
meds = fa_vals[::2]
marginal = any(abs(v-5.0) <= 0.5 for v in meds)
if marginal and cls != "NO-DATA": cls += " | MARGINAL (median within 0.5pp of line)"
note = "  [F-02: per-round diff incl. fuse columns -- see section 5]" if F02.get("k108_K2_fa") else ""
print(f"    fa        @ 108k : values={['%.2f'%v for v in fa_vals]} -> {cls}{note}")
bands = ["fa@108k"] if "BAND" in cls else []
print("  BAND-RESIDUAL candidates (this window):", bands if bands else "NONE (attribution: W4 adds none; S7-06 residuals unchanged)")

print("\n== 8) fa trend 3 points + desk cross-check (the W4 question: fa ceiling vs the 5% line at 108k) ==")
print("  Recomputed FROM RAW from S7-06 bundle (short/40k) and this window (108k); never summed across")
print("  devices. Desk cross-check (S7-04): FA slice WALL share A770 verify 8.8 -> 35.8 -> 54.0%")
print("  (short/40k/108k). K3 idx_topk: NO-DATA (R3, both ctx, S7-06) -> NOT run in W4; desk-only share.")
tr = {}
for ctx, sfx_base, sfx_fa in (("short","short_base","short_K2_fa"), ("40k","k40_base","k40_K2_fa")):
    tb = load(sfx_base, ctx, None, 0, P7 + "/" + "S7-06")
    tf = load(sfx_fa, ctx, "fa", 32, P7 + "/" + "S7-06")
    if not tb or not tf or not tf.get("dev"):
        print(f"    fa @ {ctx}: S7-06 recompute unavailable"); continue
    for dev in ("0","1"):
        cs = 100.0*(tb["dev"][dev]["med"]-tf["dev"][dev]["med"])/tb["dev"][dev]["med"]
        tr.setdefault(dev, {})[ctx] = cs
arm = DATA.get("k108_K2_fa")
for dev in ("0","1"):
    line = f"    fa dev{dev}({DEVS[dev]:3s}) ceiling:"
    for ctx in ("short","40k"):
        v = tr.get(dev, {}).get(ctx)
        line += f"  {ctx}={v:5.2f}% ->" if v is not None else f"  {ctx}=  n/a ->"
    if arm and arm.get("dev") and dev in arm["dev"] and arm["dev"][dev]["spans"]:
        c108 = 100.0*(base["dev"][dev]["med"]-arm["dev"][dev]["med"])/base["dev"][dev]["med"]
        tr.setdefault(dev, {})["108k"] = c108
        line += f"  108k={c108:5.2f}%"
    else:
        line += "  108k=NOT MEASURABLE"
    print(line)
if all("108k" in tr.get(d, {}) for d in ("0","1")):
    d1 = tr["1"]["108k"] - tr["1"]["40k"]
    trend = "RISES" if d1 > 0 else ("falls" if d1 < 0 else "flat")
    print(f"    trend verdict (arithmetic, no judgement here): fa ceiling 40k -> 108k {trend} further")
    print(f"    (dev1/A770 delta {d1:+.2f}pp; dev0/B60 delta {tr['0']['108k']-tr['0']['40k']:+.2f}pp) --")
    print("    context-monotonicity compare with the desk FA slice-wall curve 8.8 -> 35.8 -> 54.0%.")
print("  Cross-reading (disclosed, no judgement in this script): desk slice-wall 54.0% (A770, census")
print("  attribution) vs measured span-ratio ceiling: same magnitude/direction only if the numbers below")
print("  line up; per S7-06, span-ratio is the conservative operative metric (co-slice/fusion over-")
print("  attribution lives in the desk number, ceiling semantics = plan D4).")

print("\n== 9) disclosures / deviations ==")
print("  - W4 scope = the concrete question 'fa@108k ceiling vs the 5% line' (owner firing ruling).")
print("    K3 idx_topk deliberately NOT retried (plan R3: died during LOAD 2/2 in S7-06; load precedes")
print("    context scaling; retrying would re-hash R3 absent an owner order). K3 stays NO-DATA/desk.")
print("  - k108_warm is NON-measurement (census OFF, JIT/load evidence for the new p007ablate bin at")
print("    108k + zero-output probe). It is NOT in any ceiling arithmetic.")
print("  - Ablated arm model output invalid by design; acceptance values are instrument readings, not")
print("    production values (README/S7-05; owner ruling). Acceptance collapse -> 32 rounds (1 tok/")
print("    round) vs base 12; per-round normalization applied (C2, S7-06 lesson 2).")
print("  - ACCEPTANCE-PATH CONFOUNDER (S7-06 disclosure carried): per-round class deltas base->arm are")
print("    carried by the accept->reject work-path change, NOT by the ablated class alone; absolute")
print("    ceilings vs base carry this common term (same-direction at every ctx; verify-pass shape")
print("    identical -- GDN per-row fingerprint check in section 5).")
print("  - Position lag (plan D4): <= npred/ctx = 32/109158 = 0.03% at 108k -- negligible.")
print("  - Census-ON matched (both sides same window): inflation cancels to first order; residual")
print("    direction conservative (undershoot). Co-dispatch leak / F-02 / F-03 semantics per S7-05")
print("    README + CodeReview #67 (sections 5-6 quantify per arm).")
print("  - Final-round shape: spans head-to-head between existing round heads; no trailing partial")
print("    round used (p006 lesson).")
print("  - Harness caps DECLARED before the window (S7-06 lesson 5, no infinite waits): census-ON row")
print("    stall 600 s kill / silence alert 1800 s / hard kill 2700 s / load wait 24 min.")
print("  - Day-cross drift vs S7-03 (W2, census2 build): reported in section 3 with p006 precedent")
print("    band +0.05..0.27%; base arm also content_sha256-identical to W2 -> ablate bin with")
print("    P007_ABLATE unset is behaviorally the census2 build (OFF-completely-inactive field closure).")
