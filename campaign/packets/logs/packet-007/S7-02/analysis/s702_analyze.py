#!/usr/bin/env python3
# s702_analyze.py -- packet-007 S7-02 W1 analysis (raw TSV v2 -> acceptance evidence).
# ALL counts are recounted from raw rows/files (standing lesson: no cited number without recount).
# Run: python3 s702_analyze.py   (from the S7-02 bundle dir; reads arc_evidence/)
import csv, json, os, collections, statistics as st

B = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # bundle root (script lives in analysis/)
CE = os.path.join(B, "arc_evidence", "census")
RU = os.path.join(B, "arc_evidence", "runs")
CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
ON  = ["short_verify_on","short_decode_on","k40_verify_on","k40_decode_on"]
OFF = ["short_verify_off","short_decode_off","k40_verify_off"]

def rows(p):
    with open(p) as f: return list(csv.DictReader(f, delimiter="\t"))
def i(r,k): return int(r[k])
def req(run):
    return json.loads(open(os.path.join(RU,run,"requests.jsonl")).read().strip())
def accept(run):
    # last "draft acceptance = A ( X accepted / Y generated), mean len = M"
    txt = open(os.path.join(RU,run,"acceptance_lines.txt")).read().strip().splitlines()[-1]
    seg = txt.split("draft acceptance =")[1]
    a = float(seg.split("(")[0].strip())
    inner = seg.split("(")[1].split(")")[0]
    accepted = int(inner.split("/")[0].split()[0]); generated = int(inner.split("/")[1].split()[0])
    meanlen = float(seg.split("mean len =")[1].strip())
    return dict(acceptance=a, accepted=accepted, generated=generated, meanlen=meanlen, line=txt)

DATA = {run: rows(os.path.join(CE, run + ".tsv")) for run in ON}
REQ  = {run: req(run) for run in ON + OFF}

print("== 1) class-coverage raw recount: sum(11 class columns) == n_computed, per run x device ==")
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
        print("  %-16s dev%s %-36s rows=%5d  sum_class=%9d n_computed=%9d cov_gap_abs_sum=%d  %s" % (
            run, dev, dr[0]["dev_phys"], len(dr), scls, sncomp, gapsum, "MATCH" if match else "MISMATCH"))
print("  COVERAGE VERDICT:", "PASS (all arms, all devices, raw recount)" if ok else "FAIL")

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
    """kind=verify: rows n_gdn_replay>0; kind=decode: n_gdn==1 & n_gdn_replay==0.
    Window from requests timing; trim leading strays (rows of a GDN round straddling the
    window boundary -> dropped together with any partial), require 48-alignment, group."""
    lo, hi = window(run)
    if kind == "verify":
        sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")>0
    else:
        sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")==0
    gdn = [r for r in dr if sel(r)]
    win = [r for r in gdn if lo <= int(r["epoch_ns"]) <= hi]
    # strays trim: rows at head that belong to a round that started before the window
    # (its earlier rows are outside window). Detect via epoch gap > 100 ms like S6-04.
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
        else:
            last = blocks[-1][-1]
            spans.append(int(last["epoch_ns"]) + i(last,"wall_us")*1000 - starts[-1])
    return gdn, win, blocks, spans

print("\n== 2) verify-round revalidation (acceptance criterion 2) ==")
for run, toks_expected in [("short_verify_on", 64), ("k40_verify_on", 32)]:
    ac = accept(run); q = REQ[run]
    rounds_dev = ac["accepted"]  # placeholder
    for dev, dr in dev_rows(run):
        gdn, win, blocks, spans = rounds_from_gdn(run, dev, dr, "verify")
        # fingerprints of ALL window rows: replay=1 verify round rows. Steady rounds carry
        # gtm=4 (draft n-max 3 + current token); the npred-capped final round may carry fewer
        # columns (k40: gtm=2, one full 48-row round -> disclosed). Check gtm in {2,3,4}.
        gtm_hist = collections.Counter(i(r,"gdn_tokens_max") for r in win)
        fp = all(r["label"]=="verify" and r["row_kind"]=="target" and i(r,"n_gdn")==1
                 and i(r,"n_gdn_replay")==1 and i(r,"gdn_tokens_max")<=4 for r in win)
        acc_rounds = q["completion_tokens"] - ac["accepted"]  # each round emits exactly 1 mandatory token
        m, mn, mx = st.median(spans)/1e6, min(spans)/1e6, max(spans)/1e6
        print("  %-16s dev%s %-36s gdn_total=%4d window=%4d(%%48=%d) rounds=%2d | acceptance-derived rounds=%2d (completion %d - accepted %d) %s | fp_all_rows=%s gtm_hist=%s | span_ms med=%.1f min=%.1f max=%.1f" % (
            run, dev, dr[0]["dev_phys"], len(gdn), len(win), len(win)%48, len(blocks),
            acc_rounds, q["completion_tokens"], ac["accepted"],
            "MATCH" if acc_rounds==len(blocks) else "DIFF", fp, dict(gtm_hist), m, mn, mx))

print("\n== 3) plain decode round definition: 4 checks (acceptance criterion 3) ==")
DEFN = ("DEFINITION (finalized from W1 data): a plain-decode round = 48 consecutive rows per device with "
        "row_kind==target AND n_gdn==1 AND n_gdn_replay==0 AND epoch_ns inside the request decode window "
        "[t0+prompt_ms-1s, t0+wall_s+1s]; one round per emitted token; gdn_tokens_max==1 for steady steps, "
        "the first post-prompt round may carry the pp-remainder columns (short: 4). Rows of the same round "
        "are consecutive in seq. The v1 label column is NOT used (GDN slices carry label=prefill: max_ne1 is "
        "taken over all nodes incl. state tensors ~5120; disclosed instrument artifact).")
print(" ", DEFN)
for run in ["short_decode_on", "k40_decode_on"]:
    q = REQ[run]
    for dev, dr in dev_rows(run):
        gdn, win, blocks, spans = rounds_from_gdn(run, dev, dr, "decode")
        gtm = collections.Counter(i(r,"gdn_tokens_max") for r in win)
        pre = [r for r in gdn if int(r["epoch_ns"]) < (q["t0"]+q["prompt_ms"]/1000.0-1.0)*1e9]
        pre_gtm = collections.Counter(i(r,"gdn_tokens_max") for r in pre)
        # CHECK 1 divisibility: total rows and window rows after stray trim
        c1 = (len(gdn) % 48 == 0)
        # CHECK 2 token match
        c2 = len(blocks) == q["completion_tokens"]
        # CHECK 3 gap periodicity: med vs p10/p90 of spans excluding last round
        srt = sorted(spans[:-1]) if len(spans) > 2 else sorted(spans)
        m = st.median(spans)/1e6
        p10 = srt[max(0,len(srt)//10)]/1e6; p90 = srt[min(len(srt)-1,(9*len(srt))//10)]/1e6
        c3 = (p90/p10) < 2.0 if p10 > 0 else False
        # CHECK 4 fingerprint: every window row matches; gtm<=8 in window (1 steady + first-round remainder)
        c4 = all(r["row_kind"]=="target" and i(r,"n_gdn")==1 and i(r,"n_gdn_replay")==0
                 and i(r,"gdn_tokens_max")<=8 for r in win) and all(i(r,"n_gdn_replay")==0 for r in gdn)
        print("  %-16s dev%s %-36s gdn_total=%4d(%%48=%d) window_rows=%4d rounds=%2d | C1=%s C2(toks=%d)=%s C3(p90/p10=%.2f)=%s C4=%s" % (
            run, dev, dr[0]["dev_phys"], len(gdn), len(gdn)%48, len(win), len(blocks),
            c1, q["completion_tokens"], c2, p90/p10 if p10 else -1, c3, c4))
        print("       window gtm hist=%s  pre-window gtm hist=%s  span_ms med=%.1f p10=%.1f p90=%.1f" % (
            dict(gtm), dict(pre_gtm), m, p10, p90))

print("\n== 4) OFF probes (acceptance criterion 5) ==")
for run in OFF:
    p = os.path.join(RU, run, "census_off_probe.txt")
    txt = open(p).read()
    newf = [l for l in txt.splitlines() if l.startswith("census_dir_new_files")][0]
    bann = [l for l in txt.splitlines() if l.startswith("server_log_p006_census_lines")][0]
    comp = [l for l in txt.splitlines() if l.startswith("workload_executed")][0]
    zero = newf == "census_dir_new_files=[]" and bann == "server_log_p006_census_lines=0"
    print("  %-16s %s %s %s  %s" % (run, newf, bann, comp, "PASS(zero-output)" if zero else "FAIL"))

print("\n== 5) ON/OFF perturbation ratios (acceptance criterion 6) ==")
for shape, on, off in [("short-verify","short_verify_on","short_verify_off"),
                       ("short-decode","short_decode_on","short_decode_off"),
                       ("40k-verify",  "k40_verify_on","k40_verify_off")]:
    a, b = REQ[on], REQ[off]
    ratio = b["predicted_tps"]/a["predicted_tps"]
    same = a["content_sha256"] == b["content_sha256"]
    print("  %-13s ON tps=%.3f wall=%.3fs | OFF tps=%.3f wall=%.3fs | decode-phase census-ON/OFF inflation = tps_OFF/tps_ON = %.3f | request-wall ratio %.3f (prefill-dominated, disclosure only) | greedy content identical=%s" % (
        shape, a["predicted_tps"], a["wall_s"], b["predicted_tps"], b["wall_s"], ratio, a["wall_s"]/b["wall_s"], same))

print("\n== 6) class-wise first data: per-round medians inside decode window (count / weight bytes / host us) ==")
# attribution: rows between consecutive round-head rows (same device) belong to the round started at the head.
# window ends at the last round's last row + wall (rounds = 48 GDN rows + all interposed rows).
for run in ON:
    kind = "verify" if "verify" in run else "decode"
    q = REQ[run]
    lo, hi = window(run)
    print("-- %s" % run)
    for dev, dr in dev_rows(run):
        gdn, gwin, blocks, spans = rounds_from_gdn(run, dev, dr, kind)
        if not blocks: continue
        t_first = int(blocks[0][0]["epoch_ns"])
        last = blocks[-1][-1]
        t_last = int(last["epoch_ns"]) + i(last,"wall_us")*1000
        # all rows of this device between first round head and last round end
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
        print("   dev%s %-36s rounds=%d window_ms=%.0f rows=%d (labels=%s row_kinds=%s)" % (
            dev, dr[0]["dev_phys"], nR, span_total, len(inw), dict(lab), dict(rk)))
        print("     GDN-block-only per-round medians (the 48 round rows; see section 7 for all-row means): " + "  ".join("%s=%d" % (c, st.median([sum(i(rr,"n_"+c) for rr in b) for b in blocks])) for c in CLASSES))
        print("     per-round weight bytes (MB, round mean over window): " + "  ".join("%s=%.2f" % (c, aggwb[c]/nR/1e6) for c in ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head"]))
        print("     per-round host us (mean): " + "  ".join("%s=%.0fus" % (c, aggh[c]/nR) for c in CLASSES))
        # device-side busy (census ON wall=entry+wait) share of the window, by row_kind
        busy = collections.Counter()
        for r in inw: busy[r["row_kind"]] += i(r,"wall_us")
        print("     row_kind slice-wall share (census-ON serialized): " + "  ".join("%s=%.1f%%" % (k, 100.0*v/((nR and span_total*1000) or 1)) for k, v in busy.items()) + "  (inter-row gap = host-side upper bound; per-device serialized)")
        print("     window row-level coverage recount: sum_class=%d n_computed=%d (device rows in window)" % (
            sum(agg[c] for c in CLASSES), sum(i(r,"n_computed") for r in inw)))

print("\n== 7) per-round class means over ALL in-window rows (device-level) + in/out window FA split ==")
# window here = requests-timing window on every row of the device (not only GDN blocks).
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
        kind = "verify" if "verify" in run else "decode"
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
print("   NOTE (disclosed observation, measurement-only): mv_q4k / mv_q6k classes never fired in ANY W1 row")
print("   (all MUL_MAT nodes in this fork's graph carry f16-typed src[1]; weight bytes land in wb_mv_f16,")
print("   e.g. pp FA-slice rows med 251 MB). Classification semantics interpretation is S7-04 desk work.")

print("\n== 8) GPU time and longest silence (acceptance criterion 7) ==")
tl_lines = open(os.path.join(B, "timeline.txt")).read().strip().splitlines()
import datetime as dt
def parse(ts): return dt.datetime.strptime(ts, "%Y-%m-%dT%H:%M:%S.%fZ")
evs = []
for ln in tl_lines:
    ts, rest = ln.split(" ", 1)
    evs.append((parse(ts), rest))
gaps = [((evs[k+1][0]-evs[k][0]).total_seconds(), evs[k][1], evs[k+1][1]) for k in range(len(evs)-1)]
gaps.sort(reverse=True)
print("  batch span: %s .. %s = %.1f min wall (window incl. guards/loads)" % (
    tl_lines[0].split(" ")[0], tl_lines[-1].split(" ")[0],
    (evs[-1][0]-evs[0][0]).total_seconds()/60))
print("  top timeline gaps (operator-visible silence):")
for g, a, b in gaps[:4]:
    print("    %.1f s  after [%s] before [%s]" % (g, a[:60], b[:60]))
for run in ON:
    rs = DATA[run]
    eps = sorted(int(r["epoch_ns"]) for r in rs)
    mg = max((eps[k+1]-eps[k]) for k in range(len(eps)-1))/1e6
    q = REQ[run]
    print("  %-16s census row epoch max gap = %8.1f ms | request wall = %.0f s (prompt_ms=%.0f predicted_ms=%.0f)" % (
        run, mg, q["wall_s"], q["prompt_ms"], q["predicted_ms"]))
