#!/usr/bin/env python3
# s808_analyze.py -- packet-008 S8-08 desk analysis (GPU window W3: correctness 3 points +
# 40k matched speed gate + short regression + needle arms).
#
# Reproduce:  cd campaign/packets/logs/packet-008/S8-08 && python3 analysis/s808_analyze.py > analysis/analysis-out.txt 2>&1
# Reads raw files only: arc_evidence/census/*.tsv, arc_evidence/runs/<arm>/*, timeline.txt.
# Every count printed here is recounted from the raw files (standing lesson 地図 Notes 事実4).
# Round/slice/window definitions: S7-02 finalized text (port verbatim through s803/s804):
#   selectors, 48-alignment stray trim, typ(). Reduction algorithm: plan D3 (median-primary,
#   sensitivity line = drop first+last span, mean/p10/p90, per-round normalization, acceptance
#   and mean-len 併記). Digest use = in-bin identity/grouping ONLY (CR-S807 carry C3 lineage).
# Bin: p008-fa-meas build 12990@d29ab46d5 = probe@9d4a7a986 + S8-07 gate cherry-pick (MEASUREMENT
# ONLY). Arms differ ONLY in GGML_SYCL_SPARSE_FA_QMAX (env8 + census + probe L1 on all arms).
import csv, json, os, re, sys, statistics as st

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
CEN  = os.path.join(ROOT, "arc_evidence", "census")
RUNS = os.path.join(ROOT, "arc_evidence", "runs")

ARMS = {  # arm -> (ctx, pass, kind)
    "w3_warm_dbg_gate":   ("k40", "verify", "debug"),
    "w3_k40_dbg_base":    ("k40", "verify", "debug"),
    "w3_k40_base":        ("k40", "verify", "measured"),
    "w3_k40_gate":        ("k40", "verify", "measured"),
    "w3_short_base":      ("short", "verify", "measured"),
    "w3_short_gate":      ("short", "verify", "measured"),
    "w3_needle_gate":     ("needle", "chat", "needle"),
    "w3_k40_base_replay": ("k40", "verify", "replay"),
}
DEVS = {"0": "B60", "1": "A770"}
SHA_BASE = {"k40": "d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8",
            "short": "ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630"}
WIDTH = {1: 2560, 2: 4608, 3: 6656, 4: 8704}   # PAD(q*2051+margin,256) table (S8-07 unit-tested)
GATE = 0.05          # 40k acceptance line (plan D4)
BAND = 0.005         # ±0.5pp -> band-stop (owner) reading
FAIL = []
def sec(t): print("\n== %s ==" % t)
def bad(m):
    FAIL.append(m); print("  [FAIL] " + m)
def rows(p):
    with open(p) as f: return list(csv.DictReader(f, delimiter="\t"))
def i(r, k): return int(r[k])
def reqs(arm):
    p = os.path.join(RUNS, arm, "requests.jsonl")
    return [json.loads(l) for l in open(p) if l.strip()] if os.path.exists(p) else []
def accept(arm):
    p = os.path.join(RUNS, arm, "acceptance_lines.txt")
    if not os.path.exists(p) or os.path.getsize(p) == 0: return None
    txt = open(p).read().strip().splitlines()[-1]
    if "draft acceptance" not in txt: return None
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

DATA = {}
def load():
    for arm, (ctx, passv, kind) in ARMS.items():
        d = {"arm": arm, "ctx": ctx, "pass": passv, "kind": kind,
             "recs": reqs(arm), "ac": accept(arm)}
        if kind in ("replay",) and not d["recs"]: continue
        tsv = os.path.join(CEN, arm + ".tsv")
        d["tsv"] = tsv if os.path.exists(tsv) else None
        if d["tsv"]: d["rows"] = rows(tsv)
        if not d["recs"] and not d["tsv"]: continue   # arm not present in this bundle
        DATA[arm] = d

def rounds(d, dev):
    c = d.setdefault("_rounds", {})
    if dev in c: return c[dev]
    q = d["recs"][-1]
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
    if win and (len(win) - h) % 48 == 0:
        win2 = win[h:]
        res = dict(lo=lo, hi=hi, dr=dr, win=win2, nR=len(win2) // 48,
                   T0=int(win2[0]["epoch_ns"]),
                   T1=int(win2[-1]["epoch_ns"]) + i(win2[-1], "wall_us") * 1000, trimmed=h)
    c[dev] = res
    return res

def spans(d, dev):
    c = d.setdefault("_spans", {})
    if dev in c: return c[dev]
    if not d.get("rows") or not d.get("recs"): c[dev] = None; return None
    rw = rounds(d, dev)
    if not rw: c[dev] = None; return None
    heads = [int(r["epoch_ns"]) for r in rw["win"][::48]]
    c[dev] = [(heads[k + 1] - heads[k]) / 1e6 for k in range(len(heads) - 1)]
    return c[dev]

def pct(vals, p):
    s = sorted(vals); k = (len(s) - 1) * p
    f, c2 = int(k), min(int(k) + 1, len(s) - 1)
    return s[f] + (s[c2] - s[f]) * (k - f)

def line(vals):
    return "n=%2d med=%8.2f mean=%8.2f p10=%8.2f p90=%8.2f" % (
        len(vals), st.median(vals), st.mean(vals), pct(vals, .1), pct(vals, .9))

def main():
    load()
    print("== 0) header ==")
    print("  S8-08 desk. Bin p008-fa-meas build 12990@d29ab46d5 (probe lineage 9d4a7a986 + S8-07")
    print("  gate cherry-pick fa6f0e67f). ALL arms: env8 + census ON + probe L1 ON; arms differ ONLY")
    print("  in GGML_SYCL_SPARSE_FA_QMAX. Greedy seed 1234. dev0=B60 dev1=A770. Shares per-device, never summed.")

    sec("1) per-arm facts (raw requests.jsonl + acceptance; C5 dump-line env values)")
    for arm in ARMS:
        if arm not in DATA: continue
        d = DATA[arm]
        if arm == "w3_needle_gate":
            for r in d["recs"]:
                print("  %-20s %s tok=%s found=%s wall=%.1fs" % (arm, r["id"], r.get("prompt_tokens"), r.get("needle_code_found"), r.get("wall_s") or 0))
            continue
        q = d["recs"][-1] if d["recs"] else None
        ac = d["ac"]
        acs = ("acceptance=%.5f accepted=%d/%d meanlen=%.2f" % (ac["acc"], ac["accepted"], ac["generated"], ac["meanlen"])) if ac else "-"
        if q:
            print("  %-20s tok=%s/%s wall=%7.1fs prompt_ms=%9.0f tps=%.3f sha=%s.. | %s" % (
                arm, q.get("prompt_tokens"), q.get("completion_tokens"), q["wall_s"], q["prompt_ms"],
                q.get("predicted_tps") or 0, (q.get("content_sha256") or "?")[:12], acs))
        else:
            bad("%s: requests.jsonl missing" % arm)
    # acceptance identity matched pair (D5-1 acceptance-path invariant evidence)
    for a, b in (("w3_k40_base", "w3_k40_gate"), ("w3_short_base", "w3_short_gate")):
        if a in DATA and b in DATA and DATA[a]["ac"] and DATA[b]["ac"]:
            x, y = DATA[a]["ac"], DATA[b]["ac"]
            same = (x["accepted"], x["generated"], x["meanlen"]) == (y["accepted"], y["generated"], y["meanlen"])
            print("  acceptance identity %s vs %s: %d/%d %.2f vs %d/%d %.2f -> %s" % (
                a, b, x["accepted"], x["generated"], x["meanlen"], y["accepted"], y["generated"], y["meanlen"],
                "IDENTICAL" if same else "DIFFERS"))
            if not same and ("k40" in a and DATA[a].get("recs") and DATA[b].get("recs")
                             and DATA[a]["recs"][-1]["content_sha256"] == DATA[b]["recs"][-1]["content_sha256"]):
                bad("%s/%s: acceptance differs while content sha identical (unexpected coupling)" % (a, b))

    sec("2) raw TSV recount (rows/cols) [counts from raw files]")
    for arm in ARMS:
        if arm not in DATA or not DATA[arm].get("tsv"): continue
        d = DATA[arm]
        nfx = {}
        with open(d["tsv"]) as f:
            for ln in f: nfx[ln.rstrip("\n").count("\t") + 1] = nfx.get(ln.rstrip("\n").count("\t") + 1, 0) + 1
        cols = max(nfx, key=nfx.get); nrows = sum(nfx.values()) - 1
        ev = os.path.join(RUNS, arm, "census_on_evidence.txt")
        evrows = None
        if os.path.exists(ev):
            m = re.search(r"^rows=(\d+)", open(ev).read(), re.M); evrows = int(m.group(1)) if m else None
        tag = "MATCH" if evrows in (None, nrows) else "MISMATCH"
        if evrows not in (None, nrows): bad("%s: raw rows %d != evidence rows %d" % (arm, nrows, evrows))
        if cols != 64: bad("%s: raw cols %d != 64" % (arm, cols))
        print("  %-20s rows=%-6d cols=%d raw-vs-evidence=%s" % (arm, nrows, cols, tag))

    sec("3) C1/C4 desk recount (R1 scoping; + gate-mode checks: base-leak / ride-beyond-qmax)")
    for arm in ARMS:
        if arm not in DATA or not DATA[arm].get("rows"): continue
        e_m1 = e_an = e_an4 = e_sd = e_pair = c4 = 0
        gmode = "gate" if arm.endswith("_gate") else "base"   # in-run gate mode per arm
        for r in DATA[arm]["rows"]:
            b, sp, an, qr = i(r, "fa_branch"), i(r, "fa_sparse"), i(r, "fa_anom"), i(r, "fa_q_rows")
            if b == -1: e_m1 += 1
            if qr != -1:
                if an != 0: e_an += 1
            elif an not in (0, 16): e_an4 += 1
            # sparse x branch legality -- mode-specific (s808_c1_gate.sh header: probe core
            # L43-47 documented deviation; A770 union rides stamp VEC(8)@q2 / TILE(9)@q>=3).
            if sp == 1 and b == 7: e_sd += 1
            if gmode == "base" and sp == 1 and b in (8, 9): e_sd += 1
            if gmode == "gate" and sp == 1 and b in (4, 5, 6): e_sd += 1
            if gmode == "gate" and sp == 1 and 1 <= qr <= 4 and not (
                    b == 1 or (qr == 1 and b == 2) or (qr == 2 and b == 8) or (qr in (3, 4) and b == 9)):
                e_pair += 1
            if i(r, "fa_mask_rows") or i(r, "fa_mask_finite") or i(r, "fa_mask_nonzero_finite"): c4 += 1
        verdict = "PASS" if not (e_m1 or e_an or e_an4 or e_sd or e_pair or c4) else "STOP"
        if c4: bad("%s: C4 mask columns nonzero on level-1 arm (%d rows)" % (arm, c4))
        gatef = os.path.join(RUNS, arm, "c1_gate.txt")
        gl = "missing"
        if os.path.exists(gatef):
            gl = next((l.split(": ")[-1].strip() for l in open(gatef) if l.startswith("GATE_VERDICT")), "missing")
        print("  %-20s desk(branch-1=%d FAanom=%d nonFAanomX=%d sparseBrIllegal=%d sparsePairIllegal=%d maskrows=%d) -> %s | in-run[%s]" % (
            arm, e_m1, e_an, e_an4, e_sd, e_pair, c4, verdict, gl))
        if gl not in ("PASS", "missing"): bad("%s: in-run gate STOP" % arm)

    sec("4) ride table (probe cols 54-64 in-round+pre histogram; firing evidence per CR carry 5)")
    for arm in ARMS:
        if arm not in DATA or not DATA[arm].get("rows"): continue
        hist = {}
        for r in DATA[arm]["rows"]:
            if i(r, "n_fa") < 1: continue
            sp, qr, eff, cap = i(r, "fa_sparse"), i(r, "fa_q_rows"), i(r, "fa_n_kv_eff"), i(r, "fa_sel_cap")
            if sp: hist[(qr, eff, cap)] = hist.get((qr, eff, cap), 0) + 1
        print("  %s:" % arm)
        for (qr, eff, cap), c in sorted(hist.items()):
            exp = WIDTH.get(qr)
            flag = "" if exp is None or eff == exp else " [EFF != PAD-table(%s)" % exp
            print("    sparse q=%-3d eff=%-6d cap=%-5d x%-5d%s" % (qr, eff, cap, c, flag))

    sec("5) greedy content sha genealogy (accuracy point 2; D5-2 exact-match discipline)")
    for arm, ctx in (("w3_k40_base", "k40"), ("w3_k40_gate", "k40"), ("w3_k40_dbg_base", "k40"),
                     ("w3_warm_dbg_gate", "k40"), ("w3_short_base", "short"), ("w3_short_gate", "short")):
        if arm not in DATA or not DATA[arm]["recs"]: continue
        sha = DATA[arm]["recs"][-1].get("content_sha256")
        ok = sha == SHA_BASE[ctx]
        print("  %-20s sha=%s vs genealogy %s -> %s" % (arm, (sha or "?")[:16] + "..", SHA_BASE[ctx][:16] + "..",
                                                        "MATCH" if ok else "MISMATCH"))
        if not ok: bad("%s: greedy sha != genealogy base (see sha arbitration file if present)" % arm)
    arb = os.path.join(ROOT, "sha_arbitration.txt")
    if os.path.exists(arb):
        print("  sha_arbitration.txt present (control was triggered):")
        for ln in open(arb): print("    " + ln.rstrip())

    sec("6) needle arms (accuracy point 3; anomaly band = early-long with total > 28,672)")
    if "w3_needle_gate" in DATA:
        for r in DATA["w3_needle_gate"]["recs"]:
            band = "ANOMALY-BAND" if ("early-long" in r["id"] and (r.get("prompt_tokens") or 0) > 28672) else "control"
            print("  %-24s tok=%-7s found=%-5s [%s]" % (r["id"], r.get("prompt_tokens"), r.get("needle_code_found"), band))
        allfound = all(r.get("needle_code_found") is True for r in DATA["w3_needle_gate"]["recs"]) and len(DATA["w3_needle_gate"]["recs"]) == 3
        print("  NEEDLE_VERDICT: %s" % ("PASS (3/3 found)" if allfound else "FAIL"))
        if not allfound: bad("needle arms not all found (accuracy point 3)")

    sec("7) DEBUG arms: OVERFLOW=0 + q coverage + selection-count identity (accuracy point 1, CR-S807-03)")
    for arm in ("w3_warm_dbg_gate", "w3_k40_dbg_base"):
        if arm not in DATA: continue
        f = os.path.join(RUNS, arm, "debug_decode_lines.txt")
        if not os.path.exists(f):
            print("  %-20s debug_decode_lines.txt missing" % arm); continue
        seq, ovf, qs = [], 0, {}
        for ln in open(f):
            m = dict(re.findall(r"(\w+)=(-?\d+)", ln))
            if "OVERFLOW" in ln: ovf += 1
            qs[m.get("q", "?")] = qs.get(m.get("q", "?"), 0) + 1
            if m.get("q") == "1": seq.append((int(m["n_kv"]), int(m["finite"])))
        print("  %-20s lines=%d OVERFLOW=%d q-histogram=%s q1_seq=%d" % (
            arm, sum(qs.values()), ovf, dict(sorted(qs.items())), len(seq)))
        if ovf: bad("%s: OVERFLOW markers=%d (must be 0)" % (arm, ovf))
        DATA[arm]["_q1"] = seq
    if all(a in DATA and "_q1" in DATA[a] for a in ("w3_warm_dbg_gate", "w3_k40_dbg_base")):
        g, b = DATA["w3_warm_dbg_gate"]["_q1"], DATA["w3_k40_dbg_base"]["_q1"]
        if not g and not b:
            print("  q=1 (n_kv,h_cnt) cross-arm identity: VACUOUS (no q=1 decode rides in this corpus"
                  " -- 40k verify had no fully-rejected rounds in W1 lineage; q=1 machinery evidence = "
                  "W2 108k canon + 62,500-check unit table + env-off non-interference desk argument)")
        else:
            same = g == b
            detail = ""
            if not same and len(g) == len(b):
                diffs = [(x, y) for x, y in zip(g, b) if x != y]
                detail = " first_diffs=%s" % diffs[:3]
            print("  q=1 (n_kv,h_cnt) call-sequence identity gate-debug vs base-debug: %s%s (D5-1 selection-count invariant)" % (
                "IDENTICAL" if same else "DIFFERS", detail))
            if not same: bad("q=1 selection-count sequences differ across debug arms")

    sec("8) matched reduction (D3 algorithm; median-primary; sensitivity line; per-round)")
    for ctx, base, gate in (("40k", "w3_k40_base", "w3_k40_gate"), ("short", "w3_short_base", "w3_short_gate")):
        for dev in ("0", "1"):
            if base not in DATA or gate not in DATA: continue
            sb, sg = spans(DATA[base], dev), spans(DATA[gate], dev)
            if not sb or not sg:
                bad("%s dev%s: spans unavailable (round detection failed)" % (base if not sb else gate, dev)); continue
            if len(sb) != len(sg):
                bad("%s dev%s: round counts differ base=%d gate=%d (per-round normalization impossible)" % (ctx, dev, len(sb), len(sg)))
            red = (st.median(sb) - st.median(sg)) / st.median(sb)
            b2, g2 = sb[1:-1], sg[1:-1]
            red_s = (st.median(b2) - st.median(g2)) / st.median(b2) if len(b2) > 2 else float("nan")
            red_mean = (st.mean(sb) - st.mean(sg)) / st.mean(sb)
            print("  %s dev%s(%3s) base: %s" % (ctx, dev, DEVS[dev], line(sb)))
            print("  %s dev%s(%3s) gate: %s" % ("", dev, "", line(sg)))
            print("  %s dev%s(%3s) reduction med=%+.3f%% (sens line [drop 1st+last]=%+.3f%% | mean-driven=%+.3f%%)" % (
                "", dev, "", 100 * red, 100 * red_s, 100 * red_mean))
            if ctx == "40k":
                for tag, v in (("med", red), ("sens", red_s)):
                    if abs(v - GATE) <= BAND:
                        print("    [BAND] %s line %+.3f%% within ±%.1fpp of 5%% gate -> owner band-stop reading applies" % (tag, 100 * v, 100 * BAND))
                verdict = "PASS" if min(red, red_s) >= GATE else ("BAND" if min(abs(red - GATE), abs(red_s - GATE)) <= BAND else "BELOW-5%")
                print("  40k gate verdict dev%s: %s (median-primary, invariant-on-sens-line)" % (dev, verdict))
    # short regression check: gate must not be WORSE by >=2% (plan D4)
    for dev in ("0", "1"):
        if all(a in DATA for a in ("w3_short_base", "w3_short_gate")):
            sb, sg = spans(DATA["w3_short_base"], dev), spans(DATA["w3_short_gate"], dev)
            if sb and sg:
                reg = (st.median(sb) - st.median(sg)) / st.median(sb)
                flag = "REGRESSION-FLAG" if reg <= -0.02 else "ok"
                print("  short dev%s gate-vs-base = %+.3f%% (worsening >=2%% -> 計上) -> %s" % (dev, 100 * reg, flag))
                if reg <= -0.02: bad("short regression >= 2%% at dev%s" % dev)

    sec("9) JIT per arm (warm absorbs declared +1; later arms strict steady)")
    steady = os.path.join(ROOT, "arc_evidence", "jit_steady.txt")
    if not os.path.exists(steady): steady = os.path.join(ROOT, "jit_steady.txt")
    if os.path.exists(steady): print("  steady file: " + open(steady).read().strip())
    for arm in ARMS:
        if arm not in DATA: continue
        jb = os.path.join(RUNS, arm, "jit_before.txt"); ja = os.path.join(RUNS, arm, "jit_after.txt")
        if not (os.path.exists(jb) and os.path.exists(ja)):
            print("  %-20s jit snapshots missing" % arm); continue
        b, a = open(jb).read().strip().split(" at=")[0], open(ja).read().strip().split(" at=")[0]
        print("  %-20s before=[%s] after=[%s] %s" % (arm, b, a, "SAME" if b == a else "DELTA"))

    sec("10) W3 actual elapsed + longest silence (timeline recompute)")
    tl_path = os.path.join(ROOT, "arc_evidence", "timeline.txt")
    if not os.path.exists(tl_path): tl_path = os.path.join(ROOT, "timeline.txt")
    if os.path.exists(tl_path):
        import datetime
        evs = []
        for ln in open(tl_path):
            m = re.match(r"(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3})Z? (.*)", ln.strip())
            if m: evs.append((datetime.datetime.strptime(m.group(1), "%Y-%m-%dT%H:%M:%S.%f"), m.group(2)))
        if evs:
            # LAST complete batch (aborted attempts leave earlier batch_start lines in the raw file)
            starts = [k for k, (t, s) in enumerate(evs) if "BATCH batch_start" in s]
            dones = [k for k, (t, s) in enumerate(evs) if "BATCH batch_done" in s]
            complete = [k for k in starts if any(d > k for d in dones)]
            if complete:
                k0 = complete[-1]; k1 = next(d for d in dones if d > k0)
            else:
                k0, k1 = (starts[-1] if starts else 0), len(evs) - 1
            t0, t1 = evs[k0][0], evs[k1][0]
            win = evs[k0:k1 + 1]
            gaps = sorted([((win[j + 1][0] - win[j][0]), win[j][1], win[j + 1][1]) for j in range(len(win) - 1)],
                          key=lambda g: -g[0].total_seconds())
            print("  W3 elapsed (batch_start->batch_done, last complete batch): %.1f min" % ((t1 - t0).total_seconds() / 60))
            if gaps:
                g = gaps[0]
                print("  longest silence: %.1f min between [%s] and [%s]" % (g[0].total_seconds() / 60, g[1][:60], g[2][:60]))
    print("\n== FAIL summary ==")
    if FAIL:
        for m in FAIL: print("  FAIL: " + m)
        print("  TOTAL FAIL=%d" % len(FAIL)); sys.exit(1)
    print("  none")

main()
