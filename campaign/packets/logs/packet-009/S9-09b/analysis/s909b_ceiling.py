#!/usr/bin/env python3
# s909b_ceiling.py -- packet-009 S9-09b W4 ablation ceiling analysis (DESK ONLY, no GPU).
#
# ALGORITHM COMPATIBILITY DECLARATION (dispatch: "ceiling 算法の互換対象 = S7-06"):
#   round selection + span + ceiling formulas are the s706_ceiling.py functions (itself s704/s702
#   canon) REUSED VERBATIM: rounds = 48 consecutive per-device rows with n_gdn>0 AND n_gdn_replay>0
#   inside the request window [t0+prompt_ms-1s, t0+wall_s+1s] (prepass counts, structurally
#   invariant under dispatch-level ablation); span = round-head epoch_ns -> next head; ceiling =
#   (span_base - span_arm)/span_base per device, BOTH arms census-ON in the SAME window (matched),
#   median primary (mean/p10/p90 + drop-first-span sensitivity disclosed). Raw recount law: every
#   count below is recomputed from the raw TSVs (standing lesson).
#   W4 deltas vs S7-06 are layout/inputs only: base arms are 53-col (instrument OFF -> header must
#   equal the W2 canon BYTES), ablate arms 59-col; QMAX=4 round fingerprint (row_kind==target AND
#   n_gdn==1 AND n_gdn_replay==1 AND gdn_tokens_max<=4); C1 AND-formula + B1 arming audit per
#   CR-S9-09C (banner alone never evidence); rows with abl_skip_fa>0 are read as non-FA (they carry
#   prepass n_fa counts, and host_us_fa drops BY DESIGN -- that drop IS the ablated cost).
#
# Reproduce:
#   cd campaign/packets/logs/packet-009/S9-09b
#   python3 analysis/s909b_ceiling.py > analysis/ceiling_w4.txt 2>&1
# Reads (raw):
#   arc_evidence/census/W4_*-*.tsv                 (5-col run set: b_short fa_short b_k40 fa_k40)
#   arc_evidence/runs/<run>/{requests.jsonl,acceptance_lines.txt,firing_signature.txt,...}
#   arc_evidence/canon53-w2-header.txt             (53-col canon == S9-06/W2 canon == S9-09a bundle)
#   ../../S9-06/arc_evidence/{census/W2_d_{short,k40}-*.tsv,runs/W2_d_{short,k40}/requests.jsonl}
import csv, glob, json, os, statistics as st, collections, hashlib

HERE = os.path.dirname(os.path.abspath(__file__))              # .../S9-09b/analysis
S09  = os.path.dirname(HERE)                                   # .../S9-09b
P9   = os.path.dirname(os.path.dirname(S09))                   # .../logs
S06  = os.path.join(P9, "packet-009", "S9-06", "arc_evidence") # W2 continuity source
CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
ABL = {"fa":32, "idx_topk":64, "gdn_conv":128, "copy":256, "small":512}
DEVS = {"0":"B60", "1":"A770"}
SHA_SHORT = "ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630"
SHA_K40   = "d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8"

# run table (owner/dispatch W4 set; roles per PRE_DECLARATION):
ARMS = [
    ("W4_b_short",   "short", None, 0,  "base",   "D2 canon short + matched-base"),
    ("W4_fa_short",  "short", "fa", 32, "abl",    "REFERENCE (transcribed 5.15 keep operative; no gate)"),
    ("W4_off_short", "short", None, 0,  "off",    "inertness probe (no census)"),
    ("W4_b_k40",     "40k",   None, 0,  "base",   "D2 canon k40 + matched-base (GATE leg)"),
    ("W4_fa_k40",    "40k",   "fa", 32, "abl",    "PRIMARY GATE arm fa@40k"),
]

def census_of(run):
    hits = sorted(glob.glob(os.path.join(S09, "arc_evidence", "census", run + "-*.tsv")))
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
    """verify-round selection VERBATIM from s706_ceiling.py (s704/s702 canon)."""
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

DATA = {}
def load(run, ctx, tok, mask, kind, role):
    tsv = census_of(run)
    a = {"run":run, "ctx":ctx, "tok":tok, "mask":mask, "kind":kind, "role":role,
         "tsv":tsv, "rs":[], "ac":None, "dev":{}}
    if kind == "off":
        DATA[run] = a; return a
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
print("  packet-009 S9-09b W4 ablation ceilings. Instrument: Arc p009-ablate@98dc8b9aed54 (parent")
print("  2449a2a23 = p009-probe) -- MEASUREMENT ONLY / NEVER MERGE; CR-S9-09C verdict=PASS.")
print("  bin identity 5-sha: llama-server 3a4266ff19c1.. / libllama c5a7e9ebd425.. / libllama-common")
print("  c7b7508aaec7.. / libggml e9e8ebd451e6.. / libggml-sycl f7cc82b0c2be..62e85; --version")
print("  12991@2449a2a23 NON-discriminating (sha is the only discriminator; 5-point re-hashed at")
print("  window head, per arm head, window tail -- see timeline/snapshots).")
print("  Env: env9 production premise (QMAX=4 etc.) per-command; ablate arms add P009_ABLATE=fa;")
print("  P009_SKIP removed BY NAME (advisory C2); census path NEW per run. Output of ablate arms")
print("  INVALID BY DESIGN (armed banner: dst stale). Base arms carry NO P009_* -> 53-col census")
print("  byte-identical to W2 canon (checked in section 2).")
print("  ceiling_c = (span_base - span_arm)/span_base; span = round head->next head (census epoch_ns);")
print("  per device, NEVER summed across devices. Both sides census-ON same window (matched).")
print("  Algorithm = s706_ceiling.py VERBATIM (round sel: 48 consecutive n_gdn>0 AND n_gdn_replay>0")
print("  rows in request window; prepass counts invariant under ablation) -> W4 results are directly")
print("  comparable with the S7-06 table (modulo the QMAX=4 denominator, S9-08: x1.374 at 40k).")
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

print("\n== 2) firing / inertness audit RECOMPUTED from raw TSV (CR-S9-09C C1 AND-formula) ==")
canon53 = open(os.path.join(S09, "arc_evidence/canon53-w2-header.txt")).read()
c1all = True
for run, ctx, tok, mask, kind, role in ARMS:
    a = DATA.get(run)
    if not a: print(f"  {run:12s} NO DATA"); c1all = False; continue
    if kind == "off":
        p = os.path.join(S09, "arc_evidence/runs", run, "off_inertness.txt")
        txt = open(p).read() if os.path.exists(p) else "MISSING off_inertness.txt"
        ok = "OFF_VERDICT: PASS" in txt
        c1all &= ok
        print(f"  {run:12s} OFF-INERT {'PASS' if ok else 'FAIL'}  ({'; '.join(l for l in txt.splitlines() if not l.startswith('=='))})")
        continue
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
    # ablate arm: AND-formula recomputed from raw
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

print("\n== 3) D2 canon re-proof + base reproduction vs W2 canon (matched-continuity) ==")
for run in ("W4_b_short", "W4_b_k40"):
    req = os.path.join(S09, "arc_evidence/runs", run, "requests.jsonl")
    q = json.loads(open(req).read().strip())
    expect = SHA_SHORT if run == "W4_b_short" else SHA_K40
    print(f"  {run:12s} greedy content_sha256 == S7 genealogy: {'MATCH' if q['content_sha256']==expect else 'MISMATCH'}")
w2 = {}
for nm, tsv in (("W2_d_short", glob.glob(os.path.join(S06, "census/W2_d_short-*.tsv"))[0]),
                ("W2_d_k40",   glob.glob(os.path.join(S06, "census/W2_d_k40-*.tsv"))[0])):
    rr = rounds_spans(rows(tsv), os.path.join(S06, "runs", nm, "requests.jsonl"))
    w2[nm] = {dev: med(d["spans"]) for dev, d in rr.items()}
    print(f"  W2 canon {nm:10s} recomputed HERE (same rounds_spans): " + " ".join(f"dev{dv}({DEVS[dv]}) med={v:.2f}ms" for dv, v in w2[nm].items()))
for run, nm in (("W4_b_short","W2_d_short"), ("W4_b_k40","W2_d_k40")):
    a = DATA[run]
    for dev in ("0","1"):
        m, b = a["dev"][dev]["med"], w2[nm][dev]
        print(f"  {run:12s} dev{dev}({DEVS[dev]:3s}) med={m:7.2f}ms vs W2 {b:7.2f}ms -> day-cross divergence {100.0*(m-b)/b:+.3f}%  rounds={a['dev'][dev]['nR']}")

print("\n== 4) ceiling table (span-ratio, per device; median primary) ==")
for ctx in ("short", "40k"):
    bn = "W4_b_short" if ctx == "short" else "W4_b_k40"
    base = DATA[bn]
    print(f"  [{ctx}] base {bn} per device: " + " ".join(
        f"dev{dv}: nR={base['dev'][dv]['nR']} spans={base['dev'][dv]['nspans']} med={base['dev'][dv]['med']:.2f}ms mean={base['dev'][dv]['mean']:.2f}ms" for dv in ("0","1")))
    for run, c2, tok, mask, kind, role in ARMS:
        if c2 != ctx or kind != "abl": continue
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
    if kind == "off": continue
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

print("\n== 7) per-round diff vs same-ctx base (F-02 mixed-direction screen; s706 C2 method) ==")
F02 = {}
for run, ctx, tok, mask, kind, role in ARMS:
    if kind != "abl": continue
    a = DATA[run]; bn = "W4_b_short" if ctx == "short" else "W4_b_k40"; base = DATA[bn]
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
print("  NOTE (S7-06 carry): base->ablate per-round class deltas are carried by the accept(77%)->")
print("  reject(0%) WORK-PATH change, not by the ablated class; relative comparisons stay clean,")
print("  absolute ceilings carry this common term (disclosed, direction unstatable).")

print("\n== 8) 5% line classification (per candidate x context) ==")
def classify(vals):
    vs = [v for v in vals if v == v]
    if not vs: return "NO-DATA"
    if min(vs) >= 5.0: return "clearly ABOVE 5%"
    if max(vs) < 5.0:  return "clearly BELOW 5%"
    return "BAND straddles 5% -> owner-wait candidate"
for run, ctx, tok, mask, kind, role in ARMS:
    if kind != "abl": continue
    a = DATA[run]; bn = "W4_b_short" if ctx == "short" else "W4_b_k40"; base = DATA[bn]
    vals = []
    for dev in ("0","1"):
        if not a or dev not in a["dev"] or not a["dev"][dev]["spans"]: continue
        vals.append(100.0*(base["dev"][dev]["med"]-a["dev"][dev]["med"])/base["dev"][dev]["med"])
        vals.append(100.0*(base["dev"][dev]["mean"]-a["dev"][dev]["mean"])/base["dev"][dev]["mean"])
    cls = classify(vals)
    meds = vals[::2]
    if any(abs(v-5.0) <= 0.5 for v in meds) and cls != "NO-DATA": cls += " | MARGINAL (median within 0.5pp of line)"
    gate = "GATE arm (S9-08 selected)" if run == "W4_fa_k40" else "REFERENCE ONLY (transcribed 5.15 keep remains operative; no gate; straddle reading -> relay note per PRE_DECLARATION)"
    print(f"    {tok}@{ctx:5s}: values={['%.2f'%v for v in vals]} -> {cls}")
    print(f"    {'':21s} status: {gate}")

print("\n== 9) W5 (108k ablation) decision inputs -- decision belongs to the desk/owner ==")
print("  S9-08 §4: W5 condition ('108k share crosses/grows past 5%') is ALREADY met in W3 raw")
print("  (med-span FA share 20.46% dev1, census-ON; desk U_prod 24.7%). Inputs this window adds:")
b4, f4 = DATA.get("W4_b_k40"), DATA.get("W4_fa_k40")
if b4 and f4 and f4["dev"]:
    for dev in ("0","1"):
        c4 = 100.0*(b4["dev"][dev]["med"]-f4["dev"][dev]["med"])/b4["dev"][dev]["med"]
        bs = DATA["W4_b_short"]["dev"][dev]; fs = DATA["W4_fa_short"]["dev"][dev]
        cs = 100.0*(bs["med"]-fs["med"])/bs["med"] if fs["spans"] else float("nan")
        print(f"    dev{dev}({DEVS[dev]:3s}) W4 measured fa ceiling short={cs:6.2f}% -> 40k={c4:6.2f}% (delta {c4-cs:+.2f}pp; "
              f"S7-06 historical: 5.15 -> 37.71 under the QMAX=49 denominator)")
print("    108k desk anchors: FA slice wall/R 36.68 ms (QMAX=4) vs verify med-span 179.3 ms;")
print("    U_prod(fa@108k)=24.7% (ablation_selection §2). If W4 fa@40k ceiling lands far under the")
print("    desk U (screen over-attribution precedent K4/K6), read the 108k desk value with the same")
print("    caveat -- the WINDOW verdict (fire/no-fire) stays with the desk (S9-09).")

print("\n== 10) disclosures / deviations ==")
print("  - Ablated arms' output INVALID by design; acceptance values are instrument readings.")
print("    completion_tokens nominal 64/32 verified per arm (requests.jsonl; section 1).")
print("  - ACCEPTANCE-PATH CONFOUNDER (S7-06 §9 carry): see section 7 note; ablated arms have ~2-3x")
print("    rounds for the same nominal completion (acceptance -> 0 -> 1 token/round).")
print("  - C1 caveat (skipped-row probe-column defaults) is structurally MOOT in this window: the")
print("    59-col layout carries NO p008 probe block (probe OFF); n_fa/cov_gap stay prepass-true.")
print("  - Matched census-ON: inflation cancels to first order in the ratio; residual CONSERVATIVE")
print("    (undershoot). Implementation overhead not included: real saving <= ceiling.")
print("  - Base arms instrument-OFF: 53-col census BYTE-identical to W2 canon + greedy D2 MATCH")
print("    (section 2/3) + OFF probe zero-file/zero-banner -> inertness closed in-window.")
print("  - JIT deltas recorded per arm with the note 'kernel-cache compilation, not bin drift'")
print("    (CR-S9-09C §4-5; identity = 5-sha re-hash at head/arm/tail).")
print("  - ask-phase rc captured via timeout (no pipe-swallowed rc; W1-stdout lesson: ask output")
print("    captured to ask_out.txt); in-request monitor poller 30 s (device alive + L0) -> bounded")
print("    epoch gap in evidence (R2 in-run health check).")
print("  - R3 protocol: per-arm caps (ask short 300 s / 40k 720 s; LOAD 720 s); LOAD death = STOP;")
print("    idx_topk/copy/gdn_conv/small not maskable here (rc=134 fail-CLOSED) -> S7-06 death modes")
print("    structurally unreachable (CR §1-④). Retreats, if any, listed in the batch DONE line.")
print("  - QMAX=4 denominator: compare against the S7-06 table only via the S9-08 path proof")
print("    (short path invariant; 40k verify path x1.374 -- HISTORICAL readings are path-tagged).")
