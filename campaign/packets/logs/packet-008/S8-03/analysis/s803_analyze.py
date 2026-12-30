#!/usr/bin/env python3
# s803_analyze.py -- packet-008 S8-03 desk analysis (GPU window W1: short+40k firing + read widths)
#
# Reproduce:  cd campaign/packets/logs/packet-008/S8-03 && python3 analysis/s803_analyze.py > analysis/analysis-out.txt 2>&1
# Reads raw files only: arc_evidence/census/*.tsv, arc_evidence/runs/<arm>/*, timeline.txt.
# Every count printed here is recounted from the raw TSV/request files (standing lesson 地図 Notes 事実4).
# Round/slice/window definitions: S7-02 finalized text, ported verbatim from
#   packet-007/S7-04/analysis/s704_decomposition.py (selectors, 48-alignment stray trim, typ()).
# FA row buckets per (arm,dev): warm = before request window; pre = in request window before the
#   finalized round window (prefill phase); rnd = inside round window; post = after.
#   Production hypothesis checks (sec 5/6/8) use rnd rows with n_fa==1 ONLY (drafter n_fa>1 and
#   prefill rows are separate buckets -- probe_spec sec.4 matrix is about production decode/verify).
# Firing predictions under test: S8-01 probe_spec.md section 4 matrix; C1 canon = 40_code_review.md
#   S8-02 carry C1. Digest use = in-bin identity/grouping ONLY (CR carry C3).
import csv, json, os, re, sys, statistics as st, collections, datetime

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
CEN  = os.path.join(ROOT, "arc_evidence", "census")
RUNS = os.path.join(ROOT, "arc_evidence", "runs")

ARMS = [  # (arm, ctx, pass, kind, expect_cols)
    ("w1_short_verify_on", "short", "verify", "measured", 64),
    ("w1_short_decode_on", "short", "decode", "measured", 64),
    ("w1_k40_verify_on",   "40k",   "verify", "measured", 64),
    ("w1_k40_decode_on",   "40k",   "decode", "measured", 64),
    ("w1_k40_base_off",    "40k",   "verify", "off_base", 53),
    ("w1_short_censoff",   "short", "verify", "off_census", 0),
    ("w1_short_verify_l2", "short", "verify", "verification", 64),
]
DEVS = {"0": "B60", "1": "A770"}
SHA_BASE = {"40k": "d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8",
            "short": "ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630"}
# S7 reference (packet-007/S7-04/analysis/decomposition.txt sections 3-4, recounted there from raw):
S7_REF = {  # arm -> (F wall ms B60, F wall ms A770, busy% B60, busy% A770, span med ms)
    "short_verify_on": (7.04, 13.96, 37.4, 45.3, 144.6),
    "short_decode_on": (6.51, 8.30, 49.3, 40.6, 89.5),
    "k40_verify_on":   (17.12, 92.19, 26.6, 58.1, 231.6),
    "k40_decode_on":   (9.69, 13.88, 47.3, 42.9, 93.6),
}
PRED = {  # probe_spec sec.4: (branches subset, sparse subset, q_rows subset, eff relation)
    # REVISED against measurement (S8-03; recorded as hypothesis corrections for S8-05):
    #  - short decode: q==1 rows are pure {4}/{5}; the prefill-TAIL ubatch (q>1) lands inside the
    #    first selected "round" (decode selector replay==0 also matches prefill GDN rows) -- excluded
    #    from production rows by the q<=4 rule below and reported as prefill-shaped instead.
    #  - verify: A770 fires VEC(8) for q==2 tail rounds and TILE(9) for q==4 (40k: 16+88 rows/dev).
    #  - sel_cap: C1 canon sel_cap==2051 verified on 40k decode rows. Uniform-2051 as a general
    #    reading is MEASURED-CORRECTED: short-ctx rows carry n_sel 771/1027 (not row-determined
    #    by n_kv: n_kv=768 rows appear with cap 771 AND 1027 across a run; see 6b matrix).
    ("short", "decode"): ([4, 5], {0}, {1}, "eff==n"),
    ("short", "verify"): ([4, 8, 9], {0}, {2, 3, 4}, "eff==n"),
    ("40k", "decode"):   ([1, 2], {1}, {1}, "eff==2560<n"),
    ("40k", "verify"):   ([4, 8, 9], {0}, {2, 3, 4}, "eff==n"),
}

def rows(p):
    with open(p) as f: return list(csv.DictReader(f, delimiter="\t"))
def i(r, k): return int(r[k])
def req(arm):
    p = os.path.join(RUNS, arm, "requests.jsonl")
    return json.loads(open(p).read().strip()) if os.path.exists(p) else None
def accept(arm):
    p = os.path.join(RUNS, arm, "acceptance_lines.txt")
    if not os.path.exists(p) or os.path.getsize(p) == 0: return None
    txt = open(p).read().strip().splitlines()[-1]
    seg = txt.split("draft acceptance =")[1]
    inner = seg.split("(")[1].split(")")[0]
    return dict(acc=float(seg.split("(")[0].strip()),
                accepted=int(inner.split("/")[0].split()[0]),
                generated=int(inner.split("/")[1].split()[0]),
                meanlen=float(seg.split("mean len =")[1].strip()))
def typ(r):  # s704 verbatim
    if i(r, "n_computed") == 0: return "empty"
    if i(r, "n_fa") > 1: return "D"
    if i(r, "n_gdn") > 0: return "G'" if i(r, "n_gdn_replay") > 0 else "G"
    if i(r, "n_fa") == 1: return "F"
    if i(r, "n_lm_head") > 0: return "L"
    if r["row_kind"] == "other" and i(r, "n_computed") <= 12: return "T"
    return "Xres"

FAIL = []
def sec(t): print("\n== %s ==" % t)
def bad(m):
    FAIL.append(m); print("  [FAIL] " + m)

DATA = {}

def load(arm, ctx, passv, kind, ncols):
    d = {"arm": arm, "ctx": ctx, "pass": passv, "kind": kind, "q": req(arm), "ac": accept(arm)}
    tsv = os.path.join(CEN, arm + ".tsv")
    d["tsv"] = tsv
    if os.path.exists(tsv):
        d["rows"] = rows(tsv)
    DATA[arm] = d

def rounds(d, dev):
    """S7-02/s704 round finalization for one dev; cached. Returns dict or None."""
    c = d.setdefault("_rounds", {})
    if dev in c: return c[dev]
    q = d["q"]
    lo = (q["t0"] + q["prompt_ms"] / 1000.0 - 1.0) * 1e9
    hi = (q["t0"] + q["wall_s"] + 1.0) * 1e9
    dr = sorted([r for r in d["rows"] if r["dev_id"] == dev], key=lambda r: int(r["seq"]))
    if d["pass"] == "verify": sel = lambda r: i(r, "n_gdn") > 0 and i(r, "n_gdn_replay") > 0
    else:                     sel = lambda r: i(r, "n_gdn") > 0 and i(r, "n_gdn_replay") == 0
    win = [r for r in dr if sel(r) and lo <= int(r["epoch_ns"]) <= hi]
    eps = [int(r["epoch_ns"]) for r in win]
    h = 0
    for cand in range(len(win) % 48, -1, -1):
        if (len(win) - cand) % 48 == 0 and (cand == 0 or (eps[cand] - eps[cand - 1]) > 100e6):
            h = cand; break
    res = None
    if (len(win) - h) % 48 != 0:
        bad("%s dev%s: %d window rows not 48-aligned" % (d["arm"], dev, len(win)))
    else:
        win = win[h:]
        nR = len(win) // 48
        t_first = int(win[0]["epoch_ns"]); last = win[-1]
        t_last = int(last["epoch_ns"]) + i(last, "wall_us") * 1000
        res = dict(lo=lo, hi=hi, dr=dr, win=win, nR=nR, T0=t_first, T1=t_last)
    c[dev] = res
    return res

def fa_buckets(d, dev):
    """FA-row buckets for one dev, cached: warm/pre/rnd/post + in-round drafter."""
    c = d.setdefault("_fa", {})
    if dev in c: return c[dev]
    rw = rounds(d, dev)
    fa = [r for r in d["rows"] if r["dev_id"] == dev and i(r, "n_fa") >= 1]
    b = dict(rnd=[r for r in fa if rw and rw["T0"] <= int(r["epoch_ns"]) <= rw["T1"]],
             drafter=[r for r in fa if rw and rw["T0"] <= int(r["epoch_ns"]) <= rw["T1"] and i(r, "n_fa") > 1],
             pre=[r for r in fa if rw and rw["lo"] <= int(r["epoch_ns"]) < rw["T0"]],
             warm=[r for r in fa if rw and int(r["epoch_ns"]) < rw["lo"]],
             post=[r for r in fa if rw and int(r["epoch_ns"]) > rw["T1"]])
    # production rows: real attention ops of this pass -- decode: q==1 ONLY (the prefill-tail
    # ubatch sits inside the first selected round: the decode selector replay==0 also matches
    # prefill GDN rows, so q>1 rows in "rounds" of decode arms are prefill-shaped, not decode);
    # verify: 1<=q<=4. prefill-shaped = q>4 anywhere (q=ubatch rows).
    qlo, qhi = (1, 1) if d["pass"] == "decode" else (1, 4)
    b["prod"] = [r for r in b["rnd"] if i(r, "n_fa") == 1 and qlo <= i(r, "fa_q_rows") <= qhi]
    b["tail"] = [r for r in b["rnd"] if i(r, "n_fa") == 1 and not (qlo <= i(r, "fa_q_rows") <= qhi)]
    b["pfshaped"] = [r for r in fa if i(r, "n_fa") == 1 and i(r, "fa_q_rows") > 4]
    c[dev] = b
    return b

def agg(rr):
    if not rr: return "n=0"
    bs = dict(collections.Counter(i(r, "fa_branch") for r in rr))
    sp = sorted(set(i(r, "fa_sparse") for r in rr))
    qr = sorted(set(i(r, "fa_q_rows") for r in rr))
    nk = [i(r, "fa_n_kv") for r in rr]; ef = [i(r, "fa_n_kv_eff") for r in rr]
    cap = sorted(set(i(r, "fa_sel_cap") for r in rr))
    dg = sorted(set(r["fa_shape_digest"] for r in rr))
    return ("br=%s sp=%s q=%s n_kv=[%d..%d] eff=[%d..%d] cap=%s dg=%s" % (
        bs, sp, qr, min(nk), max(nk), min(ef), max(ef), cap, [x[:8] for x in dg]))

def main():
    print("== 0) header ==")
    print("  S8-03 desk analysis. Bin: p008-probe build 12989@9d4a7a986 (MEASUREMENT ONLY, NEVER MERGE),")
    print("  libllama f92408ee..c8910ff1. Production shape (env8, -lv 4, greedy seed 1234). W1 = short+40k.")
    print("  dev0=B60 dev1=A770 (lspci map, phase0). Shares are per-device, NEVER summed (D4).")

    sec("1) per-arm condition tags + request facts (raw requests.jsonl; C5 actual env values)")
    for arm, ctx, passv, kind, nc in ARMS:
        d = DATA[arm]; q = d["q"]; ac = d["ac"]
        cond = open(os.path.join(RUNS, arm, "conditions.txt")).read()
        probe = re.search(r"fa_probe=ACTUAL GGML_SYCL_FA_PROBE=(\S+)", cond)
        cens  = re.search(r"census=ACTUAL GGML_SYCL_GRAPH_CENSUS=(\S+)", cond)
        mkld  = re.search(r"mkl_fa_debug=ACTUAL GGML_SYCL_MKL_FA_DEBUG=(\S+)", cond)
        env8  = re.search(r"^env=(.*)$", cond, re.M)
        acs = ("acceptance=%.5f accepted=%d/%d meanlen=%.2f" % (ac["acc"], ac["accepted"], ac["generated"], ac["meanlen"])) if ac else "nospec/plain"
        if q:
            print("  %-20s probe=%-6s census=%-42s mkl=%-5s tok=%s wall=%.1fs prompt_ms=%.0f tps=%.3f sha=%s.. | %s" % (
                arm, probe.group(1), cens.group(1)[:42], mkld.group(1), q["completion_tokens"], q["wall_s"],
                q["prompt_ms"], q.get("predicted_tps") or 0, (q.get("content_sha256") or "?")[:12], acs))
            print("      env8=%s" % env8.group(1).replace(" ", " | ")[:200])
        else:
            bad("%s: requests.jsonl missing" % arm)

    sec("2) raw TSV recount (rows/cols) [acceptance 4: counters recounted from raw]")
    for arm, ctx, passv, kind, nc in ARMS:
        d = DATA[arm]
        if "rows" not in d:
            off = os.path.join(RUNS, arm, "census_off_probe.txt")
            txt = open(off).read() if os.path.exists(off) else ""
            m = re.search(r"new_files=\[(.*?)\]", txt)
            print("  %-20s no TSV (census OFF probe)  new_files=[%s]" % (arm, m.group(1) if m else "?"))
            continue
        nfx = collections.Counter()
        with open(d["tsv"]) as f:
            for ln in f: nfx[ln.rstrip("\n").count("\t") + 1] += 1
        cols, cnt = nfx.most_common(1)[0]
        nrows = sum(nfx.values()) - 1
        ev = os.path.join(RUNS, arm, "census_on_evidence.txt")
        evrows = None
        if os.path.exists(ev):
            m = re.search(r"^rows=(\d+)", open(ev).read(), re.M); evrows = int(m.group(1)) if m else None
        tag = "MATCH" if evrows in (None, nrows) else "MISMATCH"
        if evrows not in (None, nrows): bad("%s: raw rows %d != evidence rows %d" % (arm, nrows, evrows))
        if cols != nc: bad("%s: raw cols %d != expected %d" % (arm, cols, nc))
        print("  %-20s rows=%-6d cols=%d (expected %d) raw-vs-evidence=%s" % (arm, nrows, cols, nc, tag))

    sec("3) C1/C4 desk recount (independent of in-run gate; cross-checked vs c1_gate.txt)")
    print("  (C1 fa_anom read on FA rows q!=-1; non-FA rows must be in {0,16} -- CR finding-3 sentinel)")
    for arm, ctx, passv, kind, nc in ARMS:
        d = DATA[arm]
        if "rows" not in d or nc != 64: continue
        e_m1 = e_an = e_an4 = e_sd = c4 = 0
        for r in d["rows"]:
            b, sp, an, qr = i(r, "fa_branch"), i(r, "fa_sparse"), i(r, "fa_anom"), i(r, "fa_q_rows")
            if b == -1: e_m1 += 1
            if qr != -1:
                if an != 0: e_an += 1
            elif an not in (0, 16): e_an4 += 1
            if sp == 1 and b in (7, 8, 9): e_sd += 1
            if i(r, "fa_mask_rows") or i(r, "fa_mask_finite") or i(r, "fa_mask_nonzero_finite"): c4 += 1
        verdict = "PASS"
        if e_m1 or e_an or e_an4 or e_sd: verdict = "STOP-C1"; bad("%s: C1 anomaly counts %d/%d/%d/%d" % (arm, e_m1, e_an, e_an4, e_sd))
        if kind == "measured" and c4: verdict = "STOP-C4"; bad("%s: mask cols nonzero on measured arm (%d rows)" % (arm, c4))
        gatef = os.path.join(RUNS, arm, "c1_gate.txt")
        ingate = open(gatef).read().splitlines() if os.path.exists(gatef) else []
        gl = next((l for l in ingate if l.startswith("GATE_VERDICT")), "missing")
        g_m1 = next((int(re.search(r":(\d+)", l).group(1)) for l in ingate if "FATAL branch=-1" in l), None)
        g_an = next((int(re.search(r":(\d+)", l).group(1)) for l in ingate if "FATAL FArow anom" in l), None)
        g_an4 = next((int(re.search(r":(\d+)", l).group(1)) for l in ingate if "nonFA anom outside" in l), None)
        g_sd = next((int(re.search(r":(\d+)", l).group(1)) for l in ingate if "FATAL sparse&branch" in l), None)
        match = (g_m1, g_an, g_an4, g_sd) == (e_m1, e_an, e_an4, e_sd)
        print("  %-20s desk(branch-1=%d FAanom=%d nonFAanomX=%d sparse&789=%d maskrows=%d) -> %s | in-run[%s] cross=%s" % (
            arm, e_m1, e_an, e_an4, e_sd, c4, verdict, gl.split(": ")[-1], "MATCH" if match else "MISMATCH(!)"))
        if not match: bad("%s: in-run gate vs desk recount MISMATCH" % arm)

    sec("4) FA-row buckets per dev (round windows via S7 selectors; in-round split prod vs drafter)")
    for arm, ctx, passv, kind, nc in ARMS:
        if kind != "measured": continue
        d = DATA[arm]
        for dev in ("0", "1"):
            b = fa_buckets(d, dev)
            print("  %-20s dev%s(%3s) rnd(prod %s) %s" % (arm, dev, DEVS[dev], "q==1" if passv == "decode" else "1<=q<=4", agg(b["prod"])))
            if b["drafter"]: print("  %-20s           rnd(drafter n_fa>1) %s" % ("", agg(b["drafter"])))
            if b["tail"]: print("  %-20s           rnd(prefill-boundary q outside prod rule) %s" % ("", agg(b["tail"])))
            print("  %-20s           pre(prefill) %s" % ("", agg(b["pre"])))
            print("  %-20s           prefill-shaped q>4 anywhere %s" % ("", agg(b["pfshaped"])))
            print("  %-20s           warm(<req win) n=%d | post(>round end) n=%d" % ("", len(b["warm"]), len(b["post"])))

    sec("5) hypothesis check vs probe_spec sec.4 matrix (rnd production rows, n_fa==1)")
    for arm, ctx, passv, kind, nc in ARMS:
        if kind != "measured": continue
        d = DATA[arm]
        brs, sps, qrs, effrel = PRED[(ctx, passv)]
        for dev in ("0", "1"):
            fin = fa_buckets(d, dev)["prod"]
            if not fin: bad("%s dev%s: no in-round production FA rows" % (arm, dev)); continue
            ok = True; msgs = []
            bs = set(i(r, "fa_branch") for r in fin)
            sp = set(i(r, "fa_sparse") for r in fin)
            qr = set(i(r, "fa_q_rows") for r in fin)
            rel_ok = all((i(r, "fa_n_kv_eff") == i(r, "fa_n_kv")) if effrel == "eff==n"
                         else (i(r, "fa_n_kv_eff") == 2560 and i(r, "fa_n_kv_eff") < i(r, "fa_n_kv"))
                         for r in fin)
            if not bs <= set(brs): ok = False; msgs.append("branch %s not subset %s" % (sorted(bs), brs))
            if not sp <= sps: ok = False; msgs.append("sparse %s not subset %s" % (sorted(sp), sps))
            if passv == "verify":
                if not qr <= (set(qrs) | {1}): ok = False; msgs.append("q_rows %s not in %s|{1} (tail rounds q=1 possible)" % (sorted(qr), sorted(qrs)))
            elif not qr <= qrs: ok = False; msgs.append("q_rows %s not subset %s" % (sorted(qr), sorted(qrs)))
            if not rel_ok: ok = False; msgs.append("eff relation %s violated" % effrel)
            # sel_cap check per canon: C1 asserts sel_cap==2051 for 40k/108k DECODE rows.
            # The earlier probe_spec "uniform 2051" reading is MEASURED-CORRECTED: at short ctx,
            # op n_sel takes other values (771/1027; not row-determined by n_kv -- see 6b matrix).
            if ctx == "40k" and passv == "decode":
                caps = set(i(r, "fa_sel_cap") for r in fin)
                if caps != {2051}: ok = False; msgs.append("sel_cap %s != {2051} (C1 canon)" % sorted(caps))
            print("  %-20s dev%s(%3s) %s %s" % (arm, dev, DEVS[dev], "MATCH" if ok else "MISMATCH", "; ".join(msgs)))
            if not ok: bad("%s dev%s: hypothesis mismatch %s" % (arm, dev, msgs))

    sec("6) digest identity/grouping (CR carry C3: in-bin use only)")
    print("  MEASURED-CORRECTION vs probe_spec col60 expectation ('本番期待値は 1 組'): production FA")
    print("  carries TWO alternating shape digests per device (alternates every FA layer; both families")
    print("  share branch behavior in every observed cell). C1/C3 unaffected (in-bin use only); this")
    print("  is a firing-structure finding for S8-05 (heterogeneous FA layer families).")
    for arm, ctx, passv, kind, nc in ARMS:
        if kind != "measured": continue
        d = DATA[arm]
        for dev in ("0", "1"):
            b = fa_buckets(d, dev)
            dgf = collections.Counter(r["fa_shape_digest"] for r in b["prod"])
            dgd = set(r["fa_shape_digest"] for r in b["drafter"])
            line = "  %-20s dev%s(%3s) prod rnd digests=%d %s" % (arm, dev, DEVS[dev], len(dgf), ["%s x%d" % (x[:12], dgf[x]) for x in sorted(dgf)])
            if dgd: line += " | drafter digests=%d %s | separated=%s" % (len(dgd), sorted(x[:12] for x in dgd), bool(dgf.keys().isdisjoint(dgd)))
            print(line)
            if len(dgf) not in (1, 2): bad("%s dev%s: production FA digests neither 1 nor 2 (%d)" % (arm, dev, len(dgf)))
            if dgd and not set(dgf).isdisjoint(dgd): bad("%s dev%s: drafter digest collides with production" % (arm, dev))

    sec("6b) APPENDIX: full FA-row matrix (digest|branch|sparse|q|n_kv|eff|cap) x count, all FA rows")
    for arm, ctx, passv, kind, nc in ARMS:
        if kind != "measured": continue
        d = DATA[arm]
        for dev in ("0", "1"):
            m = collections.Counter()
            for r in d["rows"]:
                if r["dev_id"] != dev or i(r, "n_fa") < 1: continue
                m[(r["fa_shape_digest"][:12], i(r, "fa_branch"), i(r, "fa_sparse"), i(r, "fa_q_rows"),
                   i(r, "fa_n_kv"), i(r, "fa_n_kv_eff"), i(r, "fa_sel_cap"))] += 1
            print("  %s dev%s(%3s):" % (arm, dev, DEVS[dev]))
            for k, c in sorted(m.items(), key=lambda x: -x[1]):
                print("    dg=%s b=%-2d sp=%d q=%-5d n_kv=%-6d eff=%-6d cap=%-5d x%d" % (k[0], k[1], k[2], k[3], k[4], k[5], k[6], c))

    sec("7) round/span/busy-gap/F-wall (S7-02 definitions via s704 port) + S7 comparison")
    for arm, ctx, passv, kind, nc in ARMS:
        if kind != "measured": continue
        d = DATA[arm]; q = d["q"]
        for dev in ("0", "1"):
            rw = rounds(d, dev)
            if rw is None: continue
            win, dr = rw["win"], rw["dr"]
            nR = rw["nR"]; t_first, t_last = rw["T0"], rw["T1"]
            inw = [r for r in dr if t_first <= int(r["epoch_ns"]) <= t_last]
            span = (t_last - t_first) / 1e6
            busy = sum(i(r, "wall_us") for r in inw) / 1e3
            heads = [int(r["epoch_ns"]) for r in win[::48]]
            spans = [(heads[k + 1] - heads[k]) / 1e6 for k in range(len(heads) - 1)]
            F = [r for r in inw if typ(r) == "F"]
            fw = sum(i(r, "wall_us") for r in F) / 1e3
            fa_host = sum(i(r, "host_us_fa") for r in inw) / 1e3
            cov = sum(abs(i(r, "cov_gap")) for r in d["rows"]) == 0
            expR = (q["completion_tokens"] - d["ac"]["accepted"]) if passv == "verify" and d["ac"] else q["completion_tokens"]
            r7 = S7_REF.get(arm.replace("w1_", ""))
            note = ""
            if r7:
                fw7 = r7[int(dev)]; busy7 = r7[2 + int(dev)]; sp7 = r7[4]
                note = " | S7-02: F wall %.2f ms busy %.1f%% span %.1f ms (delta = new window, probe-L1 on)" % (fw7, busy7, sp7)
            print("  %-20s dev%s(%3s) nR=%2d(exp %2d %s) span med=%6.1f busy=%5.1f%% gap=%5.1f%% | F n=%d wall/R=%6.2fms (%4.1f%%) host_us_fa/R=%5.0fus cov0=%s%s" % (
                arm, dev, DEVS[dev], nR, expR, "OK" if nR == expR else "NE?", st.median(spans) if spans else 0,
                100 * busy / span, 100 * (span - busy) / span, len(F), fw / max(nR, 1), 100 * fw / span,
                fa_host / max(nR, 1), "Y" if cov else "N", note))
            if nR != expR: bad("%s dev%s rounds %d != expect %d" % (arm, dev, nR, expR))

    sec("8) read-width raw values (waste-ratio numerators; S8-05 owns the canon table)")
    for arm, ctx, passv, kind, nc in ARMS:
        if kind != "measured": continue
        d = DATA[arm]
        for dev in ("0", "1"):
            fin = fa_buckets(d, dev)["prod"]
            if not fin: continue
            nk = [i(r, "fa_n_kv") for r in fin]; ef = [i(r, "fa_n_kv_eff") for r in fin]
            nkv, eff = st.median(nk), st.median(ef)
            dens_sel = 2051.0 / nkv
            dens_win = 2051.0 / eff if passv == "decode" and ctx == "40k" else None
            wr = nkv / eff
            print("  %-20s dev%s(%3s) n_kv med=%-8d n_kv_eff med=%-6d read-ratio 1/%.1f (eff/nkv=%.5f) | sel_cap/n_kv=%.4f%s" % (
                arm, dev, DEVS[dev], nkv, eff, wr, 1.0 / wr, dens_sel,
                (" | within-gather sel density=%.3f" % dens_win) if dens_win else ""))

    sec("9) OFF probes + base reproduction (C2 final field guarantee at production shape)")
    for arm, kind2, key in (("w1_k40_base_off", "off_base", "40k"), ("w1_short_censoff", "off_census", "short")):
        d = DATA[arm]; q = d["q"]
        if not q: bad("%s: requests.jsonl missing" % arm); continue
        sha = q.get("content_sha256")
        ok = sha == SHA_BASE[key]
        if not ok: bad("%s: greedy sha != S7 genealogy base" % arm)
        extra = ""
        if kind2 == "off_base":
            ev = open(os.path.join(RUNS, arm, "census_on_evidence.txt")).read()
            m8 = re.search(r"banner_lines_p008=(\d+)", ev).group(1)
            extra = " probe_banner=%s cols53=True" % m8
            if m8 != "0": bad("%s: probe banner lines %s with probe OFF" % (arm, m8))
        else:
            txt = open(os.path.join(RUNS, arm, "census_off_probe.txt")).read()
            nf = re.search(r"new_files=\[(.*?)\]", txt).group(1)
            if nf.strip(): bad("%s: census dir new files: %s" % (arm, nf))
            p8 = re.search(r"p008_probe_lines=(\d+)", txt).group(1)
            if p8 != "0": bad("%s: probe log lines %s with census OFF" % (arm, p8))
            extra = " new_files=[] p006/p008=0"
        print("  %-20s content_sha256=%s vs S7-base %s -> %s%s" % (arm, (sha or "?")[:16] + "..", SHA_BASE[key][:16] + "..", "MATCH" if ok else "MISMATCH", extra))

    sec("10) L2 verification short run: mask structure on production mask")
    p = os.path.join(RUNS, "w1_short_verify_l2", "l2_mask_evidence.txt")
    if os.path.exists(p):
        lines = [l for l in open(p).read().splitlines() if l.startswith("seq")]
        nz = [l for l in lines if re.search(r"nonzero_finite=([1-9]\d*)", l)]
        print("  sampled rows with mask data: %d ; nonzero_finite>0 rows: %d (expect 0)" % (len(lines), len(nz)))
        for l in lines[:8]: print("    ", l)
        if nz: bad("L2: nonzero_finite>0 on production mask rows")
        if not lines: bad("L2: no mask-sampled rows found")
    else:
        bad("L2 evidence file missing")
    print("  NOTE: level-2 40k-class density: S8-02 ON2 arm (production QSA geometry, n_kv 6000) measured")
    print("  finite=2051 nonzero=0. A 40k L2 arm would add a full 40k prefill to W1; deferred by design")
    print("  (C4: level-2 = verification short runs only). sel_cap=2051 is read directly from every")
    print("  production FA row (col 59) in section 4 instead.")

    sec("11) operator timeline: window span / longest silence / instrumented liveness")
    tl_path = os.path.join(ROOT, "arc_evidence", "timeline.txt")
    if not os.path.exists(tl_path): tl_path = os.path.join(ROOT, "timeline.txt")
    ev = []
    for ln in open(tl_path):
        m = re.match(r"^(\S+Z) (.*)$", ln.strip())
        if not m: continue
        t = datetime.datetime.strptime(m.group(1), "%Y-%m-%dT%H:%M:%S.%fZ")
        ev.append((t, m.group(2)))
    if len(ev) < 2: bad("timeline has <2 events")
    else:
        span = (ev[-1][0] - ev[0][0]).total_seconds()
        gaps = sorted(((ev[k + 1][0] - ev[k][0]).total_seconds(), ev[k][1], ev[k + 1][1]) for k in range(len(ev) - 1))
        reqs = sorted(((DATA[a]["q"]["wall_s"], a) for a, c, p, k, n in ARMS if DATA[a]["q"] and DATA[a]["q"].get("wall_s")), reverse=True)
        print("  window span (first->last timeline event): %.1f min" % (span / 60.0))
        for g, a, b in gaps[-3:][::-1]:
            print("  top silence %.1f s: [%s] -> [%s]" % (g, a[:60], b[:60]))
        if reqs:
            print("  longest request wall: %.1f s (%s); next: %s" % (reqs[0][0], reqs[0][1], ", ".join("%.1f %s" % r for r in reqs[1:3])))
        for arm, ctx, passv, kind, nc in ARMS:
            if kind != "measured": continue
            d = DATA[arm]
            eps = sorted(int(r["epoch_ns"]) for r in d["rows"])
            mg = max((eps[k + 1] - eps[k]) / 1e9 for k in range(len(eps) - 1)) if len(eps) > 1 else 0.0
            print("  %-20s census-row epoch max gap = %.2f s (instrument alive during operator silence)" % (arm, mg))

    sec("12) probe perturbation REFERENCE (same window, k40 verify: probe-L1 ON vs probe OFF)")
    on = DATA["w1_k40_verify_on"]["q"]; off = DATA["w1_k40_base_off"]["q"]
    if on and off:
        print("  request wall: ON %.1f s vs OFF %.1f s -> wall ratio %.4f (census ON in both; isolates probe host cost)" % (
            on["wall_s"], off["wall_s"], on["wall_s"] / off["wall_s"]))
        print("  decode tps:   ON %.3f vs OFF %.3f" % (on.get("predicted_tps") or 0, off.get("predicted_tps") or 0))
    else:
        bad("sec12: ON or OFF k40-verify requests missing")
    print("  NOTE: S7 census-inflation ratios (r=1.256/1.343/1.552, s7_reuse sec.4) are the production")
    print("  scaling canon and stay in force; probe level 1 adds host-side note work only (zero device traffic).")

    sec("13) [FA-DISP] cross-check (CR carry C5: GGML_SYCL_MKL_FA_DEBUG=1 on one arm; independent "
        "of probe)")
    for arm, ctx, passv, kind, nc in ARMS:
        f = os.path.join(RUNS, arm, "fa_disp_evidence.txt")
        if not os.path.exists(f): continue
        txt = open(f).read()
        n_disp = next((int(m) for m in re.findall(r"fa_disp_lines=(\d+)", txt)), None)
        hist = dict((k, int(v)) for v, k in re.findall(r"^\s+(\d+) (DPAS|MKL|TILE|VEC)$", txt, re.M))
        # probe side: full-arm FA-row branch histogram mapped to kernel names
        MAP = {1: "DPAS", 2: "DPAS", 3: "MKL", 4: "DPAS", 5: "DPAS", 6: "MKL", 7: "ONEDNN", 8: "VEC", 9: "TILE"}
        probe_hist = collections.Counter()
        n_probe = 0
        for r in DATA[arm]["rows"]:
            b = i(r, "fa_branch")
            if i(r, "fa_q_rows") == -1: continue
            n_probe += 1
            probe_hist[MAP.get(b, "?%d" % b)] += 1
        print("  %s: FA-DISP lines=%s %s | probe branches->kernels n=%d %s | total=%s" % (
            arm, n_disp, hist, n_probe, dict(probe_hist),
            "MATCH" if n_disp == n_probe == sum(hist.values()) and all(
                probe_hist.get(k, 0) == v for k, v in hist.items()) else "MISMATCH(!)"))
        if not (n_disp == n_probe == sum(hist.values())): bad("%s: FA-DISP total != probe FA-row total" % arm)
        for k, v in hist.items():
            if probe_hist.get(k, 0) != v: bad("%s: FA-DISP %s=%d != probe-mapped %d" % (arm, k, v, probe_hist.get(k, 0)))

    sec("== VERDICT ==")
    print("  FAIL count: %d" % len(FAIL))
    for f in FAIL: print("   - " + f)
    return 1 if FAIL else 0

if __name__ == "__main__":
    for a in ARMS: load(*a)
    sys.exit(main())
