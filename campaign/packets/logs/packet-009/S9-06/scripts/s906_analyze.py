#!/usr/bin/env python3
"""[TAG_P009] s906_analyze.py -- packet-009 S9-06 W2 analysis (decomposition re-run short/40k).

Adapted from s702_analyze.py (proven procedure: D3 algorithm, round definitions verbatim) with:
  - W2 arm names (W2_d_short ... OFF_d_k40); census files <run>-<ts>.tsv
  - OFF inertness read from off_inertness.txt (W1 harness format)
  - cross-section vs W1 (S9-05 bundle: A0_short/A0_k40 = same-setup arms) and vs S7-02 lineage
    (perturbation-ratio series 1.343/1.552/1.256 + round counts recomputed from S7 raw files,
     NOT hardcoded)
ALL counts are recounted from raw rows/files (standing lesson: no cited number without recount).
Usage: python3 s906_analyze.py [W1_arc_evidence_dir] [S7-02_arc_evidence_dir]
  defaults: ../S9-05/arc_evidence and ../S7-02/arc_evidence relative to logs/packet-009|007 roots.
"""
import csv, json, os, sys, glob, collections, statistics as st
import datetime as dt

B  = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # S9-06 bundle root
CE = os.path.join(B, "arc_evidence")                              # evidence dir inside bundle
P9 = os.path.abspath(os.path.join(B, ".."))                       # logs/packet-009
W1 = sys.argv[1] if len(sys.argv) > 1 else os.path.join(P9, "S9-05", "arc_evidence")
S7 = sys.argv[2] if len(sys.argv) > 2 else os.path.join(P9, "..", "packet-007", "S7-02", "arc_evidence")

CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
ON  = ["W2_d_short","W2_n_short","W2_d_k40","W2_n_k40"]
OFF = ["OFF_d_short","OFF_n_short","OFF_d_k40"]
# S7-02 same-shape counterpart arms (for findings-level comparison only; matched pairs are W1/same-window)
S7MAP = {"W2_d_short":"short_verify_on","W2_n_short":"short_decode_on",
         "W2_d_k40":"k40_verify_on","W2_n_k40":"k40_decode_on"}
CANON = {"short":"ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630",
         "k40":"d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8"}
CTXOF = {"W2_d_short":"short","OFF_d_short":"short","W2_n_short":"short","OFF_n_short":"short",
         "W2_d_k40":"k40","OFF_d_k40":"k40","W2_n_k40":"k40"}

def rows(p):
    with open(p) as f: return list(csv.DictReader((l for l in f if not l.startswith("#")), delimiter="\t"))
def i(r,k): return int(r[k])
def census_of(root, run):
    g = sorted(glob.glob(os.path.join(root, "census", run + "-*.tsv")))
    assert len(g) == 1, (run, g)
    return rows(g[0])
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
REQ  = {run: req(CE, run) for run in ON + OFF}
ACC  = {run: accept_of(os.path.join(CE, "runs", run, "acceptance_lines.txt")) for run in ["W2_d_short","W2_d_k40"]}  # dflash arms only (nospec arms carry no draft-acceptance line - as in S7-02)

def dev_rows(run):
    rs = DATA[run]
    for dev in sorted({r["dev_id"] for r in rs}):
        yield dev, sorted([r for r in rs if r["dev_id"] == dev], key=lambda r: int(r["seq"]))

def window(run):
    q = REQ[run]
    lo = (q["t0"] + q["prompt_ms"]/1000.0 - 1.0)*1e9
    hi = (q["t0"] + q["wall_s"] + 1.0)*1e9
    return lo, hi

def rounds_from_gdn(run, dev, dr, kind):
    lo, hi = window(run)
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
    assert (len(win)-h) % 48 == 0, "%s dev%s %s: %d win rows, trim %d -> not 48-aligned" % (run,dev,kind,len(win),h)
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

print("\n== 2) [VR] verify-round revalidation (acceptance ③; QMAX=4 vs S7-02 rounds = FINDINGS, accept) ==")
for run, toks_expected in [("W2_d_short", 64), ("W2_d_k40", 32)]:
    ac = ACC[run]; q = REQ[run]
    s7run = S7MAP[run]
    s7ac = accept_of(os.path.join(S7, "runs", s7run, "acceptance_lines.txt"))
    s7q = req(S7, s7run)
    s7_rounds = s7q["completion_tokens"] - s7ac["accepted"]
    for dev, dr in dev_rows(run):
        gdn, win, blocks, spans = rounds_from_gdn(run, dev, dr, "verify")
        gtm_hist = collections.Counter(i(r,"gdn_tokens_max") for r in win)
        fp = all(r["label"]=="verify" and r["row_kind"]=="target" and i(r,"n_gdn")==1
                 and i(r,"n_gdn_replay")==1 and i(r,"gdn_tokens_max")<=4 for r in win)
        acc_rounds = q["completion_tokens"] - ac["accepted"]
        m, mn, mx = st.median(spans)/1e6, min(spans)/1e6, max(spans)/1e6
        mean = st.mean(spans)/1e6
        print("  %-12s dev%s gdn_total=%4d window=%4d(%%48=%d) rounds=%2d | acc-derived=%2d (completion %d - accepted %d) %s | S7-02 rounds=%2d (%s acc %.5f) %s | fp_all_rows=%s gtm_hist=%s | span_ms med=%.1f mean=%.1f min=%.1f max=%.1f" % (
            run, dev, len(gdn), len(win), len(win)%48, len(blocks),
            acc_rounds, q["completion_tokens"], ac["accepted"],
            "MATCH" if acc_rounds==len(blocks) else "DIFF",
            s7_rounds, s7run, s7ac["acceptance"],
            "same" if s7_rounds==acc_rounds else "CHANGED(finding)", fp, dict(gtm_hist), m, mean, mn, mx))

print("\n== 3) [PD] plain decode round definition: 4 checks x 2 contexts (acceptance ③; S7-02 definition verbatim) ==")
DEFN = ("DEFINITION (S7-02 finalized, reused): a plain-decode round = 48 consecutive rows per device with "
        "row_kind==target AND n_gdn==1 AND n_gdn_replay==0 AND epoch_ns inside the request decode window "
        "[t0+prompt_ms-1s, t0+wall_s+1s]; one round per emitted token; gdn_tokens_max==1 for steady steps; "
        "rows of the same round consecutive in seq. v1 label column NOT used (disclosed artifact).")
print(" ", DEFN)
pd_pass = True
for run in ["W2_n_short", "W2_n_k40"]:
    q = REQ[run]
    for dev, dr in dev_rows(run):
        gdn, win, blocks, spans = rounds_from_gdn(run, dev, dr, "decode")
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
print("  4x2 VERDICT:", "PASS" if pd_pass else "FAIL")

print("\n== 4) [OFF] OFF probes (acceptance S9-05①-series inertness) ==")
off_ok = True
for run in OFF:
    p = os.path.join(CE, "runs", run, "off_inertness.txt")
    txt = open(p).read()
    lines = dict(l.split("=",1) for l in txt.strip().splitlines() if "=" in l)
    zero = lines.get("census_file_exists") == "NO" and lines.get("p009_banner_lines","x").split()[0] == "0"
    off_ok &= zero and "OFF_VERDICT: PASS" in txt
    q = REQ[run]
    print("  %-12s census_file=%s banner=%s verdict=%s (workload executed: completion_tokens=%d)" % (
        run, lines.get("census_file_exists"), lines.get("p009_banner_lines").split()[0],
        "PASS(zero-output)" if (zero and "OFF_VERDICT: PASS" in txt) else "FAIL", q["completion_tokens"]))
print("  OFF VERDICT:", "PASS x3" if off_ok else "FAIL")

print("\n== 5) [RATIO] ON/OFF perturbation ratios (acceptance ④) vs S7 series [1.343/1.552/1.256] ==")
for shape, on, off, s7_pair in [
        ("short-verify","W2_d_short","OFF_d_short",("short_verify_on","short_verify_off")),
        ("short-decode","W2_n_short","OFF_n_short",("short_decode_on","short_decode_off")),
        ("40k-verify",  "W2_d_k40","OFF_d_k40",  ("k40_verify_on","k40_verify_off"))]:
    a, b = REQ[on], REQ[off]
    ratio = b["predicted_tps"]/a["predicted_tps"]
    s7a, s7b = req(S7, s7_pair[0]), req(S7, s7_pair[1])
    s7r = s7b["predicted_tps"]/s7a["predicted_tps"]
    same = a["content_sha256"] == b["content_sha256"]
    print("  %-13s W2: ON tps=%.3f wall=%.3fs | OFF tps=%.3f wall=%.3fs | r=tps_OFF/tps_ON=%.3f | req-wall ratio %.3f (disclosure) | greedy identical=%s" % (
        shape, a["predicted_tps"], a["wall_s"], b["predicted_tps"], b["wall_s"], ratio, a["wall_s"]/b["wall_s"], same))
    print("               S7-02 raw recompute: r=%.3f (%s/%s) | delta W2-vs-S7 = %+.1f%%" % (
        s7r, s7_pair[0], s7_pair[1], 100.0*(ratio-s7r)/s7r))
print("  NOTE: 40k-decode leg has no same-arm OFF probe (as in S7-02). Downstream proxy = max measured (1.552 series or W2 max, see report).")

print("\n== 6) [CLASS] class-wise data: per-round medians inside decode window (count / weight bytes / host us) ==")
for run in ON:
    kind = "verify" if run in ("W2_d_short","W2_d_k40") else "decode"
    print("-- %s" % run)
    for dev, dr in dev_rows(run):
        gdn, gwin, blocks, spans = rounds_from_gdn(run, dev, dr, kind)
        if not blocks: continue
        t_first = int(blocks[0][0]["epoch_ns"])
        last = blocks[-1][-1]
        t_last = int(last["epoch_ns"]) + i(last,"wall_us")*1000
        inw = [r for r in dr if t_first <= int(r["epoch_ns"]) <= t_last]
        nR = len(blocks)
        agg = collections.Counter(); aggwb = collections.Counter(); aggh = collections.Counter()
        for r in inw:
            for c in CLASSES:
                agg[c] += i(r, "n_"+c); aggh[c] += i(r, "host_us_"+c)
            for c in ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head"]:
                aggwb[c] += i(r, "wb_"+c)
        lab = collections.Counter(r["label"] for r in inw)
        rk  = collections.Counter(r["row_kind"] for r in inw)
        span_total = (t_last - t_first)/1e6
        print("   dev%s rounds=%d window_ms=%.0f rows=%d (labels=%s row_kinds=%s)" % (dev, nR, span_total, len(inw), dict(lab), dict(rk)))
        print("     GDN-block-only per-round medians: " + "  ".join("%s=%d" % (c, st.median([sum(i(rr,"n_"+c) for rr in b) for b in blocks])) for c in CLASSES))
        print("     per-round weight bytes (MB, round mean): " + "  ".join("%s=%.2f" % (c, aggwb[c]/nR/1e6) for c in ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head"]))
        print("     per-round host us (mean): " + "  ".join("%s=%.0fus" % (c, aggh[c]/nR) for c in CLASSES))
        busy = collections.Counter()
        for r in inw: busy[r["row_kind"]] += i(r,"wall_us")
        print("     row_kind slice-wall share (census-ON serialized): " + "  ".join("%s=%.1f%%" % (k, 100.0*v/((nR and span_total*1000) or 1)) for k, v in busy.items()))
        print("     window row-level coverage recount: sum_class=%d n_computed=%d" % (
            sum(agg[c] for c in CLASSES), sum(i(r,"n_computed") for r in inw)))

print("\n== 7) [MEANS] per-round class means over ALL in-window rows (device-level) ==")
for run in ON:
    lo, hi = window(run)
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
        kind = "verify" if run in ("W2_d_short","W2_d_k40") else "decode"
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
tl_lines = open(os.path.join(B, "timeline.txt")).read().strip().splitlines()
def parse(ts):
    for fmt in ("%Y-%m-%dT%H:%M:%S.%fZ", "%Y-%m-%dT%H:%M:%SZ"):
        try: return dt.datetime.strptime(ts, fmt)
        except ValueError: pass
    return None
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
for g, a, b in gaps[:5]:
    print("    %.1f s  after [%s] before [%s]" % (g, a[:70], b[:70]))
for run in ON:
    eps = sorted(int(r["epoch_ns"]) for r in DATA[run])
    mg = max((eps[k+1]-eps[k]) for k in range(len(eps)-1))/1e6
    q = REQ[run]
    print("  %-12s census row epoch max gap = %8.1f ms | request wall = %.0f s (prompt_ms=%.0f predicted_ms=%.0f)" % (
        run, mg, q["wall_s"], q["prompt_ms"], q["predicted_ms"]))

print("\n== 9) [W1] cross-window match vs W1 same-setup arms (A0_short/A0_k40) ==")
import re
for w2arm, w1arm in [("W2_d_short","A0_short"), ("W2_d_k40","A0_k40")]:
    q2, q1 = REQ[w2arm], req(W1, w1arm)
    c2 = sum(1 for l in open(glob.glob(os.path.join(CE, "census", w2arm + "-*.tsv"))[0]) if not l.startswith("#") and not l.startswith("seq"))
    c1 = sum(1 for l in open(glob.glob(os.path.join(W1, "census", w1arm + "-*.tsv"))[0]) if not l.startswith("#") and not l.startswith("seq"))
    def acc1(w1arm):
        p = os.path.join(W1, "runs", w1arm, "server.log.txt")
        ls = [l for l in open(p, errors="replace") if "draft acceptance" in l]
        return accept_of_line(ls[-1]) if ls else None
    def accept_of_line(txt):
        txt = txt.strip(); seg = txt.split("draft acceptance =")[1]
        inner = seg.split("(")[1].split(")")[0]
        return dict(accepted=int(inner.split("/")[0].split()[0]), generated=int(inner.split("/")[1].split()[0]))
    a2, a1 = ACC[w2arm], acc1(w1arm)
    print("  %s vs %s: content_sha equal=%s | census rows %d vs %d (delta %+d, %.2f%%) | wall %.3f vs %.3f s | prompt_ms %.0f vs %.0f | tps %.3f vs %.3f (%+.2f%%) | acceptance %d/%d vs %d/%d" % (
        w2arm, w1arm, q2["content_sha256"] == q1["content_sha256"], c2, c1, c2-c1, 100.0*(c2-c1)/c1,
        q2["wall_s"], q1["wall_s"], q2["prompt_ms"], q1["prompt_ms"],
        q2["predicted_tps"], q1["predicted_tps"], 100.0*(q2["predicted_tps"]-q1["predicted_tps"])/q1["predicted_tps"],
        a2["accepted"], a2["generated"], a1["accepted"], a1["generated"]))
    print("     (cross-window comparison, same day; W1 window 2026-12-20 14:10-14:51Z. NOT matched-window: treat deltas as day/cache-level corroboration)")

print("\n== 10) [LINEAGE] greedy sha genealogy table (acceptance ⑤, D2 chain continuation) ==")
for run in ON + OFF:
    q = REQ[run]
    exp = CANON[CTXOF[run]]
    print("  %-12s ctx=%-5s content_sha256=%s %s" % (run, CTXOF[run], q["content_sha256"],
          "MATCH" if q["content_sha256"] == exp else "MISMATCH(!)"))
