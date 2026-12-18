#!/usr/bin/env python3
# s703_analyze.py -- packet-007 S7-03 W2 (108k) analysis (raw TSV v2 + VRAM poll + JIT snaps).
# Derived from S7-02 s702_analyze.py (campaign/packets/logs/packet-007/S7-02/analysis/) with
# acceptance criteria 8 (load/page-cache/VRAM vs premise arithmetic) and 9 (JIT traces) added.
# ALL counts are recounted from raw rows/files (standing lesson).
import csv, json, os, collections, statistics as st
import datetime as dt

B = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # bundle root
CE = os.path.join(B, "arc_evidence", "census")
RU = os.path.join(B, "arc_evidence", "runs")
CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
ON  = ["k108_verify_on","k108_decode_on"]
MOD_B60, MOD_A770 = 25669140480, 17079205888   # module size -> card (measured idle mapping in phase0)

def rows(p):
    with open(p) as f: return list(csv.DictReader(f, delimiter="\t"))
def i(r,k): return int(r[k])
def req(run):
    return json.loads(open(os.path.join(RU,run,"requests.jsonl")).read().strip())
def accept(run):
    txt = open(os.path.join(RU,run,"acceptance_lines.txt")).read().strip().splitlines()[-1]
    seg = txt.split("draft acceptance =")[1]
    inner = seg.split("(")[1].split(")")[0]
    accepted = int(inner.split("/")[0].split()[0]); generated = int(inner.split("/")[1].split()[0])
    meanlen = float(seg.split("mean len =")[1].strip())
    return dict(accepted=accepted, generated=generated, meanlen=meanlen, line=txt)

DATA = {run: rows(os.path.join(CE, run + ".tsv")) for run in ON}
REQ  = {run: req(run) for run in ON + ["k108_warm"] + (["k108_verify_off"] if os.path.isdir(os.path.join(RU,"k108_verify_off")) else [])}

print("== 1) class-coverage raw recount (acceptance 4 via S7-02 form): sum(11 class cols) == n_computed ==")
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
        print("  %-16s dev%s %-36s rows=%5d sum_class=%10d n_computed=%10d cov_gap_abs=%d %s" % (
            run, dev, dr[0]["dev_phys"], len(dr), scls, sncomp, gapsum, "MATCH" if match else "MISMATCH"))
print("  COVERAGE VERDICT:", "PASS" if ok else "FAIL",
      "| total data rows:", sum(len(DATA[r]) for r in ON))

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
        else:
            last = blocks[-1][-1]
            spans.append(int(last["epoch_ns"]) + i(last,"wall_us")*1000 - starts[-1])
    return gdn, win, blocks, spans

print("\n== 2) verify-round revalidation at 108k (acceptance 2, context-specific) ==")
for run in ["k108_verify_on"]:
    ac = accept(run); q = REQ[run]
    for dev, dr in dev_rows(run):
        gdn, win, blocks, spans = rounds_from_gdn(run, dev, dr, "verify")
        gtm_hist = collections.Counter(i(r,"gdn_tokens_max") for r in win)
        fp = all(r["label"]=="verify" and r["row_kind"]=="target" and i(r,"n_gdn")==1
                 and i(r,"n_gdn_replay")==1 and i(r,"gdn_tokens_max")<=4 for r in win)
        acc_rounds = q["completion_tokens"] - ac["accepted"]
        m, mn, mx = st.median(spans)/1e6, min(spans)/1e6, max(spans)/1e6
        print("  %-16s dev%s gdn_total=%4d window=%4d(%%48=%d) rounds=%2d | acceptance-derived=%2d (completion %d - accepted %d) %s | fp=%s gtm=%s | span_ms med=%.1f min=%.1f max=%.1f" % (
            run, dev, len(gdn), len(win), len(win)%48, len(blocks), acc_rounds,
            q["completion_tokens"], ac["accepted"], "MATCH" if acc_rounds==len(blocks) else "DIFF",
            fp, dict(gtm_hist), m, mn, mx))

print("\n== 3) plain-decode round 4 checks at 108k (acceptance 10 via S7-02 finalized definition, context-specific re-verify) ==")
print("  definition under test (S7-02 finalized): 48 consecutive rows/device, row_kind==target & n_gdn==1 &")
print("  n_gdn_replay==0 inside request decode window; 1 round = 1 emitted token; first post-prompt round may")
print("  carry pp-remainder columns (context-specific gtm: observed below; short was 4, 40k was 4).")
for run in ["k108_decode_on"]:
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
        print("  %-16s dev%s gdn_total=%4d(%%48=%d) window_rows=%4d rounds=%2d | C1=%s C2(toks=%d)=%s C3(p90/p10=%.2f)=%s C4=%s" % (
            run, dev, len(gdn), len(gdn)%48, len(win), len(blocks), c1, q["completion_tokens"], c2,
            p90/p10 if p10 else -1, c3, c4))
        print("       window gtm hist=%s pre-window gtm hist=%s span_ms med=%.1f p10=%.1f p90=%.1f" % (
            dict(gtm), dict(pre_gtm), m, p10, p90))

print("\n== 4) OFF probes (acceptance 5): warm + verify_off if run ==")
for run in ["k108_warm"] + (["k108_verify_off"] if os.path.isdir(os.path.join(RU,"k108_verify_off")) else []):
    p = os.path.join(RU, run, "census_off_probe.txt")
    if not os.path.exists(p):
        print("  %-16s (not run)" % run); continue
    txt = open(p).read()
    newf = [l for l in txt.splitlines() if l.startswith("census_dir_new_files")][0]
    bann = [l for l in txt.splitlines() if l.startswith("server_log_p006_census_lines")][0]
    comp = [l for l in txt.splitlines() if l.startswith("workload_executed")][0]
    zero = newf == "census_dir_new_files=[]" and bann == "server_log_p006_census_lines=0"
    print("  %-16s %s %s %s %s" % (run, newf, bann, comp, "PASS(zero-output)" if zero else "FAIL"))

print("\n== 5) perturbation ratio (acceptance 6) ==")
if os.path.isdir(os.path.join(RU,"k108_verify_off")):
    a, b = REQ["k108_verify_on"], REQ["k108_verify_off"]
    print("  108k-verify MEASURED: ON tps=%.3f wall=%.1fs | OFF tps=%.3f wall=%.1fs | tps_OFF/tps_ON=%.3f | greedy identical=%s" % (
        a["predicted_tps"], a["wall_s"], b["predicted_tps"], b["wall_s"], b["predicted_tps"]/a["predicted_tps"],
        a["content_sha256"]==b["content_sha256"]))
else:
    print("  108k arm not run in-window; reference = S7-02 40k-verify 1.256 (plan-permitted).")
a, w = REQ["k108_verify_on"], REQ["k108_warm"]
print("  disclosure-only warm-vs-measure (same shape, warm has JIT+cold-load, census OFF but non-measurement):")
print("    warm tps=%.3f prompt_ms=%.0f wall=%.1fs | verify_on tps=%.3f prompt_ms=%.0f wall=%.1fs | content identical=%s" % (
    w["predicted_tps"], w["prompt_ms"], w["wall_s"], a["predicted_tps"], a["prompt_ms"], a["wall_s"],
    w["content_sha256"]==a["content_sha256"]))

print("\n== 6) class-wise 108k data: per-round means over ALL in-window rows (device-level) ==")
for run in ON:
    lo, hi = window(run)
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
        print("  %s dev%s nR=%d rows=%d | count/round: %s" % (run, dev, nR, len(dr),
            " ".join("%s=%.0f" % (c, agg[c]/nR) for c in CLASSES if agg[c])))
        print("         wb MB/round: %s | host us/round: %s" % (
            " ".join("%s=%.2f" % (c, wb[c]/nR/1e6) for c in ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head"] if wb[c]),
            " ".join("%s=%.0f" % (c, hh[c]/nR) for c in CLASSES if hh[c])))

print("\n== 7) load / JIT evidence (acceptance 8-load, 9) ==")
import re
tl_lines = open(os.path.join(B, "timeline.txt")).read().strip().splitlines()
def parse(ts): return dt.datetime.strptime(ts, "%Y-%m-%dT%H:%M:%S.%fZ")
for ln in tl_lines:
    if any(k in ln for k in ("server_healthy", "jit_pre", "jit_post", "vram_postload")):
        print("  TL:", ln)
for run in ON + ["k108_warm"] + (["k108_verify_off"] if os.path.isdir(os.path.join(RU,"k108_verify_off")) else []):
    d = os.path.join(RU, run)
    jb = open(os.path.join(d,"jit_before.txt")).read().strip()
    ja = open(os.path.join(d,"jit_after.txt")).read().strip()
    q = REQ[run]
    rs = None
    if run in ON:
        eps = sorted(int(r["epoch_ns"]) for r in DATA[run])
        gaps = sorted(((eps[k+1]-eps[k])/1e6 for k in range(len(eps)-1)), reverse=True)
        rs = "census_row_max_gap_ms=%.0f top3=%s" % (gaps[0], [int(g) for g in gaps[:3]])
    print("  %-16s | %s -> %s | prompt_ms=%.0f predicted_ms=%.0f tps=%.3f | %s" % (
        run, jb.split(" at=")[0], ja.split(" at=")[0], q["prompt_ms"], q["predicted_ms"], q["predicted_tps"], rs or "(census OFF)"))

print("\n== 8) VRAM measurement vs premise estimate (acceptance 8) ==")
# parse vram_poll.tsv: lines '<ts> MOD drv=.. dev=.. mod=.. size=.. free=.. keep=1' plus OK lines
def dev_used(path):
    # one sample per timestamp group; groups with a duplicated card (manual post-load marker rows
    # appended between poller ticks) or a missing card are skipped and counted.
    samples = []
    skipped = 0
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
for run in ON:
    d = os.path.join(RU, run)
    q = REQ[run]
    samples, skipped = dev_used(os.path.join(d, "vram_poll.tsv"))
    if not samples:
        print("  %-16s no poller samples!" % run); continue
    # phases by clock: idle = min sample; post-load = max sample BEFORE request_send;
    # fullctx plateau = median over samples in [t0+prompt_ms-10s, t0+wall_s] (KV~full 108k: tail of
    # prefill + decode; at 108k this window is short - decode of 32 tokens is ~5-15 s);
    # peak = max. Cross-check: vram_postload.txt OK line.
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
    ptok = q["prompt_tokens"]
    kibtok = growth/1024.0/ptok if ptok else -1
    est43 = 43.0*1024*ptok
    vpl = open(os.path.join(d,"vram_postload.txt")).read().strip()
    print("  %-16s samples=%d (plateau window samples=%d, skipped groups=%d)" % (run, len(samples), len(dec), skipped))
    print("    B60  total=%.1f GiB | idle=%.0f MiB post-load=%.1f MiB plateau=%.1f MiB peak=%.1f MiB (peak free=%.1f MiB)" % (
        MOD_B60/2**30, idle['B60']/1048576, post['B60']/1048576, plate['B60']/1048576, peak['B60']/1048576, (MOD_B60-peak['B60'])/1048576))
    print("    A770 total=%.1f GiB | idle=%.0f MiB post-load=%.1f MiB plateau=%.1f MiB peak=%.1f MiB (peak free=%.1f MiB)" % (
        MOD_A770/2**30, idle['A770']/1048576, post['A770']/1048576, plate['A770']/1048576, peak['A770']/1048576, (MOD_A770-peak['A770'])/1048576))
    print("    sum(both): idle=%.0f MiB post-load=%.1f MiB plateau=%.1f MiB peak=%.1f MiB | growth(plateau-post_load)=%.1f MiB | independent vram_postload.txt: %s" % (
        didle/1048576, dpost/1048576, dplate/1048576, dpeak/1048576, growth/1048576, vpl))
    print("    arithmetic: prompt_tokens=%d => request-phase growth=%.3f KiB/token | premise slope-class 43 KiB/tok predicts %.1f MiB if capacity were request-proportional (ratio %.2fx) | nominal 26.0 KiB/tok predicts %.1f MiB" % (
        ptok, kibtok, est43/1048576, growth/est43 if est43 else -1, 26.0*1024*ptok/1048576))
    print("    NOTE load-time reserve (server log -lv 4, k108_warm): llama_kv_cache 'Meta() KV buffer size' 4160.00+1088.01 MiB, indexer KV 'size = 262144 cells', sched_reserve compute buffer 3245.12 MiB - ctx 262144-sized reserve is paid at LOAD time, so request-phase growth at 108k is workspace/FA/verify-graph, not KV.")

print("\n== 9) GPU time and longest silence (acceptance 7) ==")
evs = []
for ln in tl_lines:
    ts, rest = ln.split(" ", 1)
    evs.append((parse(ts), rest))
gaps = [((evs[k+1][0]-evs[k][0]).total_seconds(), evs[k][1], evs[k+1][1]) for k in range(len(evs)-1)]
gaps.sort(reverse=True)
print("  batch span: %s .. %s = %.1f min wall" % (tl_lines[0].split(" ")[0], tl_lines[-1].split(" ")[0],
      (evs[-1][0]-evs[0][0]).total_seconds()/60))
print("  top timeline gaps (operator-visible silence):")
for g, a, b in gaps[:4]:
    print("    %.1f s after [%s] before [%s]" % (g, a[:60], b[:60]))
for run in ON:
    rs = DATA[run]
    eps = sorted(int(r["epoch_ns"]) for r in rs)
    mg = max((eps[k+1]-eps[k]) for k in range(len(eps)-1))/1e6
    q = REQ[run]
    print("  %-16s census row epoch max gap = %8.1f ms | request wall = %.0f s (prompt_ms=%.0f predicted_ms=%.0f)" % (
        run, mg, q["wall_s"], q["prompt_ms"], q["predicted_ms"]))
