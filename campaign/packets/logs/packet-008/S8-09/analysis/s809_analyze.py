#!/usr/bin/env python3
# s809_analyze.py -- packet-008 S8-09 desk analysis (GPU window W4: 108k matched speed gate).
#
# Reproduce:  cd campaign/packets/logs/packet-008/S8-09 && python3 analysis/s809_analyze.py > analysis/analysis-out.txt 2>&1
# Reads raw files only: arc_evidence/census/*.tsv, arc_evidence/runs/<arm>/*, timeline.txt.
# Every count printed here is recounted from the raw files (standing lesson 地図 Notes 事実4).
# Round/slice/window definitions: S7-02 finalized text (port verbatim through s803/s804/s808):
#   selectors, 48-alignment stray trim, typ(). Reduction algorithm: plan D3 (median-primary,
#   sensitivity line = drop first+last span, mean/p10/p90, per-round normalization, acceptance
#   and mean-len 併記). Gate = 108k verify round >=10% (owner ruling); band +-0.5pp -> owner stop.
# Bin: p008-fa-meas build 12990@d29ab46d5 = probe@9d4a7a986 + S8-07 gate cherry-pick (MEASUREMENT
# ONLY). Arms differ ONLY in GGML_SYCL_SPARSE_FA_QMAX (env8 + census + probe L1 on all arms).
# Delta-1 canon: gate-mode legal-pair table {q1:{1,2},q2:{1,8},q3:{1,9},q4:{1,9}}.
import csv, json, os, re, sys, statistics as st

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
CEN  = os.path.join(ROOT, "arc_evidence", "census")
RUNS = os.path.join(ROOT, "arc_evidence", "runs")

ARMS = {  # arm -> (ctx, pass, kind)
    "w4_warm_gate":         ("k108", "verify", "debug"),
    "w4_k108_base":         ("k108", "verify", "measured"),
    "w4_k108_gate":         ("k108", "verify", "measured"),
    "w4_k108_base_replay":  ("k108", "verify", "replay"),
}
DEVS = {"0": "B60", "1": "A770"}
SHA_BASE = {"k108": "a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72"}
WIDTH = {1: 2560, 2: 4608, 3: 6656, 4: 8704}   # PAD(q*2051+margin,256) table (S8-07 unit-tested)
GATE = 0.10          # 108k acceptance line (plan D4 / owner ruling 2026-12-19)
BAND = 0.005         # +-0.5pp -> band-stop (owner) reading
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
    print("  S8-09 desk. Bin p008-fa-meas build 12990@d29ab46d5 (probe lineage 9d4a7a986 + S8-07")
    print("  gate cherry-pick fa6f0e67f). ALL arms: env8 + census ON + probe L1 ON; arms differ ONLY")
    print("  in GGML_SYCL_SPARSE_FA_QMAX. Greedy seed 1234, prompt 109,158 tok (fixture a2324a90..).")
    print("  dev0=B60 dev1=A770. Shares per-device, never summed. Gate: 108k verify >=10%.")

    sec("1) per-arm facts (raw requests.jsonl + acceptance)")
    for arm in ARMS:
        if arm not in DATA: continue
        d = DATA[arm]
        q = d["recs"][-1] if d["recs"] else None
        ac = d["ac"]
        acs = ("acceptance=%.5f accepted=%d/%d meanlen=%.2f" % (ac["acc"], ac["accepted"], ac["generated"], ac["meanlen"])) if ac else "-"
        if q:
            print("  %-20s tok=%s/%s wall=%7.1fs prompt_ms=%9.0f tps=%.3f sha=%s.. | %s" % (
                arm, q.get("prompt_tokens"), q.get("completion_tokens"), q["wall_s"], q["prompt_ms"],
                q.get("predicted_tps") or 0, (q.get("content_sha256") or "?")[:12], acs))
        else:
            bad("%s: requests.jsonl missing" % arm)
    # cross-window identity (R6 informational): base arm wall vs S8-04 w2_k108_verify_on 1009.3 s
    if "w4_k108_base" in DATA and DATA["w4_k108_base"]["recs"]:
        w = DATA["w4_k108_base"]["recs"][-1]["wall_s"]
        print("  cross-window identity: w4_k108_base wall=%.1fs vs S8-04 w2_k108_verify_on 1009.3s"
              " (ratio %.4f; R6 day-drift +-0.1%% band informational)" % (w, w / 1009.3))
    # acceptance identity matched pair (D5-1 acceptance-path invariant evidence; R5 stop condition)
    if all(a in DATA for a in ("w4_k108_base", "w4_k108_gate")):
        x, y = DATA["w4_k108_base"]["ac"], DATA["w4_k108_gate"]["ac"]
        if x and y:
            same = (x["accepted"], x["generated"], x["meanlen"]) == (y["accepted"], y["generated"], y["meanlen"])
            print("  acceptance identity base vs gate: %d/%d %.2f vs %d/%d %.2f -> %s" % (
                x["accepted"], x["generated"], x["meanlen"], y["accepted"], y["generated"], y["meanlen"],
                "IDENTICAL" if same else "DIFFERS"))
            if not same:
                bad("acceptance differs base vs gate (R5: designed selection-invariant violated -> stop-report)")
            # S7-03/S8-04 canon: 20/30 meanlen 3.00 at this fixture+seed
            if (x["accepted"], x["generated"]) != (20, 30):
                bad("base-arm acceptance %d/%d != S8-04 canon 20/30 (genealogy drift)" % (x["accepted"], x["generated"]))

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

    sec("3) C1/C4 desk recount (R1 scoping; Delta-1 mode table: base=S8-04 canon / gate=legal pairs)")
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
        if verdict == "STOP": bad("%s: desk recount STOP (mode=%s)" % (arm, gmode))
        gatef = os.path.join(RUNS, arm, "c1_gate.txt")
        gl = "missing"
        if os.path.exists(gatef):
            gl = next((l.split(": ")[-1].strip() for l in open(gatef) if l.startswith("GATE_VERDICT")), "missing")
        print("  %-20s [%s] desk(branch-1=%d FAanom=%d nonFAanomX=%d sparseBrIllegal=%d sparsePairIllegal=%d maskrows=%d) -> %s | in-run[%s]" % (
            arm, gmode, e_m1, e_an, e_an4, e_sd, e_pair, c4, verdict, gl))
        if gl not in ("PASS", "missing"): bad("%s: in-run gate STOP" % arm)

    sec("4) ride table (probe cols 54-64; firing evidence per CR carry 5; Delta-1 per-q kernel class)")
    for arm in ARMS:
        if arm not in DATA or not DATA[arm].get("rows"): continue
        hist = {}
        for r in DATA[arm]["rows"]:
            if i(r, "n_fa") < 1: continue
            sp, qr, eff, cap, b = i(r, "fa_sparse"), i(r, "fa_q_rows"), i(r, "fa_n_kv_eff"), i(r, "fa_sel_cap"), i(r, "fa_branch")
            if sp: hist[(qr, eff, cap, r["dev_id"], b)] = hist.get((qr, eff, cap, r["dev_id"], b), 0) + 1
        print("  %s:" % arm)
        for (qr, eff, cap, dev, b), c in sorted(hist.items()):
            exp = WIDTH.get(qr)
            flag = "" if exp is None or eff == exp else " [EFF != PAD-table(%s)]" % exp
            legal = (b == 1) or (qr == 1 and b == 2) or (qr == 2 and b == 8) or (qr in (3, 4) and b == 9)
            print("    dev%s sparse q=%-2d br=%-2d eff=%-6d cap=%-5d x%-5d%s%s" % (
                dev, qr, b, eff, cap, c, flag, "" if legal else " [ILLEGAL-PAIR]"))
            if not legal and arm.endswith("_gate"): bad("%s: illegal (q=%d,b=%d) ride on gate arm" % (arm, qr, b))

    sec("5) greedy content sha genealogy (accuracy: D5-2 exact-match + D6 chain to S7 108k genealogy)")
    for arm in ARMS:
        if arm not in DATA or not DATA[arm]["recs"]: continue
        sha = DATA[arm]["recs"][-1].get("content_sha256")
        ok = sha == SHA_BASE["k108"]
        print("  %-20s sha=%s vs genealogy %s -> %s" % (arm, (sha or "?")[:16] + "..", SHA_BASE["k108"][:16] + "..",
                                                        "MATCH" if ok else "MISMATCH"))
        if arm == "w4_k108_base" and not ok:
            bad("w4_k108_base: greedy sha != S7 genealogy (D6 chain broken -> stop-report, dispatch-mandated)")
    arb = os.path.join(ROOT, "sha_arbitration.txt")
    if os.path.exists(arb):
        print("  sha_arbitration.txt present (control was triggered):")
        for ln in open(arb): print("    " + ln.rstrip())
    else:
        print("  sha_arbitration.txt absent -> README sec.5-1 base-replay control NOT triggered")

    sec("6) DEBUG warm arm: OVERFLOW=0 + q coverage + union bounds at 108k (CR-S807-03; Delta-2)")
    arm = "w4_warm_gate"
    if arm in DATA:
        f = os.path.join(RUNS, arm, "debug_decode_lines.txt")
        if not os.path.exists(f):
            print("  %-20s debug_decode_lines.txt missing" % arm); bad("%s: debug lines missing" % arm)
        else:
            ovf, qs, hmax, gviol = 0, {}, {}, 0
            for ln in open(f):
                m = dict(re.findall(r"(\w+)=(-?\d+)", ln))
                if "OVERFLOW" in ln: ovf += 1
                q = m.get("q", "?")
                qs[q] = qs.get(q, 0) + 1
                hc = int(m.get("finite", -1)); ng = int(m.get("n_kv_g", 0))
                hmax[q] = max(hmax.get(q, -1), hc)
                if hc > ng: gviol += 1
            print("  %-20s lines=%d OVERFLOW=%d q-histogram=%s h_cnt-max-per-q=%s finite<=n_kv_g-violations=%d" % (
                arm, sum(qs.values()), ovf, dict(sorted(qs.items())), dict(sorted(hmax.items())), gviol))
            if ovf: bad("%s: OVERFLOW markers=%d (must be 0)" % (arm, ovf))
            if gviol: bad("%s: h_cnt > n_kv_g on %d lines (union bound violated)" % (arm, gviol))
            if qs.get("4", 0) == 0: bad("%s: no q=4 rides at 108k (gate dead?)" % arm)
            # 108k expectation: q=4 rounds x11/dev + fully-rejected q=1 round x16/dev (S8-04 measured);
            # union across q rows: h_cnt max must EXCEED single-row cap 2051 (multi-row union proof)
            # and stay <= q*2051 (union arithmetic bound).
            for q, hm in sorted(hmax.items()):
                if q in ("2", "3", "4"):
                    if hm <= 2051: print("    [note] q=%s h_cnt max %d <= 2051 (union not exercised beyond single-row cap)" % (q, hm))
                    if hm > 4 * 2051: bad("%s: q=%s h_cnt %d > q*n_sel bound" % (arm, q, hm))

    sec("7) acceptance criterion (6): top-k digest consistency at 108k (composite; declared)")
    # (a) probe eff identity: gate rides eff == PAD-table(q) exactly; base rides eff == 2560 (q=1 only)
    for arm in ("w4_k108_base", "w4_k108_gate"):
        if arm not in DATA or not DATA[arm].get("rows"): continue
        viol = 0; rides = {}
        for r in DATA[arm]["rows"]:
            if i(r, "fa_sparse") != 1: continue
            qr, eff = i(r, "fa_q_rows"), i(r, "fa_n_kv_eff")
            rides[qr] = rides.get(qr, 0) + 1
            if WIDTH.get(qr) != eff: viol += 1
        print("  %-20s sparse rides by q=%s, eff!=PAD-table violations=%d" % (arm, dict(sorted(rides.items())), viol))
        if viol: bad("%s: eff != PAD-table(q) on %d rows" % (arm, viol))
    # (b) q=1 LEG cross-arm identity at 108k (probe-column level: (n_kv, eff, cap) multiset per dev)
    def q1set(arm):
        out = {}
        if arm not in DATA or not DATA[arm].get("rows"): return out
        for r in DATA[arm]["rows"]:
            if i(r, "fa_sparse") == 1 and i(r, "fa_q_rows") == 1:
                out.setdefault(r["dev_id"], []).append((i(r, "fa_n_kv"),
                                                        i(r, "fa_n_kv_eff"), i(r, "fa_sel_cap")))
        return {k: sorted(v) for k, v in out.items()}
    if all(a in DATA for a in ("w4_k108_base", "w4_k108_gate")):
        b1, g1 = q1set("w4_k108_base"), q1set("w4_k108_gate")
        if not b1 and not g1:
            print("  q=1 probe-column cross-arm identity: VACUOUS (no q=1 sparse rides in either arm)")
        else:
            same = b1 == g1
            print("  q=1 (eff,cap) ride multiset per dev base vs gate: %s (base n=%d gate n=%d)" % (
                "IDENTICAL" if same else "DIFFERS",
                sum(len(v) for v in b1.values()), sum(len(v) for v in g1.values())))
            if not same: bad("q=1 ride signature differs base vs gate (legacy leg not preserved)")
        print("  NOTE: composite evidence (no per-row id digest instrument, same declared limitation as")
        print("        S8-08); h_cnt-level (true selected count) cross-arm needs DEBUG on BOTH arms --")
        print("        not run (window saving); union bound proven runtime-side by OVERFLOW=0 in sec.6.")

    sec("8) matched reduction (D3 algorithm; median-primary; sensitivity line; gate >=10%)")
    for dev in ("0", "1"):
        if "w4_k108_base" not in DATA or "w4_k108_gate" not in DATA: continue
        sb, sg = spans(DATA["w4_k108_base"], dev), spans(DATA["w4_k108_gate"], dev)
        if not sb or not sg:
            bad("dev%s: spans unavailable (round detection failed)" % dev); continue
        if len(sb) != len(sg):
            bad("dev%s: round counts differ base=%d gate=%d (per-round normalization impossible)" % (dev, len(sb), len(sg)))
        red = (st.median(sb) - st.median(sg)) / st.median(sb)
        b2, g2 = sb[1:-1], sg[1:-1]
        red_s = (st.median(b2) - st.median(g2)) / st.median(b2) if len(b2) > 2 else float("nan")
        red_mean = (st.mean(sb) - st.mean(sg)) / st.mean(sb)
        print("  108k dev%s(%3s) base: %s" % (dev, DEVS[dev], line(sb)))
        print("       dev%s(%3s) gate: %s" % ("", DEVS[dev], line(sg)))
        print("       dev%s      reduction med=%+.3f%% (sens line [drop 1st+last]=%+.3f%% | mean-driven=%+.3f%%)" % (
            "", 100 * red, 100 * red_s, 100 * red_mean))
        bandhit = [tag for tag, v in (("med", red), ("sens", red_s)) if abs(v - GATE) <= BAND]
        if bandhit:
            print("    [BAND] %s line within +-%.1fpp of 10%% gate -> STOP for owner band ruling (R4)" % (
                ",".join(bandhit), 100 * BAND))
        verdict = "PASS" if min(red, red_s) >= GATE else ("BAND" if bandhit else "BELOW-10%")
        print("  108k gate verdict dev%s: %s (median-primary, invariant-on-sens-line)" % (dev, verdict))
    # per-round normalization + round counts (acceptance 8): spans n / rounds n+1
    for arm in ("w4_k108_base", "w4_k108_gate"):
        if arm not in DATA: continue
        rr = {}
        for dev in ("0", "1"):
            rw = rounds(DATA[arm], dev)
            rr[dev] = rw["nR"] if rw else 0
        print("  %-20s rounds per dev: %s (verify rounds; S8-04 canon 12/12)" % (arm, {DEVS[k]: v for k, v in rr.items()}))
        if rr.get("0") and rr.get("1") and not (rr["0"] == 12 and rr["1"] == 12):
            print("    [note] rounds differ from S8-04 canon 12 -- raw recount authoritative, see sec.1 acceptance")

    sec("9) JIT per arm (warm absorbs/records steady; later arms strict)")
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

    sec("9b) VRAM at 108k (R7: gate adds transient q=4 gather buffers; headroom vs S8-04 min 2.29 GiB)")
    GIB = 1024 ** 3
    for arm in ARMS:
        if arm not in DATA: continue
        p = os.path.join(RUNS, arm, "vram_poll.tsv")
        pl = os.path.join(RUNS, arm, "vram_postload.txt")
        if not os.path.exists(p):
            pls = open(pl).read().strip() if os.path.exists(pl) else "missing"
            print("  %-20s poll absent (post-load only: %s)" % (arm, pls)); continue
        mins, peaks = {}, {}
        for ln in open(p):
            # line form: "<ts> MOD drv=N dev=0 mod=0 size=S free=F keep=1" (drv0=B60 24G, drv1=A770 16G)
            m = re.search(r"MOD drv=(\d+).*?size=(\d+) free=(\d+)", ln)
            if m:
                d, size, free = m.group(1), int(m.group(2)), int(m.group(3))
                mins.setdefault(d, []).append(free); peaks.setdefault(d, []).append(size - free)
        if not mins:
            print("  %-20s poll has no MOD lines" % arm); continue
        s = " | ".join("drv%s(%s) min_free=%.2f max_used=%.2f GiB (n=%d)" % (
            d, DEVS.get(d, "?"), min(v) / GIB, max(peaks[d]) / GIB, len(v)) for d, v in sorted(mins.items()))
        print("  %-20s %s" % (arm, s))

    sec("10) W4 actual elapsed + longest silence (timeline recompute)")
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
            print("  W4 elapsed (batch_start->batch_done, last complete batch): %.1f min" % ((t1 - t0).total_seconds() / 60))
            if gaps:
                g = gaps[0]
                print("  longest silence: %.1f min between [%s] and [%s]" % (g[0].total_seconds() / 60, g[1][:60], g[2][:60]))
    print("\n== FAIL summary ==")
    if FAIL:
        for m in FAIL: print("  FAIL: " + m)
        print("  TOTAL FAIL=%d" % len(FAIL)); sys.exit(1)
    print("  none")

main()
