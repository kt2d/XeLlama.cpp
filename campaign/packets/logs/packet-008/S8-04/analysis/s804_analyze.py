#!/usr/bin/env python3
# s804_analyze.py -- packet-008 S8-04 desk analysis (GPU window W2: 108k firing + read widths + load/VRAM/JIT)
#
# Reproduce:  cd campaign/packets/logs/packet-008/S8-04 && python3 analysis/s804_analyze.py > analysis/analysis-out.txt 2>&1
# Reads raw files only: arc_evidence/census/*.tsv, arc_evidence/runs/<arm>/*, timeline.txt.
# Every count printed here is recounted from the raw TSV/request files (standing lesson 地図 Notes 事実4).
# Round/slice/window definitions: S7-02 finalized text, ported verbatim from s803_analyze.py
#   (which ported packet-007/S7-04/analysis/s704_decomposition.py: selectors, 48-alignment stray trim, typ()).
# Firing predictions under test: S8-01 probe_spec.md section 4 matrix WITH the three recorded S8-03
#   corrections; C1 canon = 40_code_review.md S8-02 carry C1 read per R1 arbitration (fa_anom on FA rows;
#   non-FA rows in {0,16}). Digest use = in-bin identity/grouping ONLY (CR carry C3; 2 alternating digests
#   per device is the MEASURED probe_spec correction from S8-03).
import csv, json, os, re, sys, statistics as st, collections, datetime

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
CEN  = os.path.join(ROOT, "arc_evidence", "census")
RUNS = os.path.join(ROOT, "arc_evidence", "runs")

ARMS = [  # (arm, ctx, pass, kind, expect_cols)
    ("w2_k108_warm_off",  "108k",  "verify", "off_base",   53),
    ("w2_k108_verify_on", "108k",  "verify", "measured",   64),
    ("w2_k108_decode_on", "108k",  "decode", "measured",   64),
    ("w2_short_censoff",  "short", "verify", "off_census", 0),
]
DEVS = {"0": "B60", "1": "A770"}
SHA_BASE = {"108k":  "a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72",
            "short": "ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630"}
# S7 reference (packet-007/S7-04/analysis/decomposition.txt sections 3-5, recounted there from raw):
S7_REF = {  # arm -> (F wall ms B60, F wall ms A770, busy% B60, busy% A770, span med ms)
    "k108_verify_on": (31.89, 213.81, 21.1, 68.1, 390.2),
    "k108_decode_on": (13.10, 20.87, 46.1, 45.4, 98.9),
}
# S7-03 108k facts for load/VRAM comparison (packet-007/S7-03 report §6/§9, bundle 81171249e):
S7_VRAM_REF = {"peak_gib": 35.2, "total_gib": 40.0, "load_s_range": (14, 16)}
# expected draft acceptance for dflash 108k (S7-03: 20 accepted / 30 generated, mean len 3.00; R5 lineage)
EXPECT_ACC = {"accepted": 20, "generated": 30, "meanlen": 3.00}
PRED = {  # probe_spec sec.4 matrix, REVISED with the S8-03 recorded corrections:
    #  - production decode rows are q==1 (prefill-tail ubatch rows land in rnd window; bucketed as tail)
    #  - A770 verify: TILE(9) at q=4 / VEC(8) at q=2 tail (q-dependent split)
    #  - sel_cap canon: 2051 holds on long-ctx DECODE rows (exact @40k in W1; 108k to be verified HERE)
    ("108k", "decode"): ([1, 2], {1}, {1}, "eff==2560<n"),
    ("108k", "verify"): ([4, 8, 9], {0}, {2, 3, 4}, "eff==n"),
    # MEASURED-CORRECTION-2 (S8-04 W2; probe_spec sec.4 assumed one shape per pass): dispatch keys
    # on q_rows ONLY. In the verify arm, FULLY-REJECTED rounds verify q==1 rows and fire the
    # DECODE-side sparse path {1,2} eff=2560 cap=2051 (measured: 16 rows = 1 of 12 rounds, all rows
    # canon-internal). W1 had no fully-rejected round, so the matrix never saw it.
    ("108k", "verify_q1"): ([1, 2], {1}, {1}, "eff==2560<n"),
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
    if not win:
        bad("%s dev%s: zero selector rows in request window (round detection impossible)" % (d["arm"], dev))
        c[dev] = None
        return None
    if (len(win) - h) % 48 != 0:
        bad("%s dev%s: %d window rows not 48-aligned" % (d["arm"], dev, len(win)))
    else:
        win = win[h:]
        nR = len(win) // 48
        t_first = int(win[0]["epoch_ns"]); last = win[-1]
        t_last = int(last["epoch_ns"]) + i(last, "wall_us") * 1000
        res = dict(lo=lo, hi=hi, dr=dr, win=win, nR=nR, T0=t_first, T1=t_last, trimmed=h)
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
    # production rows: decode q==1 ONLY (prefill-tail ubatch inside rnd = tail bucket, S8-03 correction);
    # verify 1<=q<=4 (q=1 tail rounds possible). prefill-shaped = q>4 anywhere.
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
    print("  S8-04 desk analysis. Bin: p008-probe build 12989@9d4a7a986 (MEASUREMENT ONLY, NEVER MERGE),")
    print("  libllama f92408ee..c8910ff1. Production shape (env8, -lv 4, greedy seed 1234). W2 = 108k")
    print("  (fixture s701-108k sha a2324a90..ebcd02, 109,158 tok) + short census-OFF control.")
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
        if ac and "k108" in arm:
            if (ac["accepted"], ac["generated"], round(ac["meanlen"], 2)) != (EXPECT_ACC["accepted"], EXPECT_ACC["generated"], EXPECT_ACC["meanlen"]):
                bad("%s: acceptance %d/%d meanlen %.2f != S7-03 lineage %d/%d %.2f (R5)" % (
                    arm, ac["accepted"], ac["generated"], ac["meanlen"],
                    EXPECT_ACC["accepted"], EXPECT_ACC["generated"], EXPECT_ACC["meanlen"]))
        if q:
            print("  %-20s probe=%-6s census=%-46s mkl=%-5s tok=%s wall=%.1fs prompt_ms=%.0f tps=%.3f sha=%s.. | %s" % (
                arm, probe.group(1), cens.group(1)[:46], mkld.group(1), q["completion_tokens"], q["wall_s"],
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
    print("  (R1 arbitration: C1 fa_anom read on FA rows q!=-1; non-FA rows must be in {0,16} -- CR finding-3 sentinel)")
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

    sec("5) hypothesis check vs probe_spec sec.4 matrix + S8-03 corrections (rnd production rows, n_fa==1)")
    for arm, ctx, passv, kind, nc in ARMS:
        if kind != "measured": continue
        d = DATA[arm]
        brs, sps, qrs, effrel = PRED[(ctx, passv)]
        for dev in ("0", "1"):
            fin = fa_buckets(d, dev)["prod"]
            if not fin: bad("%s dev%s: no in-round production FA rows" % (arm, dev)); continue
            ok = True; msgs = []
            # verify: q>=2 dense-shape vs q==1 decode-shape (fully-rejected rounds) checked separately
            subs = [(None, fin, (brs, sps, qrs, effrel))]
            if passv == "verify":
                subs = [(None, [r for r in fin if i(r, "fa_q_rows") != 1], (brs, sps, qrs, effrel)),
                        ("q1->dec-shape", [r for r in fin if i(r, "fa_q_rows") == 1],
                         tuple(PRED[(ctx, "verify_q1")]))]
            for tag, rr, (b_, s_, qr_, rel_) in subs:
                if not rr: continue
                pfx = "" if tag is None else "[%s] " % tag
                bs = set(i(r, "fa_branch") for r in rr)
                sp = set(i(r, "fa_sparse") for r in rr)
                qr = set(i(r, "fa_q_rows") for r in rr)
                rel_ok = all((i(r, "fa_n_kv_eff") == i(r, "fa_n_kv")) if rel_ == "eff==n"
                             else (i(r, "fa_n_kv_eff") == 2560 and i(r, "fa_n_kv_eff") < i(r, "fa_n_kv"))
                             for r in rr)
                if not bs <= set(b_): ok = False; msgs.append("%sbranch %s not subset %s" % (pfx, sorted(bs), b_))
                if not sp <= s_: ok = False; msgs.append("%ssparse %s not subset %s" % (pfx, sorted(sp), s_))
                if not qr <= set(qr_): ok = False; msgs.append("%sq_rows %s not subset %s" % (pfx, sorted(qr), sorted(qr_)))
                if not rel_ok: ok = False; msgs.append("%seff relation %s violated" % (pfx, rel_))
            # C1 canon: sel_cap==2051 on long-ctx DECODE rows (exact at 40k in W1). 108k decode is
            # expected same side (dispatch: 実測で照合) -- verified here; deviation = stop-and-report.
            if ctx == "108k" and passv == "decode":
                caps = set(i(r, "fa_sel_cap") for r in fin)
                if caps != {2051}: ok = False; msgs.append("sel_cap %s != {2051} (C1 canon @ long-ctx decode)" % sorted(caps))
            print("  %-20s dev%s(%3s) %s %s" % (arm, dev, DEVS[dev], "MATCH" if ok else "MISMATCH", "; ".join(msgs)))
            if not ok: bad("%s dev%s: hypothesis mismatch %s" % (arm, dev, msgs))

    sec("6) digest identity/grouping (CR carry C3: in-bin use only)")
    print("  MEASURED-CORRECTION vs probe_spec col60 ('本番期待値は 1 組'): production FA carries TWO")
    print("  alternating shape digests per device (S8-03; alternates every FA layer; both families share")
    print("  branch behavior). C1/C3 unaffected (in-bin use only).")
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
                print("    dg=%s b=%-2d sp=%d q=%-5d n_kv=%-7d eff=%-6d cap=%-5d x%d" % (k[0], k[1], k[2], k[3], k[4], k[5], k[6], c))

    sec("7) round/span/busy-gap/F-wall (S7-02 definitions via s704 port) + S7-04 k108 comparison")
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
            r7 = S7_REF.get(arm.replace("w2_", ""))
            note = ""
            if r7:
                fw7 = r7[int(dev)]; busy7 = r7[2 + int(dev)]; sp7 = r7[4]
                note = " | S7-04: F wall %.2f ms busy %.1f%% span %.1f ms (delta = new window, probe-L1 on)" % (fw7, busy7, sp7)
            print("  %-20s dev%s(%3s) nR=%2d(exp %2d %s trim=%d) span med=%6.1f busy=%5.1f%% gap=%5.1f%% | F n=%d wall/R=%6.2fms (%4.1f%%) host_us_fa/R=%5.0fus cov0=%s%s" % (
                arm, dev, DEVS[dev], nR, expR, "OK" if nR == expR else "NE?", rw["trimmed"], st.median(spans) if spans else 0,
                100 * busy / span, 100 * (span - busy) / span, len(F), fw / max(nR, 1), 100 * fw / span,
                fa_host / max(nR, 1), "Y" if cov else "N", note))
            if nR != expR: bad("%s dev%s rounds %d != expect %d" % (arm, dev, nR, expR))
            if not cov: bad("%s dev%s: cov_gap nonzero somewhere in file" % (arm, dev))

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
            dens_win = 2051.0 / eff if passv == "decode" and eff < nkv else None
            wr = nkv / eff
            print("  %-20s dev%s(%3s) n_kv med=%-8d n_kv_eff med=%-6d read-ratio 1/%.1f (eff/nkv=%.5f) | sel_cap/n_kv=%.4f%s" % (
                arm, dev, DEVS[dev], nkv, eff, wr, 1.0 / wr, dens_sel,
                (" | within-gather sel density=%.3f" % dens_win) if dens_win else ""))

    sec("9) OFF probes + greedy sha genealogy (C2 final field guarantee at production shape)")
    for arm in ("w2_k108_warm_off", "w2_short_censoff"):
        d = DATA[arm]; q = d["q"]
        if not q: bad("%s: requests.jsonl missing" % arm); continue
        sha = q.get("content_sha256")
        base = SHA_BASE[d["ctx"]]
        ok = sha == base
        if not ok: bad("%s: greedy sha != S7 genealogy base" % arm)
        extra = ""
        if arm == "w2_k108_warm_off":
            ev = open(os.path.join(RUNS, arm, "census_on_evidence.txt")).read()
            m8 = re.search(r"banner_lines_p008=(\d+)", ev).group(1)
            mc = re.search(r"^cols=(\d+)", ev, re.M).group(1)
            extra = " probe_banner=%s cols=%s" % (m8, mc)
            if m8 != "0": bad("%s: probe banner lines %s with probe OFF" % (arm, m8))
            if mc != "53": bad("%s: probe-OFF census cols=%s != 53" % (arm, mc))
        else:
            txt = open(os.path.join(RUNS, arm, "census_off_probe.txt")).read()
            nf = re.search(r"new_files=\[(.*?)\]", txt).group(1)
            if nf.strip(): bad("%s: census dir new files: %s" % (arm, nf))
            p8 = re.search(r"p008_probe_lines=(\d+)", txt).group(1)
            if p8 != "0": bad("%s: probe log lines %s with census OFF" % (arm, p8))
            extra = " new_files=[] p006/p008=0"
        print("  %-20s content_sha256=%s vs S7-base %s -> %s%s" % (arm, (sha or "?")[:16] + "..", base[:16] + "..", "MATCH" if ok else "MISMATCH", extra))
    # measured arms: sha lineage evidence files (run-time HARD check; re-verified here from requests.jsonl)
    for arm in ("w2_k108_verify_on", "w2_k108_decode_on"):
        d = DATA[arm]; sha = d["q"].get("content_sha256") if d["q"] else None
        evf = os.path.join(RUNS, arm, "greedy_sha_evidence.txt")
        evv = re.search(r"GREEDY_VERDICT: (\w+)", open(evf).read()).group(1) if os.path.exists(evf) else "missing"
        ok = sha == SHA_BASE["108k"] and evv == "MATCH"
        if not ok: bad("%s: measured-arm greedy sha lineage broken (sha=%s verdict=%s)" % (arm, (sha or "?")[:12], evv))
        print("  %-20s content_sha256=%s vs S7-03 base -> %s (in-run %s)" % (arm, (sha or "?")[:16] + "..", "MATCH" if sha == SHA_BASE["108k"] else "MISMATCH", evv))

    sec("10) acceptance 8/9: load time / VRAM poll vs S7-03 / NEO JIT invariant per arm")
    tl_lines = []
    tl_path = os.path.join(ROOT, "arc_evidence", "timeline.txt")
    if not os.path.exists(tl_path): tl_path = os.path.join(ROOT, "timeline.txt")
    if os.path.exists(tl_path): tl_lines = open(tl_path).read().splitlines()
    for m in re.finditer(r"(\S+) (\S+) server_healthy variant=(\S+) load_s=(\d+)", "\n".join(tl_lines)):
        load_s = int(m.group(4))
        lo, hi = S7_VRAM_REF["load_s_range"]
        print("  %-20s load_s=%d (S7-03 108k range %d-%d s: %s)" % (m.group(2), load_s, lo, hi, "in-range" if lo <= load_s <= hi else "OUTSIDE (declare)"))
    for arm, ctx, passv, kind, nc in ARMS:
        jb = os.path.join(RUNS, arm, "jit_before.txt"); ja = os.path.join(RUNS, arm, "jit_after.txt")
        if not (os.path.exists(jb) and os.path.exists(ja)):
            bad("%s: jit_before/after snapshot missing" % arm); continue
        b = open(jb).read().strip(); a = open(ja).read().strip()
        files_ok = "neo_cache_files=398" in b and "neo_cache_files=398" in a
        kb_ok = "neo_cache_kb=731680" in b and "neo_cache_kb=731680" in a
        same = b.split(" at=")[0] == a.split(" at=")[0]
        if not (files_ok and kb_ok and same): bad("%s: JIT cache NOT invariant 398/731680 (before=[%s] after=[%s])" % (arm, b, a))
        poll = os.path.join(RUNS, arm, "vram_poll.tsv")
        peak_used = 0; card_min_free = {}
        if os.path.exists(poll):
            for ln in open(poll):
                mo = re.search(r"OK used=(\d+) total=", ln)
                if mo: peak_used = max(peak_used, int(mo.group(1))); continue
                mm = re.search(r"MOD drv=\d+ dev=\d+ mod=\d+ size=(\d+) free=(\d+)", ln)
                if mm:
                    size, free = int(mm.group(1)), int(mm.group(2))
                    card = "B60" if size > 20_000_000_000 else "A770"
                    if card not in card_min_free or free < card_min_free[card][1]:
                        card_min_free[card] = (size, free)
        cards = " ".join("%s peak=%.1f GiB (free min=%.2f)" % (c, (s - f) / 2**30, f / 2**30) for c, (s, f) in sorted(card_min_free.items()))
        print("  %-20s jit INVARIANT=%s | poll samples peak used=%.1f GiB (S7-03 peak %.1f/%.0f) | %s" % (
            arm, "Y" if (files_ok and kb_ok and same) else "N", peak_used / 2**30,
            S7_VRAM_REF["peak_gib"], S7_VRAM_REF["total_gib"], cards))
    for ln in tl_lines:
        if "pagecache_kb=" in ln: print("  TL| " + ln)

    sec("11) operator timeline: window span / longest silence / instrumented liveness")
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

    sec("12) probe perturbation (same window, 108k verify: probe-L1 ON vs probe OFF; census ON both)")
    on = DATA["w2_k108_verify_on"]["q"]; off = DATA["w2_k108_warm_off"]["q"]
    if on and off:
        print("  request wall: ON %.1f s vs OFF(warm) %.1f s -> wall ratio %.4f (isolates probe host cost)" % (
            on["wall_s"], off["wall_s"], on["wall_s"] / off["wall_s"]))
        print("  decode tps:   ON %.3f vs OFF(warm) %.3f -> tps ratio %.4f" % (
            on.get("predicted_tps") or 0, off.get("predicted_tps") or 0,
            (on.get("predicted_tps") or float("nan")) / (off.get("predicted_tps") or float("nan"))))
    else:
        bad("sec12: ON or OFF(warm) 108k-verify requests missing")
    print("  NOTE: S7 census-inflation 108k r=1.207 (census ON vs census OFF) is the production scaling")
    print("  canon (S7-03 实测) and stays in force separately; warm-off here is census-ON by design, so the")
    print("  ratio above isolates ONLY the probe columns cost (expect ~1.00; W1 measured 1.0006).")

    sec("13) [FA-DISP] cross-check (CR carry C5: GGML_SYCL_MKL_FA_DEBUG=1 on one arm; independent of probe)")
    for arm, ctx, passv, kind, nc in ARMS:
        f = os.path.join(RUNS, arm, "fa_disp_evidence.txt")
        if not os.path.exists(f): continue
        txt = open(f).read()
        n_disp = next((int(m) for m in re.findall(r"fa_disp_lines=(\d+)", txt)), None)
        hist = dict((k, int(v)) for v, k in re.findall(r"^\s+(\d+) (DPAS|MKL|TILE|VEC)$", txt, re.M))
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

    sec("14) assert/UR scan (all arms must be 0)")
    for arm, ctx, passv, kind, nc in ARMS:
        f = os.path.join(RUNS, arm, "assert_scan.txt")
        v = re.search(r"assert_or_UR=(\d+)", open(f).read()).group(1) if os.path.exists(f) else "missing"
        if v != "0": bad("%s: assert_or_UR=%s" % (arm, v))
        print("  %-20s assert_or_UR=%s" % (arm, v))

    sec("== VERDICT ==")
    print("  FAIL count: %d" % len(FAIL))
    for f in FAIL: print("   - " + f)
    return 1 if FAIL else 0

if __name__ == "__main__":
    for a in ARMS: load(*a)
    sys.exit(main())
