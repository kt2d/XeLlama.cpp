#!/usr/bin/env python3
"""[TAG_P009] s907_analyze.py -- packet-009 S9-07 W3 analysis (decomposition re-run 108k, QMAX=4).

Adapted from s906_analyze.py (W2; D3 algorithm + round definitions verbatim) with S7-03 108k
extras: per-arm load time + 5 s VRAM poller parse (peak/headroom vs S7-03 and S8-04 bands),
warm-arm OFF-probe inertness, 108k-verify perturbation ratio recomputed against the S7-03 raw
bundle (1.207 series point, NOT hardcoded). ALL counts recounted from raw rows/files.
Usage: python3 s907_analyze.py [S7-03_arc_evidence_dir]
  default: ../packet-007/S7-03/arc_evidence relative to logs/packet-009.
"""
import csv, json, os, sys, glob, collections, statistics as st
import datetime as dt

B  = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # S9-07 bundle root
CE = os.path.join(B, "arc_evidence")                               # evidence dir inside bundle
P9 = os.path.abspath(os.path.join(B, ".."))                        # logs/packet-009
S7 = sys.argv[1] if len(sys.argv) > 1 else os.path.join(P9, "..", "packet-007", "S7-03", "arc_evidence")

CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
ON  = ["W3_d_k108","W3_n_k108"]
OFF = ["W3_warm","OFF_d_k108"]
CANON108 = "a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72"
MOD_B60, MOD_A770 = 25669140480, 17079205888   # module size -> card (S7-03 measured idle mapping)

def rows(p):
    with open(p) as f: return list(csv.DictReader((l for l in f if not l.startswith("#")), delimiter="\t"))
def i(r,k): return int(r[k])
def census_of(root, run, s7=False):
    pats = [os.path.join(root, "census", run + "-*.tsv"), os.path.join(root, "census", run + ".tsv")]
    for pat in pats:
        g = sorted(glob.glob(pat))
        if g:
            assert len(g) == 1, (run, g)
            return rows(g[0])
    raise AssertionError("census not found for %s under %s" % (run, root))
def req(root, run):
    return json.loads(open(os.path.join(root, "runs", run, "requests.jsonl")).read().strip())
def accept_of(accpath):
    txt = open(accpath).read().strip().splitlines()[-1]
    seg = txt.split("draft acceptance =")[1]
    a = float(seg.split("(")[0].strip())
    inner = seg.split("(")[1].split(")")[0]
    accepted = int(inner.split("/")[0].split()[0]); generated = int(inner.split("/")[1].split()[0])
    meanlen = float(seg.split("mean len =")[1].strip())
    return dict(acceptance=a, accepted=accepted, generated=generated, meanlen=meanlen, line=txt)

DATA = {run: census_of(CE, run) for run in ON}
S7DATA = {}
for s7run in ("k108_verify_on","k108_decode_on"):
    if os.path.isdir(os.path.join(S7, "census")):
        S7DATA[s7run] = census_of(S7, s7run)
REQ  = {run: req(CE, run) for run in ON + OFF}
S7REQ = {r: req(S7, r) for r in ("k108_warm","k108_verify_on","k108_decode_on","k108_verify_off")}
ACC  = {run: accept_of(os.path.join(CE, "runs", run, "acceptance_lines.txt")) for run in ["W3_d_k108"]}
S7ACC = {r: accept_of(os.path.join(S7, "runs", r, "acceptance_lines.txt"))
         for r in ("k108_warm","k108_verify_on","k108_verify_off")
         if os.path.exists(os.path.join(S7, "runs", r, "acceptance_lines.txt"))}

def dev_rows(rs):
    for dev in sorted({r["dev_id"] for r in rs}):
        yield dev, sorted([r for r in rs if r["dev_id"] == dev], key=lambda r: int(r["seq"]))

def window(q):
    lo = (q["t0"] + q["prompt_ms"]/1000.0 - 1.0)*1e9
    hi = (q["t0"] + q["wall_s"] + 1.0)*1e9
    return lo, hi

def rounds_from_gdn(q, dr, kind):
    lo, hi = window(q)
    if kind == "verify":
        sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")>0
    else:
        sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")==0
    gdn = [r for r in dr if sel(r)]
    win = [r for r in gdn if lo <= int(r["epoch_ns"]) <= hi]
    eps = [int(r["epoch_ns"]) for r in win]
    h = 0
    for cand in range(len(win) % 48, -1, -1):
        if (len(win)-cand) % 48 == 0 and (cand == 0 or (eps[cand]-eps[cand-1]) > 100e6):
            h = cand; break
    assert (len(win)-h) % 48 == 0, "%s %s: %d win rows, trim %d -> not 48-aligned" % (kind, dr[:1], len(win), h)
    win = win[h:]
    blocks = [win[k:k+48] for k in range(0, len(win), 48)]
    starts = [int(r["epoch_ns"]) for r in win[::48]]
    spans = []
    for k in range(len(blocks)):
        if k+1 < len(blocks): spans.append(starts[k+1]-starts[k])
        elif blocks:
            last = blocks[-1][-1]
            spans.append(int(last["epoch_ns"]) + i(last,"wall_us")*1000 - starts[-1])
    return gdn, win, blocks, spans

print("== 1) [COV] class-coverage raw recount: sum(11 class columns) == n_computed, per run x device ==")
ok = True
for run in ON:
    rs = DATA[run]
    for dev in sorted({r["dev_id"] for r in rs}):
        dr = [r for r in rs if r["dev_id"] == dev]
        scls = sum(sum(i(r, "n_" + c) for c in CLASSES) for r in dr)
        sncomp = sum(i(r, "n_computed") for r in dr)
        gapsum = sum(abs(i(r, "cov_gap")) for r in dr)
        match = (scls == sncomp) and gapsum == 0
        ok &= match
        print("  %-12s dev%s %-36s rows=%5d  sum_class=%9d n_computed=%9d cov_gap_abs_sum=%d  %s" % (
            run, dev, dr[0]["dev_phys"], len(dr), scls, sncomp, gapsum, "MATCH" if match else "MISMATCH"))
print("  COVERAGE VERDICT:", "PASS (all arms, all devices, raw recount)" if ok else "FAIL")

print("\n== 2) [VR] verify-round revalidation 108k (S7-03 S4 method; acceptance-derived) ==")
for run, s7run in [("W3_d_k108","k108_verify_on")]:
    ac = ACC[run]; q = REQ[run]
    s7ac = S7ACC[s7run]; s7q = S7REQ[s7run]
    s7_rounds = s7q["completion_tokens"] - s7ac["accepted"]
    for dev, dr in dev_rows(DATA[run]):
        gdn, win, blocks, spans = rounds_from_gdn(q, dr, "verify")
        gtm_hist = collections.Counter(i(r,"gdn_tokens_max") for r in win)
        fp = all(r["label"]=="verify" and r["row_kind"]=="target" and i(r,"n_gdn")==1
                 and i(r,"n_gdn_replay")==1 and i(r,"gdn_tokens_max")<=4 for r in win)
        acc_rounds = q["completion_tokens"] - ac["accepted"]
        m, mn, mx = st.median(spans)/1e6, min(spans)/1e6, max(spans)/1e6
        mean = st.mean(spans)/1e6
        print("  %-12s dev%s gdn_total=%4d window=%4d(%%48=%d) rounds=%2d | acc-derived=%2d (completion %d - accepted %d) %s | S7-03 rounds=%2d (%s acc %.5f) %s | fp_all_rows=%s gtm_hist=%s | span_ms med=%.1f mean=%.1f min=%.1f max=%.1f" % (
            run, dev, len(gdn), len(win), len(win)%48, len(blocks),
            acc_rounds, q["completion_tokens"], ac["accepted"],
            "MATCH" if acc_rounds==len(blocks) else "DIFF",
            s7_rounds, s7run, s7ac["acceptance"],
            "same" if s7_rounds==acc_rounds else "CHANGED(finding)", fp, dict(gtm_hist), m, mean, mn, mx))

print("\n== 3) [PD] plain decode round definition 108k: 4 checks (S7-02 definition verbatim; S7-03 S4) ==")
DEFN = ("DEFINITION (S7-02 finalized, reused by S7-03 at 108k): a plain-decode round = 48 consecutive rows "
        "per device with row_kind==target AND n_gdn==1 AND n_gdn_replay==0 AND epoch_ns inside the request "
        "decode window [t0+prompt_ms-1s, t0+wall_s+1s]; one round per emitted token. v1 label column NOT used.")
print(" ", DEFN)
pd_pass = True
for run in ["W3_n_k108"]:
    q = REQ[run]
    for dev, dr in dev_rows(DATA[run]):
        gdn, win, blocks, spans = rounds_from_gdn(q, dr, "decode")
        gtm = collections.Counter(i(r,"gdn_tokens_max") for r in win)
        pre = [r for r in gdn if int(r["epoch_ns"]) < (q["t0"]+q["prompt_ms"]/1000.0-1.0)*1e9]
        pre_gtm = collections.Counter(i(r,"gdn_tokens_max") for r in pre)
        c1 = (len(gdn) % 48 == 0)
        c2 = len(blocks) == q["completion_tokens"]
        srt = sorted(spans[:-1]) if len(spans) > 2 else sorted(spans)
        m = st.median(spans)/1e6
        p10 = srt[max(0,len(srt)//10)]/1e6; p90 = srt[min(len(srt)-1,(9*len(srt))//10)]/1e6
        c3 = (p90/p10) < 2.0 if p10 > 0 else False
        c4 = all(r["row_kind"]=="target" and i(r,"n_gdn")==1 and i(r,"n_gdn_replay")==0
                 and i(r,"gdn_tokens_max")<=8 for r in win) and all(i(r,"n_gdn_replay")==0 for r in gdn)
        pd_pass &= (c1 and c2 and c3 and c4)
        print("  %-12s dev%s gdn_total=%4d(%%48=%d) window_rows=%4d rounds=%2d | C1=%s C2(toks=%d)=%s C3(p90/p10=%.2f)=%s C4=%s" % (
            run, dev, len(gdn), len(gdn)%48, len(win), len(blocks),
            c1, q["completion_tokens"], c2, p90/p10 if p10 else -1, c3, c4))
        print("       window gtm hist=%s  pre-window gtm hist=%s  span_ms med=%.1f mean=%.1f p10=%.1f p90=%.1f" % (
            dict(gtm), dict(pre_gtm), m, st.mean(spans)/1e6, p10, p90))
print("  4-check VERDICT:", "PASS" if pd_pass else "FAIL")

print("\n== 4) [OFF] OFF probes (warm arm + OFF_d_k108; inertness = zero census + zero banners) ==")
off_ok = True
for run in OFF:
    p = os.path.join(CE, "runs", run, "off_inertness.txt")
    txt = open(p).read()
    lines = dict(l.split("=",1) for l in txt.strip().splitlines() if "=" in l)
    zero = (lines.get("census_file_exists") == "NO" and lines.get("census_dir_new_files","x") == "[]"
            and lines.get("p009_banner_lines","x").split()[0] == "0"
            and lines.get("p006_census_banner_lines","x").split()[0] == "0")
    off_ok &= zero and "OFF_VERDICT: PASS" in txt
    q = REQ[run]
    print("  %-12s census_file=%s dir_new=%s p009_banner=%s p006_banner=%s verdict=%s (workload executed: completion_tokens=%d)" % (
        run, lines.get("census_file_exists"), lines.get("census_dir_new_files"),
        lines.get("p009_banner_lines").split()[0], lines.get("p006_census_banner_lines").split()[0],
        "PASS(zero-output)" if (zero and "OFF_VERDICT: PASS" in txt) else "FAIL", q["completion_tokens"]))
print("  OFF VERDICT:", "PASS x2" if off_ok else "FAIL")

print("\n== 5) [RATIO] 108k-verify ON/OFF perturbation vs S7-03 raw recompute (series 1.207) ==")
a, b = REQ["W3_d_k108"], REQ["OFF_d_k108"]
ratio = b["predicted_tps"]/a["predicted_tps"]
s7a, s7b = S7REQ["k108_verify_on"], S7REQ["k108_verify_off"]
s7r = s7b["predicted_tps"]/s7a["predicted_tps"]
same = a["content_sha256"] == b["content_sha256"]
print("  108k-verify W3: ON tps=%.3f wall=%.3fs | OFF tps=%.3f wall=%.3fs | r=tps_OFF/tps_ON=%.3f | req-wall ratio %.3f (disclosure) | greedy identical=%s" % (
    a["predicted_tps"], a["wall_s"], b["predicted_tps"], b["wall_s"], ratio, a["wall_s"]/b["wall_s"], same))
print("               S7-03 raw recompute: r=%.3f (k108_verify_on/off) | delta W3-vs-S7 = %+.1f%%" % (
    s7r, 100.0*(ratio-s7r)/s7r))
w = REQ["W3_warm"]
print("  OFF-path reproducibility: warm tps=%.3f vs OFF_d_k108 tps=%.3f (%+.2f%%) [S7-03: 8.643 vs 8.625 = +0.21%%]" % (
    w["predicted_tps"], b["predicted_tps"], 100.0*(w["predicted_tps"]-b["predicted_tps"])/b["predicted_tps"]))
print("  NOTE: 108k-decode leg has no same-arm OFF probe (as in S7-03). Series proxy = max measured (1.552).")

print("\n== 6) [LOAD/VRAM] load time + VRAM peak/headroom vs S7-03 and S8-04 bands (plan S9-07 acceptance) ==")
def parse(ts):
    for fmt in ("%Y-%m-%dT%H:%M:%S.%fZ", "%Y-%m-%dT%H:%M:%SZ"):
        try: return dt.datetime.strptime(ts, fmt)
        except ValueError: pass
    return None
tl_lines = open(os.path.join(B, "timeline.txt")).read().strip().splitlines()
print("  load times (from timeline server_healthy):")
for ln in tl_lines:
    if "server_healthy" in ln: print("    TL:", ln)
def dev_used(path):
    samples = []; skipped = 0
    groups = collections.OrderedDict()
    for ln in open(path):
        parts = ln.split()
        if len(parts) < 3: continue
        ts, tag = parts[0], parts[1]
        if tag != "MOD": continue
        kv = dict(p.split("=") for p in parts[2:] if "=" in p)
        size = int(kv["size"]); used = size - int(kv["free"])
        card = "B60" if size == MOD_B60 else ("A770" if size == MOD_A770 else "size%d" % size)
        g = groups.setdefault(ts, {})
        if card in g: skipped += 1
        g[card] = used
    for ts, g in groups.items():
        if set(g) != {"B60", "A770"}:
            skipped += 1
            continue
        epoch = dt.datetime.strptime(ts, "%Y-%m-%dT%H:%M:%S.%fZ").timestamp()
        samples.append((epoch, g))
    return samples, skipped
def vram_report(label, d, q, pollname="vram_poll.tsv"):
    samples, skipped = dev_used(os.path.join(d, pollname))
    if not samples:
        print("  %-22s no poller samples!" % label); return
    def agg(s): return sum(s.get(c,0) for c in ("B60","A770"))
    idle   = {c: min(s[1].get(c,0) for s in samples) for c in ("B60","A770")}
    pre    = [s for s in samples if s[0] < q["t0"]]
    post   = {c: max((s[1].get(c,0) for s in pre), default=0) for c in ("B60","A770")}
    w_lo = q["t0"] + q["prompt_ms"]/1000.0 - 10.0
    w_hi = q["t0"] + q["wall_s"]
    dec  = [s for s in samples if w_lo <= s[0] <= w_hi]
    plate = {c: (st.median([s[1].get(c,0) for s in dec]) if dec else post[c]) for c in ("B60","A770")}
    peak   = {c: max(s[1].get(c,0) for s in samples) for c in ("B60","A770")}
    dpost, dplate, dpeak, didle = agg(post), agg(plate), agg(peak), agg(idle)
    growth = dplate - dpost
    vpl = ""
    if os.path.exists(os.path.join(d, "vram_postload.txt")):
        vpl = open(os.path.join(d, "vram_postload.txt")).read().strip()
    print("  %-22s samples=%d (plateau-window=%d, skipped groups=%d)" % (label, len(samples), len(dec), skipped))
    print("    B60  total=%.1f GiB | idle=%.0f MiB post-load=%.1f MiB plateau=%.1f MiB peak=%.1f MiB (peak free=%.1f MiB)" % (
        MOD_B60/2**30, idle['B60']/1048576, post['B60']/1048576, plate['B60']/1048576, peak['B60']/1048576, (MOD_B60-peak['B60'])/1048576))
    print("    A770 total=%.1f GiB | idle=%.0f MiB post-load=%.1f MiB plateau=%.1f MiB peak=%.1f MiB (peak free=%.1f MiB)" % (
        MOD_A770/2**30, idle['A770']/1048576, post['A770']/1048576, plate['A770']/1048576, peak['A770']/1048576, (MOD_A770-peak['A770'])/1048576))
    print("    sum(both): idle=%.0f MiB post-load=%.1f MiB plateau=%.1f MiB peak=%.1f MiB | growth(plateau-post_load)=%.1f MiB | vram_postload.txt: %s" % (
        didle/1048576, dpost/1048576, dplate/1048576, dpeak/1048576, growth/1048576, vpl))
    hr = min(MOD_B60-peak['B60'], MOD_A770-peak['A770'])
    print("    min headroom/card = %.2f GiB (peak sum %.1f MiB of %.1f MiB total) | S7-03 verify_on: peak 35166 MiB, A770 free 2348 MiB | S8-04 band 2.29-2.35 GiB" % (
        hr/2**30, dpeak/1048576, (MOD_B60+MOD_A770)/1048576))
for run in ON:
    vram_report(run, os.path.join(CE, "runs", run), REQ[run])
for s7run in ("k108_verify_on","k108_decode_on"):
    if os.path.exists(os.path.join(S7, "runs", s7run, "vram_poll.tsv")):
        vram_report("S7-03:"+s7run, os.path.join(S7, "runs", s7run), S7REQ[s7run])
print("  NOTE (carried from S7-03 S6): ctx-262144 KV/indexer/compute reserve is paid at LOAD time;")
print("        request-phase growth measures workspace/FA/verify-graph only (ratio-to-premise arithmetic in S7-03).")

print("\n== 7) [MEANS] per-round class means over ALL in-window rows (device-level) ==")
for run in ON:
    lo, hi = window(REQ[run])
    fin = collections.Counter(); fout = collections.Counter()
    for r in DATA[run]:
        tgt = fin if lo <= int(r["epoch_ns"]) <= hi else fout
        for c in ["fa","idx_topk","lm_head","mv_f16","mv_q4k","mv_q6k","gdn_conv","copy","small","other"]:
            tgt["n_"+c] += i(r, "n_"+c)
    cl = ["fa","idx_topk","lm_head","mv_f16","mv_q4k","mv_q6k","gdn_conv","copy","small","other"]
    ins = {c: fin["n_"+c] for c in cl if fin["n_"+c]}
    outs = {c: fout["n_"+c] for c in cl if fout["n_"+c]}
    print("-- %s in-window class totals (both dev): %s" % (run, ins))
    print("   pre-window class totals (both dev): %s" % (outs or "-",))
    for dev in sorted({r["dev_id"] for r in DATA[run]}):
        dr = [r for r in DATA[run] if r["dev_id"] == dev and lo <= int(r["epoch_ns"]) <= hi]
        kind = "verify" if run == "W3_d_k108" else "decode"
        anchor = (lambda r: i(r,"n_gdn_replay") > 0) if kind == "verify" else (lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")==0)
        nR = sum(1 for r in dr if anchor(r)) // 48
        agg = collections.Counter(); wb = collections.Counter(); hh = collections.Counter()
        for r in dr:
            for c in CLASSES:
                agg[c] += i(r, "n_"+c); hh[c] += i(r, "host_us_"+c)
            for c in ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head"]:
                wb[c] += i(r, "wb_"+c)
        print("   dev%s nR=%d rows=%d | count/round: %s" % (dev, nR, len(dr),
            " ".join("%s=%.0f" % (c, agg[c]/nR) for c in CLASSES if agg[c])))
        print("         wb MB/round: %s | host us/round: %s" % (
            " ".join("%s=%.2f" % (c, wb[c]/nR/1e6) for c in ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head"] if wb[c]),
            " ".join("%s=%.0f" % (c, hh[c]/nR) for c in CLASSES if hh[c])))

print("\n== 8) [TIME] GPU time and longest silence ==")
evs = []
for ln in tl_lines:
    ts, rest = ln.split(" ", 1)
    p = parse(ts)
    if p is not None: evs.append((p, rest))
gaps = [((evs[k+1][0]-evs[k][0]).total_seconds(), evs[k][1], evs[k+1][1]) for k in range(len(evs)-1)]
gaps.sort(reverse=True)
print("  batch span: %s .. %s = %.1f min wall (window incl. guards/loads)" % (
    tl_lines[0].split(" ")[0], tl_lines[-1].split(" ")[0],
    (evs[-1][0]-evs[0][0]).total_seconds()/60))
print("  top timeline gaps (operator-visible silence):")
for g, a2, b2 in gaps[:6]:
    print("    %.1f s  after [%s] before [%s]" % (g, a2[:70], b2[:70]))
for run in ON:
    eps = sorted(int(r["epoch_ns"]) for r in DATA[run])
    mg = max((eps[k+1]-eps[k]) for k in range(len(eps)-1))/1e6
    q = REQ[run]
    print("  %-12s census row epoch max gap = %8.1f ms | request wall = %.0f s (prompt_ms=%.0f predicted_ms=%.0f)" % (
        run, mg, q["wall_s"], q["prompt_ms"], q["predicted_ms"]))
for run in OFF:
    q = REQ[run]
    print("  %-12s (census OFF) request wall = %.0f s (prompt_ms=%.0f)" % (run, q["wall_s"], q["prompt_ms"]))

print("\n== 9) [S7] cross-window match vs S7-03 same-shape arms (raw recompute both sides) ==")
for w3arm, s7run in [("W3_d_k108","k108_verify_on"), ("W3_n_k108","k108_decode_on")]:
    q3, q7 = REQ[w3arm], S7REQ[s7run]
    kind = "verify" if s7run.endswith("verify_on") else "decode"
    m3 = m7 = None
    for dev, dr in dev_rows(DATA[w3arm]):
        _,_,_,spans = rounds_from_gdn(q3, dr, kind)
        m3 = st.median(spans)/1e6
    if s7run in S7DATA:
        for dev, dr in dev_rows(S7DATA[s7run]):
            _,_,_,spans = rounds_from_gdn(q7, dr, kind)
            m7 = st.median(spans)/1e6
    d_t = 100.0*(q3["predicted_tps"]-q7["predicted_tps"])/q7["predicted_tps"]
    print("  %s vs %s: content_sha equal=%s | wall %.1f vs %.1f s | prompt_ms %.0f vs %.0f | tps %.3f vs %.3f (%+.2f%%) | span med %s vs %s ms" % (
        w3arm, s7run, q3["content_sha256"] == q7["content_sha256"],
        q3["wall_s"], q7["wall_s"], q3["prompt_ms"], q7["prompt_ms"],
        q3["predicted_tps"], q7["predicted_tps"], d_t,
        ("%.1f" % m3) if m3 else "-", ("%.1f" % m7) if m7 else "-"))
ac3, ac7 = ACC["W3_d_k108"], S7ACC["k108_verify_on"]
print("  acceptance: W3 %.5f (%d/%d mean-len %.2f) vs S7-03 %.5f (%d/%d mean-len %.2f)" % (
    ac3["acceptance"], ac3["accepted"], ac3["generated"], ac3["meanlen"],
    ac7["acceptance"], ac7["accepted"], ac7["generated"], ac7["meanlen"]))
print("  (cross-window comparison; S7-03 ran 2026-12-18 on p007census2 bin w/o QMAX env (=49-era default path). Deltas are findings for the decomposition table, not gates.)")

print("\n== 10) [LINEAGE] greedy sha genealogy table (acceptance: 108k sha == S7 canon a2433232..) ==")
lin_ok = True
for run in ON + OFF:
    q = REQ[run]
    m = q["content_sha256"] == CANON108
    lin_ok &= m
    tag = "HARD(canon arms)" if run in ON else "RECORDED (expect same value)"
    print("  %-12s ctx=108k content_sha256=%s %s  [%s]" % (run, q["content_sha256"], "MATCH" if m else "MISMATCH(!)", tag))
print("  LINEAGE VERDICT:", "PASS - D2 chain closed at 108k (all 4 arms byte-identical to S7-03 genealogy)" if lin_ok else "FAIL")
