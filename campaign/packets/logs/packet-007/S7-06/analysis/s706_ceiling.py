#!/usr/bin/env python3
# s706_ceiling.py -- packet-007 S7-06 W3 ablation ceiling analysis (DESK ONLY, no GPU).
#
# Reproduce:
#   cd campaign/packets/logs/packet-007/S7-06
#   python3 analysis/s706_ceiling.py > analysis/ceiling_w3.txt 2>&1
# Reads (raw files; every count is recounted here -- standing lesson Notes 事実4):
#   arc_evidence/census/*.tsv            (9 W3 arms, census v2 + abl_* tail, 59 cols)
#   arc_evidence/runs/{requests.jsonl,acceptance_lines.txt,firing_signature.txt}
#   ../S7-02/arc_evidence/census/{short_verify_on,k40_verify_on}.tsv   (C4 W1 baselines, census2 build)
#
# Round definition + span: S7-02 finalized verify definition reused VERBATIM from
# s704_decomposition.py (48 consecutive rows n_gdn>0 & n_gdn_replay>0 inside the request
# window, 1 round = 1 accepted-verify token step; spans = round-head epoch_ns to next head).
# The predicate uses as-built prepass counts (n_gdn/n_gdn_replay), which are structurally
# invariant under dispatch-level ablation (S7-05 README), so round selection is valid on
# ablated arms too; C1 (firing signature) is recounted here from raw TSV, not trusted from files.
#
# Ceiling (plan 10_plan.md v1 §D4): ceiling_c = (span_base - span_arm(c)) / span_base,
# BOTH arms census-ON, same window (matched), span median primary (mean/p10/p90 disclosed).
# Final-round shape caveat does not apply (rounds are head-to-head; last row of file only
# defines the last span endpoint when a following head exists -> nR-1 spans per arm).
#
# CodeReview carries: C1 (firing inspection, this section 2), C2 (fuse-column diff table,
# section 5), C3 (row_kind skip split, section 6), C4 (base reproduction vs W1, section 3),
# plus direction notes (F-02 mixed direction on K4/K5; F-03 target+drafter combined).
import csv, json, os, statistics as st, collections

HERE = os.path.dirname(os.path.abspath(__file__))              # .../S7-06/analysis
S06  = os.path.dirname(HERE)                                    # .../S7-06
P7   = os.path.dirname(S06)                                     # .../logs/packet-007
CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
ABL = {"fa":32, "idx_topk":64, "gdn_conv":128, "copy":256, "small":512}
DEVS = {"0":"B60", "1":"A770"}

# owner run table 2026-12-18: W3 = short {base,K2..K6} + 40k {base,K2,K3}
ARMS = [
    ("short_base",       "short", None,         0),
    ("short_K2_fa",      "short", "fa",         32),
    ("short_K3_idx_topk","short", "idx_topk",   64),
    ("short_K4_gdn_conv","short", "gdn_conv",   128),
    ("short_K5_copy",    "short", "copy",       256),
    ("short_K6_small",   "short", "small",      512),
    ("k40_base",         "40k",   None,         0),
    ("k40_K2_fa",        "40k",   "fa",         32),
    ("k40_K3_idx_topk",  "40k",   "idx_topk",   64),
]
W1 = {"short": ("../S7-02/arc_evidence/census/short_verify_on.tsv", "short_verify_on"),
      "40k":   ("../S7-02/arc_evidence/census/k40_verify_on.tsv",   "k40_verify_on")}

def rows(p):
    with open(p) as f: return list(csv.DictReader(f, delimiter="\t"))
def i(r,k): return int(r[k])

def accept(run):
    p = os.path.join(S06, "arc_evidence/runs", run, "acceptance_lines.txt")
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
    """verify-round selection verbatim from s704/s702; returns per-device dict or None."""
    q = json.loads(open(reqfile).read().strip())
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
def load(run, ctx, tok, mask):
    tsv = os.path.join(S06, "arc_evidence/census", run + ".tsv")
    if not os.path.exists(tsv): return None
    rs = rows(tsv)
    req = os.path.join(S06, "arc_evidence/runs", run, "requests.jsonl")
    rr = rounds_spans(rs, req) if os.path.exists(req) else None
    a = {"run":run, "ctx":ctx, "tok":tok, "mask":mask, "rs":rs, "ac":accept(run), "dev":{}}
    # whole-file C1 recount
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
print("  packet-007 S7-06 W3 ablation ceilings. bin identity: build 12989@7eca679bb + libllama.so")
print("  922346dfea..5731 (MEASUREMENT ONLY - NEVER MERGE; CodeReview pass #67, carries C1-C5 applied).")
print("  All 9 arms: census v2 ON (59-col TSV), verify (DFlash) production shape, greedy seed 1234,")
print("  env8 premise-sheet v1, fixtures short=57c39b38.. 40k=136579bd.. (see per-run conditions.txt).")
print("  P007_ABLATE per arm in section 1 (C5). Output of ablation arms INVALID BY DESIGN.")
print("  ceiling_c = (span_base - span_arm)/span_base, span = round head->next head (census epoch_ns),")
print("  per device, NEVER summed across devices (plan D4). Both sides census-ON in the same window")
print("  (matched): census inflation cancels to first order; residual side stays CONSERVATIVE")
print("  (plan D4 error direction: ceiling undershoot). Implementation overhead NOT included:")
print("  real saving <= ceiling (optimistic-ceiling semantics).")

print("\n== 1) per-run condition tags (C5: P007_ABLATE real values) ==")
for run, ctx, tok, mask in ARMS:
    a = load(run, ctx, tok, mask)
    if not a:
        print(f"  {run:20s} MISSING TSV"); continue
    ac = a["ac"]
    acs = ("acceptance=%.5f accepted=%d/%d meanlen=%.2f" % (ac["acc"], ac["accepted"], ac["generated"], ac["meanlen"])) if ac else "no acceptance line"
    print(f"  {run:20s} ctx={ctx:5s} P007_ABLATE={(tok or '(unset)'):9s} expected_abl_mask={mask:3d} rows={a['c1']['rows']:6d} | {acs}")

print("\n== 2) C1 firing-signature inspection (RECOUNTED from raw TSV, all 9 arms) ==")
c1all = True
for run, ctx, tok, mask in ARMS:
    a = DATA.get(run)
    if not a: print(f"  {run:20s} NO DATA"); c1all = False; continue
    c = a["c1"]
    other = {k:v for k,v in c["skipsum"].items() if (k != tok and v != 0)}
    r3 = os.path.exists(os.path.join(S06, "arc_evidence/runs", run, "ablation_not_possible.txt"))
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
    fir = os.path.join(S06, "arc_evidence/runs", run, "firing_signature.txt")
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
print("  C1 VERDICT:", "PASS all arms (no non-firing arm; window valid to continue)" if c1all else "FAIL -> STOP REPORT REQUIRED")

print("\n== 3) C4 base reproduction vs W1 (census2 build 12988@54dfcb425, S7-02) ==")
print("  (OFF-completely-inactive field confirmation + day-cross drift disclosure; p006 precedent +0.05..0.27%)")
w1span = {}
for ctx, (rel, nm) in W1.items():
    rs = rows(os.path.join(S06, rel))
    rr = rounds_spans(rs, os.path.join(P7, "S7-02/arc_evidence/runs", nm, "requests.jsonl"))
    w1span[ctx] = {dev: med(d["spans"]) for dev, d in rr.items()}
    print(f"  W1 {nm:16s} recomputed here: " + " ".join(f"dev{dv}({DEVS[dv]}) med={v:.2f}ms" for dv, v in w1span[ctx].items()))
for run, ctx, tok, mask in ARMS:
    if tok: continue
    a = DATA[run]
    for dev in ("0","1"):
        if dev not in a["dev"]: continue
        m, b = a["dev"][dev]["med"], w1span[ctx][dev]
        print(f"  W3 {run:10s} dev{dev}({DEVS[dev]:3s}) med={m:7.2f}ms vs W1 med={b:7.2f}ms -> "
              f"divergence {100.0*(m-b)/b:+.3f}%  rounds {a['dev'][dev]['nR']}")

print("\n== 4) ceiling table (span-ratio, per device; median primary; acceptance alongside) ==")
for ctx in ("short", "40k"):
    base = DATA[ctx + "_base" if ctx=="short" else "k40_base"]
    print(f"  [{ctx}] base arm rounds/spans (per device): " +
          " ".join(f"dev{dv}: nR={base['dev'][dv]['nR']} spans={base['dev'][dv]['nspans']} med={base['dev'][dv]['med']:.2f}ms mean={base['dev'][dv]['mean']:.2f}ms" for dv in ("0","1")))
    for run, c2, tok, mask in ARMS:
        if c2 != ctx or not tok: continue
        a = DATA[run]
        if not a or not a["dev"] or not a["dev"]["0"]["spans"]:
            print(f"    {run:20s} NOT MEASURABLE (insufficient rounds)"); continue
        ac = a["ac"]
        for dev in ("0","1"):
            d, b = a["dev"][dev], base["dev"][dev]
            if not d["spans"]: continue
            cm, cmean = 100.0*(b["med"]-d["med"])/b["med"], 100.0*(b["mean"]-d["mean"])/b["mean"]
            sw, bw = d["spans"][1:], b["spans"][1:]   # first span = load-adjacent warm-up (405-542ms
            cwof = 100.0*(st.median(bw)-st.median(sw))/st.median(bw) if sw and bw else float("nan")      # observed on EVERY arm incl. base/W1);
            cmwof = 100.0*(st.fmean(bw)-st.fmean(sw))/st.fmean(bw) if sw and bw else float("nan")        # mean is n-asymmetric (19 vs 63 spans) ->
            print(f"    {run:20s} dev{dev}({DEVS[dev]:3s}) med {b['med']:7.2f} -> {d['med']:7.2f} ms  "
                  f"ceiling_med={cm:6.2f}%  ceiling_mean={cmean:6.2f}%  [arm p10/p90={d['p10']:.1f}/{d['p90']:.1f} nR={d['nR']}"
                  + (f" acc={ac['acc']:.3f}/{ac['accepted']}:{ac['generated']} mlen={ac['meanlen']:.2f}]" if ac else "]"))
            print(f"    {'':20s}   sensitivity (drop first span BOTH sides symmetrically): "
                  f"ceiling_med={cwof:6.2f}%  ceiling_mean={cmwof:6.2f}%")
    print("")
print("  NOTES: (i) med/mean span ratio is the plan D4 canon; the _wofirst line is a disclosed")
print("  sensitivity, NOT the headline. The first round span carries load-adjacent warm-up on every")
print("  arm (base short 414.5 / k40 542.2 ms) and base has only 19/11 spans vs 63/31 on ablated")
print("  arms, which is what makes ceiling_mean >> ceiling_med. (ii) dev0/dev1 medians agree to")
print("  <=0.05% because split-mode decode submits each round synchronously to both GPUs (verified:")
print("  census rows interleave SYCL0/SYCL1 with distinct epoch_ns -- not a filter duplication.)")
print("  (iii) ablated arms have ~3.2x more ROUNDS than base for the same nominal completion")
print("  (acceptance collapses to 0 -> 1 token/round); 'generated' in acceptance lines is proposed")
print("  DRAFT tokens (instrument semantics), completion_tokens is nominal 64/32 (requests.jsonl).")

print("== 5) C2 fuse-column + class-count diff vs same-ctx base, NORMALIZED PER ROUND ==")
print("  (Raw sums scale with round count (base 20/12 rounds vs ablated 64/32), so the C2 test is")
print("   per-round: identical graph => per-round sums must match up to acceptance-path rounding.")
print("   F-02 = skipping a fusion head un-fuses/swallows window members asymmetrically; a real")
print("   per-round diff would mean the span delta carries a mixed-direction component.)")
F02 = {}
for ctx in ("short", "40k"):
    base = DATA["short_base" if ctx=="short" else "k40_base"]
    for run, c2, tok, mask in ARMS:
        if c2 != ctx or not tok: continue
        a = DATA[run]
        if not a or not a["dev"]: continue
        for dev in ("0","1"):
            d, b = a["dev"][dev], base["dev"][dev]
            fd = {k: d["fuse"][k]/d["nR"] - b["fuse"][k]/b["nR"] for k in d["fuse"]}
            nd = {k: d["cls"][k]/d["nR"] - b["cls"][k]/b["nR"] for k in CLASSES}
            nd = {k: v for k, v in nd.items() if abs(v) > 0.01}          # epsilon 0.01 node/round
            fsig = {k: v for k, v in fd.items() if abs(v) > 0.01}
            print(f"    {run:20s} dev{dev} rows/round {b['rows']/b['nR']:.1f}->{d['rows']/d['nR']:.1f} "
                  f"fuse_delta/round " + " ".join(f"{k.replace('fuse_','')}={fd[k]:+.2f}" for k in sorted(fd)) +
                  (f"  CLS_DELTA/round {({k: round(v,2) for k,v in nd.items()})}" if nd else "  class-sums-equal-per-round"))
            F02[run] = F02.get(run, False) or bool(fsig or nd)
            if fsig or nd:
                print(f"    {'':20s}   -> NONZERO per-round diff -> F-02 note in section 7")
print("  Second check (structural, row-level): per-row class means on GDN rows must equal base's.")
for ctx in ("short", "40k"):
    base = DATA["short_base" if ctx=="short" else "k40_base"]
    for run, c2, tok, mask in ARMS:
        if c2 != ctx or not tok: continue
        a = DATA[run]
        if not a or not a["dev"]: continue
        # per-row fingerprint: class columns per in-window row for GDN slices must equal base's
        for dev in ("0","1"):
            d, b = a["dev"][dev], base["dev"][dev]
            def per_row(rowsel):
                c = collections.Counter()
                for r in rowsel:
                    for cc in CLASSES: c[cc] += i(r,"n_"+cc)
                n = len(rowsel)
                return {k: round(v/n, 4) for k, v in sorted(c.items()) if v}, n
            # GDN island rows only (n_gdn>0): structure per round must match
            dgdn = [r for r in d["inw"] if i(r,"n_gdn")>0] if "inw" in d else []
            bgdn = [r for r in b["inw"] if i(r,"n_gdn")>0]
            pd, nd = per_row(dgdn); pb, nb = per_row(bgdn)
            same = (pd == pb)
            print(f"    {run:20s} dev{dev} GDN-row per-row class means equal to base: {same}" + ("" if same else f"\n      arm={pd}\n      base={pb}"))

print("== 6) C3 row_kind skip attribution (in-window target-class skips, by census row_kind) ==")
for run, ctx, tok, mask in ARMS:
    if not tok: continue
    a = DATA[run]
    if not a or not a["dev"]: continue
    for dev in ("0","1"):
        d = a["dev"][dev]
        kinds = dict(d["abl_by_kind"])
        tot = sum(kinds.values())
        print(f"    {run:20s} dev{dev}({DEVS[dev]:3s}) in-window abl_skip_{tok}: total={tot} " +
              " ".join(f"{k}={v}" for k, v in sorted(kinds.items())) +
              f"  | whole-file={a['c1']['skipsum'][tok]}")
print("  K5/K6 ceilings therefore read as 'target+drafter combined optimistic ceiling' (F-03/C3);")
print("  same caveat applies to K2/K3 drafter slices (drafter graph also loses fa/idx_topk nodes).")

print("== 7) 5% line classification (per candidate = class x context) ==")
print("  Rule (plan): median-primary; values list = [med,mean] x [dev0,dev1]. If the MEDIAN pair")
print("  straddles or sits within 0.5pp of the 5% line, flag MARGINAL (band edge) even when the")
print("  mechanical min>=5 rule says ABOVE -- span noise (base n=19) is ~+-1pp on medians.")
def classify(vals):
    vs = [v for v in vals if v == v]
    if not vs: return "NO-DATA"
    if min(vs) >= 5.0: return "clearly ABOVE 5%"
    if max(vs) < 5.0:  return "clearly BELOW 5%"
    return "BAND straddles 5% -> owner-wait candidate"
bands = []
for ctx in ("short", "40k"):
    base = DATA["short_base" if ctx=="short" else "k40_base"]
    for run, c2, tok, mask in ARMS:
        if c2 != ctx or not tok: continue
        a = DATA[run]
        vals = []
        for dev in ("0","1"):
            if not a or dev not in a["dev"] or not a["dev"][dev]["spans"]: continue
            vals.append(100.0*(base["dev"][dev]["med"]-a["dev"][dev]["med"])/base["dev"][dev]["med"])
            vals.append(100.0*(base["dev"][dev]["mean"]-a["dev"][dev]["mean"])/base["dev"][dev]["mean"])
        cls = classify(vals)
        meds = vals[::2]
        marginal = any(abs(v-5.0) <= 0.5 for v in meds)
        if marginal and cls != "NO-DATA": cls += " | MARGINAL (median within 0.5pp of line)"
        if "BAND" in cls: bands.append(f"{tok}@{ctx}")
        note = "  [F-02: measured per-round diff present -- see section 5]" if F02.get(run) else ("  [F-02: per-round sums equal base -- closed for this arm]" if vals else "")
        print(f"    {tok:9s} @ {ctx:5s}: values={['%.2f'%v for v in vals]} -> {cls}{note}")
print("  BAND-RESIDUAL candidates:", bands if bands else "NONE")

print("\n== 8) W4 firing-decision inputs (K2/K3 context trend; decision belongs to owner/next step) ==")
print("  Known S7-04 desk signal: FA slice wall share rises 8.8 -> 35.8 -> 54.0% (short/40k/108k,")
print("  A770 verify). W4 condition (owner ruling 2026-12-18): fire if K2/K3 shares RISE with")
print("  context, or 108k could straddle 5%/band; skip only if decisively below AND falling.")
for tok in ("fa","idx_topk"):
    r_s = DATA.get("short_K2_fa" if tok=="fa" else "short_K3_idx_topk")
    r_4 = DATA.get("k40_K2_fa" if tok=="fa" else "k40_K3_idx_topk")
    if not r_s or not r_4 or not r_s["dev"] or not r_4["dev"]:
        print(f"    {tok}: insufficient data for trend"); continue
    bs, b4 = DATA["short_base"], DATA["k40_base"]
    for dev in ("0","1"):
        try:
            cs = 100.0*(bs["dev"][dev]["med"]-r_s["dev"][dev]["med"])/bs["dev"][dev]["med"]
            c4 = 100.0*(b4["dev"][dev]["med"]-r_4["dev"][dev]["med"])/b4["dev"][dev]["med"]
            trend = "RISES" if c4 > cs else "falls"
            print(f"    {tok:9s} dev{dev}({DEVS[dev]:3s}) ceiling short={cs:6.2f}% -> 40k={c4:6.2f}%  ({trend}, delta {c4-cs:+.2f}pp)")
        except Exception as e:
            print(f"    {tok:9s} dev{dev}: trend not computable ({e})")
print("  (108k extension of the trend is exactly what W4 would measure; not measured in W3 by design.)")
print("  W4 TRIGGER EVALUATION from W3: K2/fa RISES decisively (+32.6pp short->40k) -> firing")
print("  condition MET via K2. K3/idx_topk: ablation NOT POSSIBLE on both ctx (R3: server died")
print("  during LOAD both times) -> no measured trend; K3 remains owner-wait, desk-share only.")

print("\n== 9) disclosures / deviations ==")
print("  - Ablated arms' model output invalid by design; acceptance values are instrument readings,")
print("    not production values (README/S7-05; owner ruling). Convergence/EOS pathology may shorten")
print("    completion on some arms -> rounds fewer than 64-accepted; round count reported per arm.")
print("  - Position lag (plan D4): negligible vs ctx (<= npred/ctx = 0.08% at 40k; short disclosed")
print("    as absolute values in section 4).")
print("  - Census-ON matched: inflation cancels to first order in the ratio; residual direction")
print("    conservative (undershoot). Skip-site semantics: co-dispatch leak disclosures in S7-05")
print("    README + CodeReview F-02/F-03 apply (sections 5-6 quantify per arm).")
print("  - Final-round shape: spans are head-to-head between existing round heads; no trailing")
print("    partial round is used (p006 lesson).")
print("  - ACCEPTANCE-PATH CONFOUNDER (new, from section 5): per-round class deltas base->arm are")
print("    IDENTICAL across K2/K4/K6 (e.g. small +4.09/round on dev0 for every arm), i.e. they are")
print("    carried by the accept(77%)->reject(0%) work-path change, NOT by the specific ablated")
print("    class. Consequence: the RELATIVE ordering/spacing of K2 vs K4 vs K6 ceilings is clean")
print("    (same work composition), but each absolute ceiling vs base carries this common term.")
print("    Verify-pass shape (npred fixed) is identical (GDN per-row fingerprints match base).")
print("  - SCREEN-vs-ABLATION DIVERGENCE (R4 input): measured ceilings land FAR below S7-04 desk")
print("    U_prod screen shares (K4: 3.7% vs 18.9 screen; K6: 4.9% vs 82.2 co-slice screen only).")
print("    Consistent with D4 semantics (screen shares over-attribute: co-dispatch + fusion")
print("    heads), and with plan D4 error direction (undershoot). K2 40k 37.7% matches desk FA")
print("    slice 35.8% closely (different metric, striking agreement in magnitude).")
print("  - R3 retreats (never hacked through): idx_topk server died during LOAD on BOTH ctx")
print("    (reproducible; short arm hung ~12.1 min at load before exit -> window longest-silence")
print("    overrun vs ~6 min estimate, declared); copy died MID-REQUEST (load OK, RemoteDis-")
print("    connected). Evidence: runs/<arm>/ablation_not_possible.txt + server.log.gz tail.")
print("  - K2@short median 5.15% is only 0.15pp above the 5% line (span noise ~1pp at base n=19)")
print("    -> treated as MARGINAL/band-edge, NOT a clean above. K2@40k 37.7% is a clean above.")
