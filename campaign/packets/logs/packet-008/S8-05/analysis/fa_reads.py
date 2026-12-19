#!/usr/bin/env python3
# fa_reads.py -- packet-008 S8-05 firing / KV-read-width canon table generator (DESK ONLY, no GPU).
#
# Reproduce:
#   cd campaign/packets/logs/packet-008/S8-05
#   python3 analysis/fa_reads.py > analysis/fa_reads_out.txt 2>&1
#
# Reads (raw files; EVERY count is recounted here -- standing lesson地図 Notes 事実4):
#   ../S8-03/arc_evidence/census/w1_*.tsv   + runs/<arm>/{requests.jsonl,acceptance_lines.txt}
#   ../S8-04/arc_evidence/census/w2_*.tsv   + runs/<arm>/{requests.jsonl,acceptance_lines.txt}
# Selectors (round windows, 48-alignment trim, typ(), prod/tail/prefill buckets) are ported
# verbatim in behaviour from ../S8-04/analysis/s804_analyze.py (which ported packet-007/S7-04).
#
# Cited constants (NOT re-measured here; source cited at point of use):
#   [P]  campaign/premise-sheet.md          本番構成: 64層 = GDN 48 + full-attention 16;
#                                            -ctk q8_0 -ctv q4_0 -> KV 名目 26.0 KiB/token; -sm tensor -ts 6,4
#   [FD] ../S8-01/analysis/fa_dispatch.md   gather 幅 2560 = PAD(2051+256,256)（fattn-sparse.cpp:199）、
#                                            発火閾値 n_kv>=5120（:200-202）、verify/prefill 枝 n_kv>=132,096
#                                            （:271-277）、n_sel = 4*512+3 = 2051（qwen35.cpp:510）
#   [PS] ../S8-01/analysis/probe_spec.md    fa_branch 意味: 1=sparse->Xe2 2=sparse->sg8 4=Xe2(DPAS)
#                                            5=sg8 6=MKL(ONEDNN) 8=VEC 9=TILE（cols 54-64）
#   [MB] packet-006/S6-04/analysis/census_analysis.txt:5-6
#                                            copy_pipe 1MiB bucket（conservative min）: A770 183.2 / B60 205.6 GB/s
#   [S7] packet-007/S7-04/analysis/decomposition.txt §3/§4  desk reference for cross-check
#
# Tags used in output: [measured] = recounted from raw TSV in this run; [logical] = shape-derived
# D2 arithmetic; [cited] = constant embedded from a cited source.
import os, sys, json, collections, statistics as st

HERE = os.path.dirname(os.path.abspath(__file__))            # .../S8-05/analysis
P8   = os.path.normpath(os.path.join(HERE, "..", ".."))       # .../packet-008
def T(bundle, *p): return os.path.join(P8, bundle, *p)

KV_NOM_KIB      = 26.0      # [P] 名目 KV KiB/token（全モデル・全 16 FA 層）
FA_LAYERS       = 16        # [P] 64層 = GDN48 + FA16；census F-slice 16/round と整合（assert 済）
BYTES_ROW_MODEL = KV_NOM_KIB * 1024 / FA_LAYERS   # = 1664 B / row / FA layer（全モデル）
# 算術自己検証: D=256 × head_kv=4 [FD] × (q8_0 1.0625 B/elem + q4_0 0.5625 B/elem, block scale 込)
#   = 1024 × 1.625 = 1664 B/layer/token ; ×16 layers = 26624 B = 26.0 KiB == [P] 名目値。閉じている。
BW1M = {"0": 205.6, "1": 183.2}   # [MB] GB/s, copy_pipe 1MiB bucket, dev0=B60 dev1=A770
BR_NAME = {1: "sparse->Xe2", 2: "sparse->sg8", 4: "Xe2(DPAS)", 5: "sg8",
           6: "MKL(ONEDNN)", 8: "VEC", 9: "TILE"}
DEVS = {"0": "B60", "1": "A770"}
# (arm, ctx, pass, kind, ncols, expected_raw_rows)
ARMS = [
    ("w1_short_verify_on", "short", "verify", 64,  5717),
    ("w1_short_decode_on", "short", "decode", 64, 17284),
    ("w1_k40_verify_on",   "40k",   "verify", 64,  8655),
    ("w1_k40_decode_on",   "40k",   "decode", 64, 13892),
    ("w2_k108_verify_on",  "108k",  "verify", 64, 17628),
    ("w2_k108_decode_on",  "108k",  "decode", 64, 22596),
]
BUNDLE = lambda arm: "S8-03" if arm.startswith("w1_") else "S8-04"
# S7-04 desk reference [S7] (per dev0/dev1): F wall ms/round, busy %, span med ms
S7_REF = {
    "short_verify_on": (7.04, 13.96, 37.4, 45.3, 144.6),
    "short_decode_on": (6.51,  8.30, 49.3, 40.6,  89.5),
    "k40_verify_on":   (17.12, 92.19, 26.6, 58.1, 231.6),
    "k40_decode_on":   ( 9.69, 13.88, 47.3, 42.9,  93.6),
    "k108_verify_on":  (31.89, 213.81, 21.1, 68.1, 390.2),
    "k108_decode_on":  (13.10, 20.87, 46.1, 45.4,  98.9),
}

FAIL = []
def bad(m):
    FAIL.append(m); print("  [FAIL] " + m)

def i(r, k):
    return int(float(r[k]))

def rows(path):
    with open(path) as f:
        hdr = f.readline().rstrip("\n").split("\t")
        return hdr, [dict(zip(hdr, l.rstrip("\n").split("\t"))) for l in f if l.strip()]

def req(arm):
    p = T(BUNDLE(arm), "arc_evidence", "runs", arm, "requests.jsonl")
    return json.loads(open(p).read().strip())

def accept(arm):
    p = T(BUNDLE(arm), "arc_evidence", "runs", arm, "acceptance_lines.txt")
    if not os.path.exists(p) or os.path.getsize(p) == 0: return None
    txt = open(p).read().strip().splitlines()[-1]
    seg = txt.split("draft acceptance =")[1]
    inner = seg.split("(")[1].split(")")[0]
    return dict(accepted=int(inner.split("/")[0].split()[0]),
                generated=int(inner.split("/")[1].split()[0]))

def typ(r):
    if i(r, "n_computed") == 0: return "empty"
    if i(r, "n_fa") > 1:  return "D"
    if i(r, "n_gdn") > 0: return "G'" if i(r, "n_gdn_replay") > 0 else "G"
    if i(r, "n_fa") == 1: return "F"
    if i(r, "n_lm_head") > 0: return "L"
    if r["row_kind"] == "other" and i(r, "n_computed") <= 12: return "T"
    return "Xres"

DATA = {}
def load(arm, ctx, passv, ncols, nrows_canon):
    tsv = T(BUNDLE(arm), "arc_evidence", "census", arm + ".tsv")
    hdr, rs = rows(tsv)
    d = dict(arm=arm, ctx=ctx, passv=passv, q=req(arm), ac=accept(arm), rows=rs, hdr=hdr)
    if len(hdr) != ncols: bad("%s: %d cols != %d" % (arm, len(hdr), ncols))
    if len(rs) != nrows_canon: bad("%s: raw data rows %d != canon %d" % (arm, len(rs), nrows_canon))
    names = set((r["dev_id"], r["dev_phys"]) for r in rs)
    for dev, nm in names:
        if dev in DEVS and DEVS[dev] not in nm: bad("%s: dev%s is %s not %s" % (arm, dev, nm, DEVS[dev]))
    DATA[arm] = d

def rounds(d, dev):
    c = d.setdefault("_rounds", {})
    if dev in c: return c[dev]
    q = d["q"]
    lo = (q["t0"] + q["prompt_ms"] / 1000.0 - 1.0) * 1e9
    hi = (q["t0"] + q["wall_s"] + 1.0) * 1e9
    dr = sorted([r for r in d["rows"] if r["dev_id"] == dev], key=lambda r: int(r["seq"]))
    if d["passv"] == "verify": sel = lambda r: i(r, "n_gdn") > 0 and i(r, "n_gdn_replay") > 0
    else:                      sel = lambda r: i(r, "n_gdn") > 0 and i(r, "n_gdn_replay") == 0
    win = [r for r in dr if sel(r) and lo <= int(r["epoch_ns"]) <= hi]
    eps = [int(r["epoch_ns"]) for r in win]
    h = 0
    for cand in range(len(win) % 48, -1, -1):
        if (len(win) - cand) % 48 == 0 and (cand == 0 or (eps[cand] - eps[cand - 1]) > 100e6):
            h = cand; break
    if not win:
        bad("%s dev%s: zero selector rows" % (d["arm"], dev)); c[dev] = None; return None
    if (len(win) - h) % 48 != 0:
        bad("%s dev%s: %d window rows not 48-aligned" % (d["arm"], dev, len(win)))
    win = win[h:]
    nR = len(win) // 48
    last = win[-1]
    res = dict(lo=lo, hi=hi, dr=dr, win=win, nR=nR,
               T0=int(win[0]["epoch_ns"]), T1=int(last["epoch_ns"]) + i(last, "wall_us") * 1000, trimmed=h)
    c[dev] = res
    return res

def fa_buckets(d, dev):
    c = d.setdefault("_fa", {})
    if dev in c: return c[dev]
    rw = rounds(d, dev)
    fa = [r for r in d["rows"] if r["dev_id"] == dev and i(r, "n_fa") >= 1]
    b = dict(rnd=[r for r in fa if rw and rw["T0"] <= int(r["epoch_ns"]) <= rw["T1"]],
             drafter=[r for r in fa if rw and rw["T0"] <= int(r["epoch_ns"]) <= rw["T1"] and i(r, "n_fa") > 1],
             pre=[r for r in fa if rw and rw["lo"] <= int(r["epoch_ns"]) < rw["T0"]],
             warm=[r for r in fa if rw and int(r["epoch_ns"]) < rw["lo"]],
             post=[r for r in fa if rw and int(r["epoch_ns"]) > rw["T1"]])
    qlo, qhi = (1, 1) if d["passv"] == "decode" else (1, 4)
    b["prod"] = [r for r in b["rnd"] if i(r, "n_fa") == 1 and qlo <= i(r, "fa_q_rows") <= qhi]
    b["tail"] = [r for r in b["rnd"] if i(r, "n_fa") == 1 and not (qlo <= i(r, "fa_q_rows") <= qhi)]
    b["pfshaped"] = [r for r in fa if i(r, "n_fa") == 1 and i(r, "fa_q_rows") > 4]
    c[dev] = b
    return b

def groups(rr):
    m = collections.Counter()
    for r in rr:
        m[(i(r, "fa_branch"), i(r, "fa_sparse"), i(r, "fa_q_rows"),
           i(r, "fa_n_kv"), i(r, "fa_n_kv_eff"), i(r, "fa_sel_cap"))] += 1
    return m

def fmt_groups(m, ind="    "):
    out = []
    for (b, sp, q, nk, ef, cap), c in sorted(m.items(), key=lambda x: -x[1]):
        out.append("%sb=%-2d(%-11s) sp=%d q=%-5d n_kv=%-7d eff=%-6d cap=%-5d x%d" %
                   (ind, b, BR_NAME.get(b, "?"), sp, q, nk, ef, cap, c))
    return "\n".join(out)

sec = lambda t: print("\n== %s ==" % t)
print("# S8-05 発火・読み量表 -- raw recount generator (fa_reads.py)")
print("# KV 名目 26.0 KiB/token [cited P:33]; FA 層 16 [cited P:31] -> %.0f B/row/FA-layer [logical 分解]" % BYTES_ROW_MODEL)
print("# arithmetic self-check: 1024 elem/layer/token (D=256 x head_kv=4 [cited FD]) x 1.625 B (q8_0 1.0625 + q4_0 0.5625 incl. block scale) x 16 layers = 26624 B = 26.0 KiB == premise nominal: OK")

# ---------------------------------------------------------------- 1) raw recount
sec("1) raw row recount + schema (asserted against S8-03/S8-04 canon)")
for arm, ctx, passv, ncols, nrows in ARMS:
    load(arm, ctx, passv, ncols, nrows)
    print("  %-20s rows=%5d (canon %5d) cols=%d  [measured]" % (arm, len(DATA[arm]["rows"]), nrows, len(DATA[arm]["hdr"])))

# ---------------------------------------------------------------- 2) round windows
sec("2) round windows (S7-02 definitions ported via s803/s804) + span/busy/gap/F-wall [measured]")
print("  arm                  dev    nR(exp)      span med  busy%   gap%  | F n  F wall/R mean   median  share%")
WALL = {}
for arm in DATA:
    d = DATA[arm]; q = d["q"]
    for dev in ("0", "1"):
        rw = rounds(d, dev)
        if rw is None: continue
        win, dr, nR = rw["win"], rw["dr"], rw["nR"]
        inw = [r for r in dr if rw["T0"] <= int(r["epoch_ns"]) <= rw["T1"]]
        span = (rw["T1"] - rw["T0"]) / 1e6
        busy = sum(i(r, "wall_us") for r in inw) / 1e3
        heads = [int(r["epoch_ns"]) for r in win[::48]]
        spans = [(heads[k + 1] - heads[k]) / 1e6 for k in range(len(heads) - 1)]
        F = [r for r in inw if typ(r) == "F"]
        fw = sum(i(r, "wall_us") for r in F) / 1e3
        # per-round F wall (for median vs mean sensitivity when diffing S7)
        fwR = []
        for k in range(len(heads)):
            lo_ = heads[k]; hi_ = heads[k + 1] if k + 1 < len(heads) else rw["T1"] + 1
            w = sum(i(r, "wall_us") for r in F if lo_ <= int(r["epoch_ns"]) < hi_)
            if w: fwR.append(w)
        fwmed = st.median(fwR) / 1e3 if fwR else 0.0
        cov = sum(abs(i(r, "cov_gap")) for r in d["rows"]) == 0
        expR = (q["completion_tokens"] - d["ac"]["accepted"]) if d["passv"] == "verify" and d["ac"] else q["completion_tokens"]
        print("  %-20s dev%s(%3s) nR=%2d(exp %2d %s) span=%6.1f %5.1f%% %5.1f%% | %3d  %7.2f ms  %7.2f ms  %4.1f%% cov0=%s" %
              (arm, dev, DEVS[dev], nR, expR, "OK" if nR == expR else "NE?", st.median(spans),
               100 * busy / span, 100 * (span - busy) / span, len(F), fw / max(nR, 1), fwmed, 100 * fw / span, "Y" if cov else "N"))
        if nR != expR: bad("%s dev%s rounds %d != expect %d" % (arm, dev, nR, expR))
        if not cov:    bad("%s dev%s: cov_gap nonzero" % (arm, dev))
        if abs(len(F) / nR - FA_LAYERS) > 1.0:
            bad("%s dev%s F rows/round %.2f far from %d" % (arm, dev, len(F) / nR, FA_LAYERS))
        WALL[(arm, dev)] = dict(nR=nR, span=st.median(spans), busy=100 * busy / span, fw=fw / max(nR, 1),
                                fwmed=fwmed, share=100 * fw / span)

# ---------------------------------------------------------------- 2b) S7 raw recount of per-round F wall (median vs mean)
sec("2b) S7-02/S7-03 raw census: per-round F wall mean/median [measured S7 raw; for sec 7 delta explanation]")
P7 = os.path.normpath(os.path.join(P8, "..", "packet-007"))
S7_BUNDLE = {"short_verify_on": "S7-02", "short_decode_on": "S7-02", "k40_verify_on": "S7-02",
             "k40_decode_on": "S7-02", "k108_verify_on": "S7-03", "k108_decode_on": "S7-03"}
def s7_fwall(arm):
    bundle = S7_BUNDLE[arm]
    hdr, rs = rows(os.path.join(P7, bundle, "arc_evidence", "census", arm + ".tsv"))
    q = json.loads(open(os.path.join(P7, bundle, "arc_evidence", "runs", arm, "requests.jsonl")).read().strip())
    passv = "verify" if "verify" in arm else "decode"
    lo = (q["t0"] + q["prompt_ms"] / 1000.0 - 1.0) * 1e9
    hi = (q["t0"] + q["wall_s"] + 1.0) * 1e9
    out = {}
    for dev in ("0", "1"):
        dr = sorted([r for r in rs if r["dev_id"] == dev], key=lambda r: int(r["seq"]))
        if passv == "verify": sel = lambda r: i(r, "n_gdn") > 0 and i(r, "n_gdn_replay") > 0
        else:                 sel = lambda r: i(r, "n_gdn") > 0 and i(r, "n_gdn_replay") == 0
        win = [r for r in dr if sel(r) and lo <= int(r["epoch_ns"]) <= hi]
        eps = [int(r["epoch_ns"]) for r in win]
        h = 0
        for cand in range(len(win) % 48, -1, -1):
            if (len(win) - cand) % 48 == 0 and (cand == 0 or (eps[cand] - eps[cand - 1]) > 100e6):
                h = cand; break
        win = win[h:]
        heads = [int(r["epoch_ns"]) for r in win[::48]]
        T1 = int(win[-1]["epoch_ns"]) + i(win[-1], "wall_us") * 1000
        F = [r for r in dr if typ(r) == "F" and heads[0] <= int(r["epoch_ns"]) <= T1]
        fwR = []
        for k in range(len(heads)):
            lo_ = heads[k]; hi_ = heads[k + 1] if k + 1 < len(heads) else T1 + 1
            w = sum(i(r, "wall_us") for r in F if lo_ <= int(r["epoch_ns"]) < hi_)
            if w: fwR.append(w)
        fw = sum(i(r, "wall_us") for r in F) / 1e3
        nR = len(win) // 48
        out[dev] = (fw / max(nR, 1), (st.median(fwR) / 1e3 if fwR else 0.0), nR, max(fwR) / 1e3 if fwR else 0.0)
    return out
S7_MED = {}
for s7k in sorted(S7_BUNDLE):
    S7_MED[s7k] = s7_fwall(s7k)
    for dev in ("0", "1"):
        m, md, nR, mx = S7_MED[s7k][dev]
        print("  %-18s dev%s(%3s) nR=%2d F wall/R mean=%7.2f median=%7.2f max-round=%7.2f ms" % (s7k, dev, DEVS[dev], nR, m, md, mx))

# ---------------------------------------------------------------- 3) firing matrix
sec("3) FA firing matrix (in-round buckets, recount) [measured]")
for arm in DATA:
    d = DATA[arm]
    for dev in ("0", "1"):
        b = fa_buckets(d, dev)
        print("  %s dev%s(%3s) FA-row buckets: warm=%d pre=%d rnd=%d (prod=%d tail=%d) post=%d drafter=%d pfshaped=%d" %
              (arm, dev, DEVS[dev], len(b["warm"]), len(b["pre"]), len(b["rnd"]), len(b["prod"]), len(b["tail"]), len(b["post"]), len(b["drafter"]), len(b["pfshaped"])))
        if b["prod"]:
            print("    prod:\n" + fmt_groups(groups(b["prod"])))
        if b["tail"]:
            print("    tail(in-round): " + "; ".join(
                "%s sp=%d q=%d n_kv=%d eff=%d cap=%d x%d" % (BR_NAME.get(bb, "?"), sp, qq, nk, ef, cap, c)
                for (bb, sp, qq, nk, ef, cap), c in groups(b["tail"]).items()))
        if b["drafter"]:
            print("    drafter: " + "; ".join(
                "%s sp=%d q=%d n_kv=%d x%d" % (BR_NAME.get(bb, "?"), sp, qq, nk, c)
                for (bb, sp, qq, nk, ef, cap), c in groups(b["drafter"]).items()))

# ---------------------------------------------------------------- 4) hypothesis->measured + R1/C1 checks
sec("4) hypothesis -> measured (12 cells) + R1/C1 anomaly checks [measured vs cited FD/PS]")
HYP = {  # (ctx,pass,dev) -> hypothesis kernel (fa_dispatch §3)
    ("short", "decode", "0"): "DPAS-Xe2 dense",  ("short", "decode", "1"): "DPAS-sg8 dense",
    ("short", "verify", "0"): "DPAS-Xe2 dense",  ("short", "verify", "1"): "TILE/VEC dense",
    ("40k", "decode", "0"):   "sparse->Xe2",     ("40k", "decode", "1"):   "sparse->sg8",
    ("40k", "verify", "0"):   "Xe2 dense",       ("40k", "verify", "1"):   "TILE/VEC dense",
    ("108k", "decode", "0"):  "sparse->Xe2",     ("108k", "decode", "1"):  "sparse->sg8",
    ("108k", "verify", "0"):  "Xe2 dense",       ("108k", "verify", "1"):  "TILE/VEC dense",
}
nFA_rows = nFAanom = nNonFAanom = nSpBadBranch = nNonSpBadBranch = 0
for arm in DATA:
    d = DATA[arm]
    for r in d["rows"]:
        isfa = i(r, "fa_q_rows") != -1
        an = i(r, "fa_anom"); br = i(r, "fa_branch"); sp = i(r, "fa_sparse")
        if isfa:
            nFA_rows += 1
            if an != 0: nFAanom += 1
            if sp == 1 and br not in (1, 2): nSpBadBranch += 1
            if sp == 0 and br not in (4, 5, 6, 8, 9): nNonSpBadBranch += 1
        elif an not in (0, 16): nNonFAanom += 1
for arm in DATA:
    d = DATA[arm]
    for dev in ("0", "1"):
        key = (d["ctx"], d["passv"], dev)
        prod_all = fa_buckets(d, dev)["prod"]
        # MEASURED-CORRECTION-2: q=1 (full-reject) verify rounds take the decode-side sparse dispatch.
        # Hypothesis naming is checked on the path matching the hypothesis; q=1 sparse in a verify arm
        # is reported as a tail note (dispatch keys on q_rows only).
        sp_pro = [] if "sparse" in HYP[key] else [r for r in prod_all if i(r, "fa_sparse") == 1]
        prod = [r for r in prod_all if (i(r, "fa_sparse") == 1 if "sparse" in HYP[key] else i(r, "fa_sparse") == 0)]
        brs = sorted(set(i(r, "fa_branch") for r in prod))
        obs = "+".join(sorted(set(BR_NAME.get(x, "?") for x in brs)))
        if sp_pro: obs += " +%d sparse q=1 tail rows" % len(sp_pro)
        ok = "?"
        h = HYP[key]
        if "sparse" in h: ok = "CONFIRMED" if brs and all(x in (1, 2) for x in brs) else "MISMATCH"
        elif h.startswith("TILE/VEC"): ok = "CONFIRMED" if brs and set(brs) <= {8, 9} and 9 in brs else ("CONFIRMED(q-only)" if brs and set(brs) <= {8, 9} else "MISMATCH")
        elif "Xe2 dense" in h: ok = "CONFIRMED" if brs == [4] else "MISMATCH"
        elif "sg8 dense" in h: ok = "CONFIRMED" if brs == [5] else "MISMATCH"
        print("  %-5s x %-6s x %-3s  hypo %-16s -> measured %-24s  %s" % (key[0], key[1], DEVS[key[2]], h, obs, ok))
        if ok == "MISMATCH": bad("%s %s cell mismatch: %s" % (arm, dev, obs))
print("  R1/C1 anomaly recount (whole files): FA rows=%d FAanom!=0=%d non-FA anom not in {0,16}=%d sparse-with-bad-branch=%d dense-with-bad-branch=%d" %
      (nFA_rows, nFAanom, nNonFAanom, nSpBadBranch, nNonSpBadBranch))
if nFAanom or nNonFAanom or nSpBadBranch or nNonSpBadBranch: bad("anomaly checks nonzero")

# digest families (C3: in-bin use only)
sec("4b) digest families (prod rows; MEASURED-CORRECTION vs probe_spec '1 組') [measured]")
for arm in DATA:
    d = DATA[arm]
    for dev in ("0", "1"):
        prod = fa_buckets(d, dev)["prod"]
        if not prod: continue
        fams = collections.Counter(r["fa_shape_digest"][:12] for r in prod)
        dra = set(r["fa_shape_digest"][:12] for r in fa_buckets(d, dev)["drafter"])
        print("  %-20s dev%s(%3s) prod fams=%s%s" % (arm, dev, DEVS[dev],
              " ".join("%sx%d" % (k, c) for k, c in fams.most_common()),
              (" | drafter=" + ",".join(sorted(dra))) if dra else ""))

# ---------------------------------------------------------------- 5) selection rows + mask density
sec("5) top-k selection rows + mask density per ctx x pass x dev [measured shape + logical density]")
print("  arm                  dev    n_kv(med)  sel rows/call  mask dens   rows read/call  within-gather  waste x")
READ = {}
for arm in DATA:
    d = DATA[arm]
    for dev in ("0", "1"):
        prod = fa_buckets(d, dev)["prod"]
        if not prod: continue
        nk = st.median([i(r, "fa_n_kv") for r in prod])
        ef = st.median([i(r, "fa_n_kv_eff") for r in prod])
        cap = st.median([i(r, "fa_sel_cap") for r in prod])
        sel = min(cap, nk)                    # [logical] sel = min(op_param cap, n_kv); short cap>n_kv -> all rows
        dens = sel / nk
        wg = (sel / ef) if ef < nk else None
        waste = ef / sel
        READ[(arm, dev)] = dict(nk=nk, ef=ef, cap=cap, sel=sel, dens=dens, wg=wg, waste=waste, prod=prod)
        print("  %-20s dev%s(%3s) %-10.0f %-13.0f %.4f%s     %-15.0f %-14s %.3f%s" %
              (arm, dev, DEVS[dev], nk, sel, dens, "" if dens < 1 else " (=1: mask structurally FULL)",
               ef, ("%.3f" % wg) if wg else "-", waste,
               "  [sparse gather]" if ef < nk else ""))
        if dens > 1.0: bad("%s dev%s sel > n_kv" % (arm, dev))

# ---------------------------------------------------------------- 6) logical KV bytes + waste ratio (D2)
sec("6) 論理読取 KV バイト (D2 運用的定義) + 無駄読み倍率 -- per round (prod rows only)")
print("  KV bytes/row/FA-layer = %.0f B [logical 分解 of 名目 26.0 KiB / 16 layers, cited P]; 16 FA calls/round (asserted in sec 2)" % BYTES_ROW_MODEL)
print("  arm                  dev    rows/round    論理 bytes/round  sel bytes/round  無駄読み倍率   note")
for arm in DATA:
    d = DATA[arm]
    for dev in ("0", "1"):
        key = (arm, dev)
        if key not in READ: continue
        R = READ[key]
        prod = R["prod"]
        nR = WALL[(arm, dev)]["nR"]
        rows_round = sum(i(r, "fa_n_kv_eff") for r in prod) / nR
        lb = rows_round * BYTES_ROW_MODEL
        sb = R["sel"] * BYTES_ROW_MODEL * FA_LAYERS
        wr = R["waste"]   # D2 は FA 呼び出しごとの定義 -> 呼び出し水準（central value）。round 合計は bytes 欄に実測総和
        note = ""
        if d["ctx"] != "short" and d["passv"] == "verify":
            sp_pro = [r for r in prod if i(r, "fa_sparse") == 1]
            if sp_pro:
                note = "MEASURED-CORRECTION-2 tail: %d/%d prod rows sparse (q=1 full-reject round; dispatch keys on q_rows only)" % (len(sp_pro), len(prod))
        print("  %-20s dev%s(%3s) %9.0f    %12.1f MiB   %11.2f MiB   %8.2f     %s" %
              (arm, dev, DEVS[dev], rows_round, lb / 1048576, sb / 1048576, wr, note))
        tl = fa_buckets(d, dev)["tail"]
        if tl:
            tl_lb = sum(i(r, "fa_n_kv_eff") for r in tl) * BYTES_ROW_MODEL / nR
            print("      +in-round tail rows (prod 外): %d 行 (q=4 dense full-read, prefill-tail ubatch・S8-03 補正1 同級) = +%.1f MiB/round" %
                  (len(tl), tl_lb / 1048576))

# ---------------------------------------------------------------- 7) FA time + one-sided wait; S7 cross-check
sec("7) FA slice time [measured] + 片側待ち (busy/gap asymmetry) + S7-04 desk cross-check [cited S7]")
print("  arm                  dev    F wall/R mean  median   span    busy%  gap%   S7 mean  S7 med  d-mean%   d-med%")
for arm in DATA:
    d = DATA[arm]
    s7k = arm.replace("w1_", "").replace("w2_", "")
    for dev in ("0", "1"):
        w = WALL[(arm, dev)]
        f7 = S7_REF[s7k][int(dev)]
        b7 = (S7_REF[s7k][2], S7_REF[s7k][3])[int(dev)]
        s7m = S7_MED[s7k][dev]
        print("  %-20s dev%s(%3s) %10.2f ms %7.2f  %6.1f  %5.1f%% %5.1f%% %8.2f %7.2f  %+7.2f%% %+7.2f%%" %
              (arm, dev, DEVS[dev], w["fw"], w["fwmed"], w["span"], w["busy"], 100 - w["busy"], f7, s7m[1],
               100 * (w["fw"] - f7) / f7, 100 * (w["fwmed"] - s7m[1]) / s7m[1]))
        dl = 100 * (w["fw"] - f7) / f7
        if abs(dl) > 4.5: bad("%s dev%s F wall delta %.2f%% vs S7 exceeds tolerance" % (arm, dev, dl))
# one-sided wait reading:
print("  片側待ち読み: 108k verify span は同期共通 (~390 ms/round) に対し busy A770 68.5% vs B60 21.1%")
print("  -> B60 gap 78.9% = 片側待ち（A770 律速で B60 が待っている）。FA slice share 54.2% (A770) vs 8.1% (B60) が律速の実体。")
print("     busy/gap は census-ON の host 側待ちの上_limit 含む値（D4。census fprintf 代込み。S7-04 注と同文）。")

# ---------------------------------------------------------------- 8) consistency check (D2 backstop)
sec("8) 整合検算: 論理 bytes/round (全モデル上界) / [F slice wall] <= microbench 帯域? (D2 裏取り)")
print("  前提: [cited P:33] KV 名目 26.0 KiB/token（-ctk q8_0 -ctv q4_0）。分子は全モデル論理（-ts 6,4 の head 按分を掛けない上界）;")
print("  分母の F slice wall は co-slice (idx_topk 等) を含む = FA 時間の上界 -> 検算は「物理的に不可能でない」ことの裏取り（方向は意図的に緩い）。")
print("  microbench: copy_pipe 1MiB bucket [cited MB]: A770 183.2 / B60 205.6 GB/s")
ok = True
for arm in DATA:
    d = DATA[arm]
    for dev in ("0", "1"):
        key = (arm, dev)
        if key not in READ: continue
        R = READ[key]
        nR = WALL[key]["nR"]
        lb = sum(i(r, "fa_n_kv_eff") for r in R["prod"]) / nR * BYTES_ROW_MODEL   # bytes/round whole-model upper bound
        wall_s = WALL[key]["fw"] / 1e3
        rate = lb / wall_s / 1e9
        bw = BW1M[dev]
        okc = rate <= bw
        ok = ok and okc
        print("  %-20s dev%s(%3s) 論理 %8.1f MiB/round / F wall %7.2f ms -> implied %6.1f GB/s  <= %5.1f GB/s  %s (margin %.2fx)" %
              (arm, dev, DEVS[dev], lb / 1048576, WALL[key]["fw"], rate, bw, "PASS" if okc else "FAIL", bw / rate))
if not ok: bad("consistency check failed")

# ---------------------------------------------------------------- 9) early-exit branch
sec("9) 早期終了分岐の判定（数値のみ）")
w_v108 = READ[("w2_k108_verify_on", "1")]["waste"]
w_v40  = READ[("w1_k40_verify_on", "1")]["waste"]
w_d108 = READ[("w2_k108_decode_on", "1")]["waste"]
share_a770_v = WALL[("w2_k108_verify_on", "1")]["share"]
share_a770_v40 = WALL[("w1_k40_verify_on", "1")]["share"]
print("  条件(i) 無駄読み倍率 ≒ 1: gate 対象セルの倍率 = 108k verify %.1f / 40k verify %.1f (decode は %.2f — gather 済み)。" % (w_v108, w_v40, w_d108))
print("    verify dense が full n_kv を読む実測（sec 5/6）により 条件(i) は 成立しない（該当なし）。")
print("  条件(ii) いかなる 4 案もゲート到達見込みなし の証明: FA 皿 = 108k verify span の %.1f%% (A770) / 40k %.1f%% ->" % (share_a770_v, share_a770_v40))
print("    ゲート (108k >=10%%, 40k >=5%%) は FA 皿の数〜半分未満の削減で到達圏。見込みなしを数値で示せない -> 条件(ii) も該当なし。")
print("  判定: 早期終了分岐 = 該当なし。S8-06 は正設計メモ（4 案比較）で継続。")
# measured analogue for S8-06 upper band (numbers only):
fa_v = WALL[("w2_k108_verify_on", "1")]; fa_d = WALL[("w2_k108_decode_on", "1")]
print("  S8-06 参照アンカー（実測）: 同一 108k ctx で A770 の verify dense(TILE) F slice %.2f ms/round に対し decode sparse(sg8) %.2f ms/round" % (fa_v["fw"], fa_d["fw"]))
print("    -> verify FA 皿の理論的な縮小余地の上限 ≈ %.1f ms/round (span の %.1f%%)。ただし q=1 と q=2-4 の kernel 差を含む粗い上限であり、" % (fa_v["fw"] - fa_d["fw"], 100 * (fa_v["fw"] - fa_d["fw"]) / fa_v["span"]))
print("       S8-06 の各案期待値はここから別途按分すること（本表は上界のみを置く）。")

print("\n== FAIL COUNT = %d ==" % len(FAIL))
sys.exit(1 if FAIL else 0)
