#!/usr/bin/env python3
# s909d_ceiling.py -- packet-009 S9-09d W5 ablation ceiling analysis fa@108k (DESK ONLY, no GPU).
#
# ALGORITHM COMPATIBILITY DECLARATION (dispatch: "ceiling = S7-06/S9-09b 同一算法"):
#   round selection + span + ceiling formulas are the s706_ceiling.py functions (via s909b_ceiling.py,
#   itself s704/s702 canon) REUSED VERBATIM: rounds = 48 consecutive per-device rows with n_gdn>0 AND
#   n_gdn_replay>0 inside the request window [t0+prompt_ms-1s, t0+wall_s+1s] (prepass counts,
#   structurally invariant under dispatch-level ablation); span = round-head epoch_ns -> next head;
#   ceiling = (span_base - span_arm)/span_base per device, BOTH arms census-ON in the SAME window
#   (matched), median primary (mean + drop-first-span sensitivity disclosed). Raw recount law: every
#   count below is recomputed from the raw TSVs (standing lesson). W5 vs W4 deltas are inputs only
#   (108k fixture, 2-arm table, continuity leg = S9-07 W3_d_k108 instead of W2).
#   Rows with abl_skip_fa>0 are read as non-FA (they carry prepass n_fa counts, and host_us_fa drops
#   BY DESIGN -- that drop IS the ablated cost); round normalization = row_kind==target AND n_gdn==1
#   AND n_gdn_replay==1 AND gdn_tokens_max<=4 (QMAX=4 verify fingerprint).
#
# Reproduce:
#   cd campaign/packets/logs/packet-009/S9-09d
#   python3 analysis/s909d_ceiling.py > analysis/ceiling_w5.txt 2>&1
#   python3 analysis/s909d_ceiling.py --smoke-w3     (pre-window continuity smoke on S9-07 raw)
# Reads (raw):
#   arc_evidence/census/W5_*-*.tsv                  (b_k108 53-col base, fa_k108 59-col armed)
#   arc_evidence/runs/<run>/{requests.jsonl,acceptance_lines.txt,firing_signature.txt,...}
#   arc_evidence/canon53-w2-header.txt              (53-col canon == W2 canon BYTES)
#   ../../S9-07/arc_evidence/{census/W3_d_k108-*.tsv,runs/W3_d_k108/requests.jsonl}  (continuity)
import csv, glob, json, os, statistics as st, collections, sys

HERE = os.path.dirname(os.path.abspath(__file__))              # .../S9-09d/analysis
S09  = os.path.dirname(HERE)                                   # .../S9-09d
P9   = os.path.dirname(os.path.dirname(S09))                   # .../logs
S07  = os.path.join(P9, "packet-009", "S9-07", "arc_evidence") # W3 continuity source (108k)
CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
ABL = {"fa":32, "idx_topk":64, "gdn_conv":128, "copy":256, "small":512}
DEVS = {"0":"B60", "1":"A770"}
SHA_K108 = "a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72"
# W4 measured ceilings (same algorithm, same bin; for the gradient line -- s909b committed output):
W4_FA_SHORT, W4_FA_K40 = 5.04, 15.23

ARMS = [
    ("W5_b_k108",  "108k", None, 0,  "base", "D2 canon 108k HARD + matched-base leg"),
    ("W5_fa_k108", "108k", "fa", 32, "abl",  "PRIMARY GATE arm fa@108k (S9-09c FIRE)"),
]

def census_of(run, root=None):
    root = root or os.path.join(S09, "arc_evidence")
    hits = sorted(glob.glob(os.path.join(root, "census", run + "-*.tsv")))
    return hits[0] if hits else None

def rows(p):
    with open(p) as f: return list(csv.DictReader(f, delimiter="\t"))
def i(r,k): return int(r[k])

def accept(run):
    p = os.path.join(S09, "arc_evidence/runs", run, "acceptance_lines.txt")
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
    """verify-round selection VERBATIM from s706_ceiling.py (s704/s702 canon; == s909b_ceiling.py)."""
    q = json.loads(open(reqfile).read().strip())
    if "error" in q or "prompt_ms" not in q:
        return None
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
        out[dev] = dict(nR=nR, nspans=len(spans), inw=inw, spans=spans, win=win, q=q)
    return out

def med(xs): return st.median(xs) if xs else float("nan")

# ---- pre-window continuity smoke (S7-07 lesson: smoke the analyzer on real data first) ----
if "--smoke-w3" in sys.argv:
    tsv = census_of("W3_d_k108", root=S07)
    rr = rounds_spans(rows(tsv), os.path.join(S07, "runs", "W3_d_k108", "requests.jsonl"))
    print("SMOKE-W3 (s909d rounds_spans on S9-07 W3_d_k108 raw; expect nR=12, med ~= 179.3 ms):")
    for dev, d in rr.items():
        print(f"  dev{dev}({DEVS[dev]:3s}) nR={d['nR']} spans={d['nspans']} med={med(d['spans']):.2f} ms "
              f"mean={st.fmean(d['spans']):.2f} ms  (S9-07 reported 12 rounds / 179.3 ms)")
    sys.exit(0)

DATA = {}
def load(run, ctx, tok, mask, kind, role):
    tsv = census_of(run)
    a = {"run":run, "ctx":ctx, "tok":tok, "mask":mask, "kind":kind, "role":role,
         "tsv":tsv, "rs":[], "ac":None, "dev":{}}
    if not tsv: return None
    rs = rows(tsv)
    a["rs"] = rs
    req = os.path.join(S09, "arc_evidence/runs", run, "requests.jsonl")
    rr = rounds_spans(rs, req) if os.path.exists(req) else None
    a["ac"] = accept(run)
    has_abl = "abl_mask" in rs[0]
    a["c1"] = dict(rows=len(rs), cols={len(r) for r in rs}, has_abl=has_abl,
                   mask_ok=(all(int(r["abl_mask"])==mask for r in rs) if has_abl else None),
                   skipsum=({c: sum(int(r["abl_skip_"+c]) for r in rs) for c in ABL} if has_abl else {}),
                   covgap=sum(abs(i(r,"cov_gap")) for r in rs),
                   cov_ok=all(sum(i(r,"n_"+c) for c in CLASSES)==i(r,"n_computed") for r in rs))
    if rr:
        for dev,d in rr.items():
            inw = d["inw"]
            fp = all(r["row_kind"]=="target" and i(r,"n_gdn")==1 and i(r,"n_gdn_replay")==1
                     and i(r,"gdn_tokens_max")<=4 for r in d["win"])
            e = dict(nR=d["nR"], nspans=d["nspans"], spans=d["spans"], inw=inw, q=d["q"],
                     fp=fp, gtm_hist=dict(collections.Counter(i(r,"gdn_tokens_max") for r in d["win"])),
                     med=med(d["spans"]), mean=(st.fmean(d["spans"]) if d["spans"] else float("nan")),
                     p10=(st.quantiles(d["spans"], n=10)[0] if len(d["spans"])>=10 else float("nan")),
                     p90=(st.quantiles(d["spans"], n=10)[8] if len(d["spans"])>=10 else float("nan")),
                     cls={c: sum(i(r,"n_"+c) for r in inw) for c in CLASSES},
                     fa_host_us=sum(i(r,"host_us_fa") for r in inw),
                     fuse={c: sum(i(r,c) for r in inw) for c in ("fuse_alpha","fuse_convwin","fuse_gdn_cache","fuse_unary_mul")},
                     abl_inw=({c: sum(int(r["abl_skip_"+c]) for r in inw) for c in ABL} if has_abl else {}),
                     abl_by_kind=collections.Counter(),
                     rows=len(inw))
            if has_abl:
                for r in inw:
                    if tok: e["abl_by_kind"][r["row_kind"]] += i(r,"abl_skip_"+tok)
            a["dev"][dev] = e
    DATA[run] = a
    return a

print("== 0) header / conditions / identity ==")
print("  packet-009 S9-09d W5 ablation ceiling fa@108k (GATE arm per S9-09c FIRE, w5_decision.md).")
print("  Instrument: Arc p009-ablate@98dc8b9aed54 (parent 2449a2a23 = p009-probe) -- MEASUREMENT ONLY /")
print("  NEVER MERGE; CR-S9-09C verdict=PASS; bin IDENTICAL to W4 (ZERO code change; only wrapper")
print("  transport constants added).")
print("  bin identity 5-sha: llama-server 3a4266ff19c1.. / libllama c5a7e9ebd425.. / libllama-common")
print("  c7b7508aaec7.. / libggml e9e8ebd451e6.. / libggml-sycl f7cc82b0c2be..62e85; --version")
print("  12991@2449a2a23 NON-discriminating (sha is the only discriminator; 5-point re-hashed at")
print("  window head, per arm head, window tail -- see timeline/snapshots).")
print("  Env: env9 production premise (QMAX=4 etc.) per-command; abl arm adds P009_ABLATE=fa;")
print("  P009_SKIP removed BY NAME (advisory C2); census path NEW per run. Ablate output INVALID BY")
print("  DESIGN (greedy record only). Base arm carries NO P009_* -> 53-col census byte-identical to")
print("  W2 canon (checked in section 2) + greedy D2 HARD (a2433232.., S9-07-corrected canon).")
print("  ceiling_c = (span_base - span_arm)/span_base; span = round head->next head (census epoch_ns);")
print("  per device, NEVER summed across devices. Both sides census-ON same window (matched).")
print("  Algorithm = s706/s909b VERBATIM -> directly comparable with the W4 table (5.04 short /")
print("  15.23 40k) and with the S9-09c scale estimate (~13-20% territory).")
print("  Rows with abl_skip_fa>0 are read as NON-FA for probe-column purposes (C1 caveat); their")
print("  host_us_fa DROP is the ablated cost itself, not a coverage failure. n_*/cov_gap stay prepass.")

print("\n== 1) per-run condition tags + acceptance (recomputed from files) ==")
for run, ctx, tok, mask, kind, role in ARMS:
    a = load(run, ctx, tok, mask, kind, role)
    if not a: print(f"  {run:12s} MISSING"); continue
    ac = a["ac"]
    acs = ("acceptance=%.5f accepted=%d/%d meanlen=%.2f" % (ac["acc"], ac["accepted"], ac["generated"], ac["meanlen"])) if ac else "no acceptance line"
    nq = None
    req = os.path.join(S09, "arc_evidence/runs", run, "requests.jsonl")
    if os.path.exists(req):
        q = json.loads(open(req).read().strip())
        nq = q.get("completion_tokens")
    print(f"  {run:12s} ctx={ctx:5s} kind={kind:4s} P009_ABLATE={(tok or '(unset)'):6s} rows={(a['c1']['rows'] if a['rs'] else 0):6d} completion_tokens={nq} | {acs} | role: {role}")

print("\n== 2) firing / inertness audit RECOMPUTED from raw TSV (CR-S9-09C C1 AND-formula;"
      " independent 2nd computation vs in-run firing_signature.txt) ==")
canon53 = open(os.path.join(S09, "arc_evidence/canon53-w2-header.txt")).read()
c1all = True
for run, ctx, tok, mask, kind, role in ARMS:
    a = DATA.get(run)
    if not a: print(f"  {run:12s} NO DATA"); c1all = False; continue
    c = a["c1"]
    if kind == "base":
        hdr = open(a["tsv"]).readline()
        hdr_ok = hdr == canon53
        armed_p = os.path.join(S09, "arc_evidence/runs", run, "armed_banner_scan.txt")
        armed = open(armed_p).read() if os.path.exists(armed_p) else "?"
        armed0 = "ablate_armed_banner_lines=0" in armed
        ok = c["cols"] == {53} and hdr_ok and armed0 and c["covgap"] == 0 and c["cov_ok"]
        c1all &= ok
        print(f"  {run:12s} PASS-BASE {'OK' if ok else 'FAIL'} cols={{53}}={c['cols']=={53}} header_vs_W2_canon={'BYTE-MATCH' if hdr_ok else 'MISMATCH'} armed_banner_0={armed0} cov_gap={c['covgap']} cov_ok={c['cov_ok']}")
        continue
    first_idx = next((k for k, r in enumerate(a["rs"]) if int(r["n_idx_topk"]) > 0), None)
    pre_skips = sum(int(a["rs"][k]["abl_skip_fa"]) for k in range(first_idx)) if first_idx else 0
    idx_kind = a["rs"][first_idx]["row_kind"] if first_idx is not None else "NO-IDX-ROW"
    idx_seq  = int(a["rs"][first_idx]["seq"]) if first_idx is not None else -1
    fire_rows = sum(1 for r in a["rs"] if int(r["abl_mask"]) == 32 and int(r["abl_skip_fa"]) > 0)
    other = {k: v for k, v in c["skipsum"].items() if (k != tok and v != 0)}
    ok = (c["mask_ok"] and fire_rows >= 1 and not other and c["covgap"] == 0 and c["cov_ok"]
          and c["cols"] == {59} and first_idx is not None and pre_skips == 0
          and idx_kind == "target" and idx_seq >= 12)
    c1all &= ok
    armed_p = os.path.join(S09, "arc_evidence/runs", run, "armed_banner_scan.txt")
    armed = open(armed_p).read().strip().splitlines()[0] if os.path.exists(armed_p) else "?"
    print(f"  {run:12s} {'PASS-FIRING' if ok else 'FAIL'} mask_ok={c['mask_ok']} fire_rows={fire_rows} "
          f"first_idx(index={first_idx},seq={idx_seq},kind={idx_kind}) pre-B1_skip_fa={pre_skips} "
          f"cov_gap={c['covgap']} cov_ok={c['cov_ok']} cols={sorted(c['cols'])} foreign={other or '{}'} | {armed} (corroboration)")
    print(f"  {'':12s}   abl_skip whole-file: " + " ".join(f"{k}={v}" for k, v in c["skipsum"].items()))
print("  AUDIT VERDICT:", "PASS all arms (firing AND-formula + arming + inertness; window valid)" if c1all else "FAIL -> STOP REPORT REQUIRED")

print("\n== 3) D2 canon re-proof + base reproduction vs S9-07 W3 canon (matched-continuity) ==")
req = os.path.join(S09, "arc_evidence/runs", "W5_b_k108", "requests.jsonl")
q = json.loads(open(req).read().strip())
print(f"  {'W5_b_k108':12s} greedy content_sha256 == S7 genealogy (a2433232.. HARD): "
      f"{'MATCH' if q['content_sha256']==SHA_K108 else 'MISMATCH'}")
abl = DATA["W5_fa_k108"]
print(f"  {'W5_fa_k108':12s} greedy recorded (INVALID by design): {abl['dev'] and abl['dev']['0']['q']['content_sha256']}")
w3 = glob.glob(os.path.join(S07, "census/W3_d_k108-*.tsv"))[0]
rr3 = rounds_spans(rows(w3), os.path.join(S07, "runs", "W3_d_k108", "requests.jsonl"))
print("  W3 canon W3_d_k108 recomputed HERE (same rounds_spans): " + " ".join(
    f"dev{dv}({DEVS[dv]}) med={med(d['spans']):.2f}ms nR={d['nR']}" for dv, d in rr3.items())
    + "  (S9-07 reported 179.3 ms / 12 rounds)")
for dev in ("0","1"):
    m, b = DATA["W5_b_k108"]["dev"][dev]["med"], med(rr3[dev]["spans"])
    print(f"  {'W5_b_k108':12s} dev{dev}({DEVS[dev]:3s}) med={m:7.2f}ms vs W3 {b:7.2f}ms -> day-cross divergence {100.0*(m-b)/b:+.3f}%  rounds={DATA['W5_b_k108']['dev'][dev]['nR']}")

print("\n== 4) ceiling table (span-ratio, per device; median primary; matched census-ON same window) ==")
base = DATA["W5_b_k108"]
print("  [108k] base W5_b_k108 per device: " + " ".join(
    f"dev{dv}: nR={base['dev'][dv]['nR']} spans={base['dev'][dv]['nspans']} med={base['dev'][dv]['med']:.2f}ms mean={base['dev'][dv]['mean']:.2f}ms" for dv in ("0","1")))
for run, ctx, tok, mask, kind, role in ARMS:
    if kind != "abl": continue
    a = DATA[run]
    if not a or not a["dev"] or not a["dev"]["0"]["spans"]:
        print(f"    {run:12s} NOT MEASURABLE (insufficient rounds)"); continue
    ac = a["ac"]
    for dev in ("0","1"):
        d, b = a["dev"][dev], base["dev"][dev]
        if not d["spans"]: continue
        cm, cmean = 100.0*(b["med"]-d["med"])/b["med"], 100.0*(b["mean"]-d["mean"])/b["mean"]
        sw, bw = d["spans"][1:], b["spans"][1:]   # drop first span BOTH sides symmetrically (warm-up)
        cwof = 100.0*(st.median(bw)-st.median(sw))/st.median(bw) if sw and bw else float("nan")
        cmwof = 100.0*(st.fmean(bw)-st.fmean(sw))/st.fmean(bw) if sw and bw else float("nan")
        print(f"    {run:12s} dev{dev}({DEVS[dev]:3s}) med {b['med']:7.2f} -> {d['med']:7.2f} ms  "
              f"ceiling_med={cm:6.2f}%  ceiling_mean={cmean:6.2f}%  [arm p10/p90={d['p10']:.1f}/{d['p90']:.1f} nR={d['nR']}"
              + (f" acc={ac['acc']:.3f}/{ac['accepted']}:{ac['generated']} mlen={ac['meanlen']:.2f}]" if ac else "]"))
        print(f"    {'':12s}   sensitivity (drop first span BOTH sides): ceiling_med={cwof:6.2f}%  ceiling_mean={cmwof:6.2f}%")
        print(f"    {'':12s}   FA host slice in-window (context): base {b['fa_host_us']/b['nR']/1e3:7.2f} ms/R -> arm {d['fa_host_us']/d['nR']/1e3:7.2f} ms/R (ablated cost shows HERE; prepass n_fa unchanged)")

print("== 5) rounds / coverage inspection (raw recount) ==")
print("  fingerprint (QMAX=4 verify shape): every round row row_kind==target AND n_gdn==1 AND")
print("  n_gdn_replay==1 AND gdn_tokens_max<=4; 48-alignment asserted by construction; coverage:")
print("  cov_gap=0 per row AND sum(class counts)==n_computed per row (whole file).")
for run, ctx, tok, mask, kind, role in ARMS:
    a = DATA[run]
    if not a: continue
    for dev in ("0","1"):
        d = a["dev"].get(dev)
        if not d: continue
        acc_r = None
        if a["ac"] and d["q"].get("completion_tokens") is not None:
            acc_r = d["q"]["completion_tokens"] - a["ac"]["accepted"]
        print(f"  {run:12s} dev{dev} rounds={d['nR']:3d} spans={d['nspans']:3d} fp_rows={d['fp']} gtm={d['gtm_hist']} "
              f"acc-derived_rounds={acc_r} ({'MATCH' if acc_r == d['nR'] else 'n/a-or-diff'}) "
              f"cov_gap_sum={a['c1']['covgap']} cov_ok={a['c1']['cov_ok']}")

print("\n== 6) row_kind skip attribution (in-window abl_skip_fa by census row_kind; whole-file too) ==")
for run, ctx, tok, mask, kind, role in ARMS:
    if kind != "abl": continue
    a = DATA[run]
    if not a or not a["dev"]: continue
    for dev in ("0","1"):
        d = a["dev"][dev]
        kinds = dict(d["abl_by_kind"]); tot = sum(kinds.values())
        print(f"  {run:12s} dev{dev}({DEVS[dev]:3s}) in-window abl_skip_fa: total={tot} " +
              " ".join(f"{k}={v}" for k, v in sorted(kinds.items())) +
              f"  | whole-file={a['c1']['skipsum']['fa']}")
print("  (target+drafter combined reading caveat inherited from S7-06 F-03: the drafter graph also")
print("   loses fa nodes after B1 arming; ceiling = optimistic ceiling of the class at this site.)")

print("\n== 7) per-round diff vs base (F-02 mixed-direction screen; s706 C2 method) ==")
F02 = {}
for run, ctx, tok, mask, kind, role in ARMS:
    if kind != "abl": continue
    a = DATA[run]
    if not a or not a["dev"]: continue
    for dev in ("0","1"):
        d, b = a["dev"][dev], base["dev"][dev]
        fd = {k: d["fuse"][k]/d["nR"] - b["fuse"][k]/b["nR"] for k in d["fuse"]}
        nd = {k: d["cls"][k]/d["nR"] - b["cls"][k]/b["nR"] for k in CLASSES}
        nd = {k: v for k, v in nd.items() if abs(v) > 0.01}
        fsig = {k: v for k, v in fd.items() if abs(v) > 0.01}
        F02[run] = F02.get(run, False) or bool(fsig or nd)
        print(f"  {run:12s} dev{dev} fuse_delta/round " + " ".join(f"{k.replace('fuse_','')}={fd[k]:+.2f}" for k in sorted(fd)) +
              (("  CLS_DELTA/round " + str({k: round(v,2) for k,v in nd.items()})) if nd else "  class-sums-equal-per-round"))
print("  NOTE (S7-06 carry): base->ablate per-round class deltas are carried by the accept->reject")
print("  WORK-PATH change, not by the ablated class; relative comparisons stay clean,")
print("  absolute ceilings carry this common term (disclosed, direction unstatable).")

print("\n== 8) 5% line classification (GATE arm fa@108k; ±0.5pp band rule; S9-09b precedent handling) ==")
def classify(vals):
    vs = [v for v in vals if v == v]
    if not vs: return "NO-DATA"
    if min(vs) >= 5.0: return "clearly ABOVE 5%"
    if max(vs) < 5.0:  return "clearly BELOW 5%"
    return "BAND straddles 5% -> STOP conclusions, session report, owner-wait"
for run, ctx, tok, mask, kind, role in ARMS:
    if kind != "abl": continue
    a = DATA[run]
    vals = []
    for dev in ("0","1"):
        if not a or dev not in a["dev"] or not a["dev"][dev]["spans"]: continue
        vals.append(100.0*(base["dev"][dev]["med"]-a["dev"][dev]["med"])/base["dev"][dev]["med"])
        vals.append(100.0*(base["dev"][dev]["mean"]-a["dev"][dev]["mean"])/base["dev"][dev]["mean"])
    cls = classify(vals)
    meds = vals[::2]
    if any(abs(v-5.0) <= 0.5 for v in meds) and cls != "NO-DATA": cls += " | MARGINAL (median within 0.5pp of line)"
    print(f"    {tok}@{ctx}: values={['%.2f'%v for v in vals]} -> {cls}")
    print(f"    {'':17s} status: GATE arm (S9-09c FIRE). Band-crossing (median within ±0.5pp of 5%) ->"
          " measurement completes, STOP further conclusions -> session report -> owner-wait.")

print("\n== 9) cross-check vs S9-09c scale estimate + fa gradient (result-009 射程3 input) ==")
print("  S9-09c declared residence (PRE_DECLARATION, before window): ~13-20% territory")
print("    (over-attribution-corrected U_prod(fa@108k)=24.7% x 0.651 ~= 16%; raw W3 share x 0.651 = 13.31%;")
print("    W4 measured gradient 5.04 short -> 15.23 40k).")
for run, ctx, tok, mask, kind, role in ARMS:
    if kind != "abl": continue
    a = DATA[run]
    for dev in ("0","1"):
        cm = 100.0*(base["dev"][dev]["med"]-a["dev"][dev]["med"])/base["dev"][dev]["med"]
        print(f"    dev{dev}({DEVS[dev]:3s}) fa ceiling gradient: short={W4_FA_SHORT:6.2f}% (W4) -> 40k={W4_FA_K40:6.2f}% (W4) -> 108k={cm:6.2f}% (W5 measured)")
print("    (S7-06 historical, QMAX=49 denominator: 5.15 -> 37.71 -> 60.19; path-tagged, x1.374/x2.176")
print("     denominator shift per S9-08 -- do NOT read across denominators.)")

print("\n== 10) disclosures / deviations ==")
print("  - Ablated arm output INVALID by design; acceptance values are instrument readings.")
print("    completion_tokens nominal 32 verified per arm (requests.jsonl; section 1).")
print("  - ACCEPTANCE-PATH CONFOUNDER (S7-06 §9 carry): see section 7 note; ablated arm has ~2.7x")
print("    rounds for the same nominal completion (acceptance -> 0 -> 1 token/round).")
print("  - C1 caveat (skipped-row probe-column defaults) is structurally MOOT in this window: the")
print("    59-col layout carries NO p008 probe block (probe OFF); n_fa/cov_gap stay prepass-true.")
print("  - Matched census-ON: inflation cancels to first order in the ratio; residual CONSERVATIVE")
print("    (undershoot). Implementation overhead not included: real saving <= ceiling.")
print("  - Base arm instrument-OFF: 53-col census BYTE-identical to W2 canon + greedy D2 MATCH")
print("    (section 2/3) -> inertness transfer from W4 holds (same bin, ZERO code change).")
print("  - JIT deltas recorded per arm with the note 'kernel-cache compilation, not bin drift'")
print("    (CR-S9-09C §4-5; identity = 5-sha re-hash at head/arm/tail).")
print("  - ask-phase rc captured via timeout (no pipe-swallowed rc; W1-stdout lesson: ask output")
print("    captured to ask_out.txt); monitor 30 s census-rows+L0 + vram poller 5 s (S9-07 form)")
print("    -> bounded epoch gap in evidence (R2 in-run health check).")
print("  - R3 protocol: per-arm cap ask 1200 s (ASK_CAP_K108; observed W3 1006.9 s); LOAD cap 24 min")
print("    (observed 14-16 s); LOAD death = STOP (localize census rows vs W3 canon 17,628);")
print("    idx_topk/copy/gdn_conv/small not maskable (rc=134 fail-CLOSED) -> S7-06 death modes")
print("    structurally unreachable (CR §1-④). Retreats, if any, listed in the batch DONE line.")
print("  - QMAX=4 denominator: compare against the S7-06 table only via the S9-08 path proof.")
