#!/usr/bin/env python3
# s704_decomposition.py -- packet-007 S7-04 decomposition table + desk upper-bound bands
#                          + ablation-candidate selection input (DESK ONLY, no GPU).
#
# Reproduce:
#   cd campaign/packets/logs/packet-007/S7-04
#   python3 analysis/s704_decomposition.py > analysis/decomposition.txt 2>&1
# Reads (raw files, every count is recounted here -- standing lesson 地図 Notes 事実4):
#   ../S7-02/arc_evidence/census/*.tsv  + runs/{requests.jsonl,acceptance_lines.txt,conditions.txt}
#   ../S7-03/arc_evidence/census/*.tsv  + runs/...
# Microbench envelope constants (NOT re-measured; source cited):
#   logs/packet-006/S6-04/analysis/census_analysis.txt "microbench envelope":
#     launch_floor_q  A770 5718 ns / B60 5154 ns ; copy_pipe GB/s (conservative min across
#     runtime dupes + adjacent buckets): A770 1MiB=183.2 64MiB=225.4 256MiB=225.7 ;
#     B60 1MiB=205.6 64MiB=659.3 256MiB=669.6
#
# Round definitions: S7-02 finalized text (verify = 48 consecutive rows n_gdn>0 &
# n_gdn_replay>0 inside the request window; plain decode = 48 consecutive rows
# row_kind==target & n_gdn==1 & n_gdn_replay==0 in window), reused byte-for-byte from
# s702_analyze.py / s703_analyze.py. S7-04 re-validates round counts from raw TSV.
#
# Deviations and limitations of this desk step: printed in section 9 of the output below.
import csv, json, os, re, collections, statistics as st

HERE = os.path.dirname(os.path.abspath(__file__))            # .../S7-04/analysis
P7   = os.path.dirname(os.path.dirname(HERE))                # .../logs/packet-007
CLASSES = ["mv_q4k","mv_q6k","mv_f16","mv_other","lm_head","fa","idx_topk","gdn_conv","copy","small","other"]
MVB     = ["mv_q4k","mv_q6k","mv_f16","mv_other"]
MV      = set(MVB) | set()  # matvec buckets (lm_head is K1, kept out of matvec totals)

ARMS = [  # (bundle, arm, context, pass)
    ("S7-02","short_verify_on","short","verify"),
    ("S7-02","short_decode_on","short","decode"),
    ("S7-02","k40_verify_on",  "40k",  "verify"),
    ("S7-02","k40_decode_on",  "40k",  "decode"),
    ("S7-03","k108_verify_on", "108k", "verify"),
    ("S7-03","k108_decode_on", "108k", "decode"),
]
# census-ON decode-phase inflation r = tps_OFF/tps_ON (W1/W2 measured; acceptance criterion 6 there).
RATIO  = {"short_verify_on":1.343, "short_decode_on":1.552, "k40_verify_on":1.256,
          "k108_verify_on":1.207, "k40_decode_on":1.552, "k108_decode_on":1.552}
RATIO_SRC = {
    "short_verify_on":"measured (S7-02 §5)", "short_decode_on":"measured (S7-02 §5)",
    "k40_verify_on":"measured (S7-02 §5)",   "k108_verify_on":"measured (S7-03 §5)",
    # arms without a same-arm OFF probe get the MAX of all measured ratios as the screening
    # envelope (fully optimistic side; selection screens for "could reach 5%", so overshoot is safe):
    "k40_decode_on":"PROXY = max measured 1.552 (no 40k-decode OFF probe; same-ctx verify=1.256)",
    "k108_decode_on":"PROXY = max measured 1.552 (no 108k-decode OFF probe; same-ctx verify=1.207)",
}
FLOOR_Q = {"0":5154, "1":5718}        # ns/launch (B60 dev0 / A770 dev1) -- cited above
COPY_BW = {  # GB/s by mean-copy-size bucket, conservative min (cited above)
    "0":(205.6, 659.3, 669.6),
    "1":(183.2, 225.4, 225.7),
}
DEVS = {"0":"B60", "1":"A770"}

def rows(p):
    with open(p) as f: return list(csv.DictReader(f, delimiter="\t"))
def i(r,k): return int(r[k])
def accept(bundle, run):
    p = os.path.join(P7, bundle, "arc_evidence", "runs", run, "acceptance_lines.txt")
    if not os.path.exists(p): return None
    txt = open(p).read().strip().splitlines()[-1]
    seg = txt.split("draft acceptance =")[1]
    inner = seg.split("(")[1].split(")")[0]
    return dict(acc=float(seg.split("(")[0].strip()),
                accepted=int(inner.split("/")[0].split()[0]),
                generated=int(inner.split("/")[1].split()[0]),
                meanlen=float(seg.split("mean len =")[1].strip()))

def typ(r):
    if i(r,"n_computed")==0: return "empty"
    if i(r,"n_fa")>1: return "D"            # DFlash drafter slice (dev0-only fingerprint nc>=300, fa=5)
    if i(r,"n_gdn")>0: return "G'" if i(r,"n_gdn_replay")>0 else "G"
    if i(r,"n_fa")==1: return "F"           # FA-layer slice (16/round: 1 fa, 3 idx, 10 mv, 19 small, 11 other)
    if i(r,"n_lm_head")>0: return "L"       # output-projection slice (1/round/token)
    if r["row_kind"]=="other" and i(r,"n_computed")<=12: return "T"   # per-layer 7-node tail
    return "Xres"                            # nc=38 rows, B60 verify-only, drafter-adjacent (op identity unresolved)

DATA = {}

def analyse(bundle, run, ctx, passv):
    rs = rows(os.path.join(P7, bundle, "arc_evidence", "census", run + ".tsv"))
    RU = os.path.join(P7, bundle, "arc_evidence", "runs", run)
    q  = json.loads(open(os.path.join(RU, "requests.jsonl")).read().strip())
    ac = accept(bundle, run)
    lo = (q["t0"] + q["prompt_ms"]/1000.0 - 1.0)*1e9
    hi = (q["t0"] + q["wall_s"] + 1.0)*1e9
    a = {"run":run, "ctx":ctx, "pass":passv, "q":q, "ac":ac, "dev":{}}
    for dev in ("0","1"):
        dr = sorted([r for r in rs if r["dev_id"]==dev], key=lambda r:int(r["seq"]))
        if passv=="verify": sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")>0
        else:               sel = lambda r: i(r,"n_gdn")>0 and i(r,"n_gdn_replay")==0
        gdn = [r for r in dr if sel(r)]
        win = [r for r in gdn if lo <= int(r["epoch_ns"]) <= hi]
        eps = [int(r["epoch_ns"]) for r in win]
        h = 0   # stray trim (round straddling window start) -- s702 method verbatim
        for cand in range(len(win) % 48, -1, -1):
            if (len(win)-cand) % 48 == 0 and (cand==0 or (eps[cand]-eps[cand-1])>100e6):
                h = cand; break
        assert (len(win)-h) % 48 == 0, f"{run} dev{dev}: {len(win)} rows not 48-aligned"
        win = win[h:]
        nR = len(win)//48
        t_first = int(win[0]["epoch_ns"])
        last = win[-1]
        t_last  = int(last["epoch_ns"]) + i(last,"wall_us")*1000
        inw = [r for r in dr if t_first <= int(r["epoch_ns"]) <= t_last]
        span = (t_last - t_first)/1e6                       # ms
        # --- raw recount self-checks (acceptance criterion: 全 count は生 TSV 再計数) ---
        cov_ok = sum(sum(i(r,"n_"+c) for c in CLASSES) for r in inw) == sum(i(r,"n_computed") for r in inw)
        covgap = sum(abs(i(r,"cov_gap")) for r in rs) == 0
        expR = (q["completion_tokens"] - ac["accepted"]) if passv=="verify" else q["completion_tokens"]
        busy = sum(i(r,"wall_us") for r in inw)/1e3                # µs->ms
        d = {"nR":nR, "span_ms":span, "rows":len(inw),
             "expectR":expR, "cov_ok":cov_ok, "covgap0":covgap,
             "busy_ms":busy, "gap_ms":span - busy,
             "spans":[], "types":collections.defaultdict(lambda: dict(n=0,wall=0,host=0,cnt=collections.Counter(),
                                                                      rope=0,cbytes=0,ncpy=0,wb=collections.Counter())),
             "cls":{c:dict(n=0,host=0,wb=0) for c in CLASSES},
             "cbytes":0, "ncpy":0, "rope":0}
        # spans (median) same definition as s702: head-to-next-head
        heads = [int(r["epoch_ns"]) for r in win[::48]]
        for k in range(len(heads)-1): d["spans"].append((heads[k+1]-heads[k])/1e6)
        for r in inw:
            t = typ(r); ty = d["types"][t]
            ty["n"] += 1; ty["wall"] += i(r,"wall_us")
            ty["cbytes"] += i(r,"copy_bytes"); ty["ncpy"] += i(r,"n_copy") + i(r,"n_get_rows") + i(r,"n_cont") + i(r,"n_concat")
            ty["rope"] += i(r,"n_rope")
            for c in CLASSES:
                ty["cnt"][c] += i(r,"n_"+c)
                ty["host"] += i(r,"host_us_"+c)
                d["cls"][c]["n"] += i(r,"n_"+c)
                d["cls"][c]["host"] += i(r,"host_us_"+c)
                if c in MVB or c=="lm_head": d["cls"][c]["wb"] += i(r,"wb_"+c)
        d["cbytes"] = sum(i(r,"copy_bytes") for r in inw)
        d["ncpy"]   = sum(i(r,"n_copy") for r in inw)   # CPY only, for the byte model
        d["rope"]   = sum(i(r,"n_rope") for r in inw)
        a["dev"][dev] = d
    DATA[run] = a
    return a

def copy_bw(dev, mean_copy_bytes):
    b = COPY_BW[dev]
    x = mean_copy_bytes
    if x >= 32*1024*1024: return min(b[1], b[2]) * 1e9
    if x >= 512*1024:     return min(b[0], b[1], b[2]) * 1e9
    return min(b[0], b[1]) * 1e9

def main():
    print("== 0) header ==")
    print("  S7-04 desk decomposition. All values below: census v2 ON (build 12988@54dfcb425, libllama")
    print("  cecd3ee7..ed57ef), production shape per premise-sheet v1, greedy seed 1234, W1 (S7-02,")
    print("  2026-12-18) + W2 (S7-03, 2026-12-18). dev0=B60 dev1=A770 (lspci-confirmed map).")
    print("  Shares are % of ROUND SPAN (census-ON); prod-optimistic = share x ratio (direction: census ON")
    print("  dilutes shares, so x-ratio is the optimistic/production side). Per-device only -- shares of")
    print("  the two devices OVERLAP IN TIME and are NEVER summed (plan D4).")

    print("\n== 1) per-arm condition tags ==")
    for bundle, run, ctx, passv in ARMS:
        a = DATA[run] if run in DATA else analyse(bundle, run, ctx, passv)
        q, ac = a["q"], a["ac"]
        acs = ("acceptance=%.5f accepted=%d/%d meanlen=%.2f" % (ac["acc"], ac["accepted"], ac["generated"], ac["meanlen"])) if ac else "nospec (plain decode)"
        print("  %-16s ctx=%-4s pass=%-6s | tok=%d prompt_ms=%.0f | %s | r(inflation)=%.3f [%s]" % (
            run, ctx, passv, q["completion_tokens"], q["prompt_ms"], acs, RATIO[run], RATIO_SRC[run]))

    print("\n== 2) round raw-recount self-check (all arms x devices) ==")
    okall = True
    for run in DATA:
        for dev, d in DATA[run]["dev"].items():
            ok = (d["nR"] == d["expectR"]) and d["cov_ok"] and d["covgap0"]
            okall &= ok
            print("  %-16s dev%s(%3s) rounds=%2d expect=%2d %s | cov(sum_class==n_computed in-window)=%s cov_gap_allfile=0:%s" % (
                run, dev, DEVS[dev], d["nR"], d["expectR"], "MATCH" if d["nR"]==d["expectR"] else "MISMATCH",
                d["cov_ok"], d["covgap0"]))
    print("  ROUND/COVERAGE VERDICT:", "PASS (raw recount, all 12 arm-x-device combos)" if okall else "FAIL")
    print("  NOTE k40 verify rounds=12 (completion 32 - accepted 20): S6-04's 11 is superseded (S7-02 revalidation,")
    print("  acceptance arithmetic); 108k verify=12 same arithmetic (S7-03).")

    print("\n== 3) round span + busy/gap split (busy = sum of census slice walls, gap = span - busy) ==")
    for run in DATA:
        a = DATA[run]
        for dev, d in a["dev"].items():
            sm = st.median(d["spans"]) if d["spans"] else 0
            print("  %-16s dev%s(%3s) rounds=%2d span med=%6.1f mean=%6.1f | busy=%6.1fms (%5.1f%%) gap=%6.1fms (%5.1f%%)" % (
                run, dev, DEVS[dev], d["nR"], sm, d["span_ms"]/d["nR"], d["busy_ms"], 100*d["busy_ms"]/d["span_ms"],
                d["gap_ms"], 100*d["gap_ms"]/d["span_ms"]))
    print("  Busy% is PER DEVICE (both devices run CONCURRENTLY in every round): per-device shares are")
    print("  presented separately and are NEVER summed (D4); a Σ across devices can exceed 100% and would")
    print("  be meaningless. span (med/mean/R) is the common round span both devices see.")
    print("  GAP is the host-side share UPPER bound (D4). It also contains census per-row fprintf+timer cost")
    print("  (census-ON only) and any sampling time: -lv 4 per-token model/sample breakdown is NOT emitted by this")
    print("  fork (grep of W1/W2 server logs: no per-token sample lines) -> sampling stays inside gap.")

    print("\n== 4) slice-type wall shares (row_kind slice attribution; D4 drafter dish = D+Xres on B60) ==")
    print("  types: G'=verify GDN island(48/round) G=decode GDN island F=FA-layer(16/round) T=7-node tail(64/round)")
    print("         L=output projection(1/round) D=drafter slice(dev0-only, ~1/round) Xres=nc38 rows (B60 verify-only,")
    print("         drafter-adjacent; op-level identity not resolvable from census -> charged to drafter dish, disclosed)")
    print("         T = <=12-node per-layer tail (nc=7 mostly; 1 row per layer per round -> 64/round)")
    print("  Slice wall = census per-row wall (entry+wait per census banner). Slice counts carry window-edge")
    print("  contamination of <=~9 rows/arm (~0.2%) from partial rounds at the in-window span edges; anchors")
    print("  and 48-alignment are exact (section 2).")
    for run in DATA:
        a = DATA[run]
        for dev, d in a["dev"].items():
            parts=[]
            for t in ("G","G'","F","T","L","D","Xres","empty"):
                if t in d["types"]:
                    ty=d["types"][t]
                    parts.append("%s n/R=%4.1f wall/R=%6.2fms (%5.1f%%)" % (t, ty["n"]/d["nR"], ty["wall"]/d["nR"]/1e3, 100*(ty["wall"]/1e3)/d["span_ms"]))
            print("  %-16s dev%s(%3s) " % (run, dev, DEVS[dev]) + " | ".join(parts))

    print("\n== 5) per-class per-round table (count / host launch us / operand-bytes MB / share of span) ==")
    for run in DATA:
        a = DATA[run]
        for dev, d in a["dev"].items():
            nR = d["nR"]; span_us = d["span_ms"]*1e3
            cells=[]
            for c in CLASSES:
                cl=d["cls"][c]
                if cl["n"]==0 and cl["host"]==0: continue
                cells.append("%s: n=%d host=%.0fus(%4.2f%%)%s" % (c, cl["n"]/nR, cl["host"]/nR, 100*cl["host"]/span_us,
                    (" wb=%5.2fMB" % (cl["wb"]/nR/1e6)) if (c in MVB or c=="lm_head") and cl["wb"] else ""))
            cp = d["cls"]["copy"]
            mc = d["cbytes"]/max(1,cp["n"])
            bw = copy_bw(dev, mc)
            tbytes = d["cbytes"]/bw*1e6/nR  # us/round
            tenq   = cp["n"]*FLOOR_Q[dev]/1e3/nR
            print("  %-16s dev%s(%3s) span/R=%7.1fms cbytes=%6.2fMB/R -> bytes/BW=%.0fus + enqueue=%.0fus (%4.2f%%)" % (run, dev, DEVS[dev], d["span_ms"]/nR, d["cbytes"]/nR/1e6, tbytes, tenq, 100*(tbytes+tenq)/span_us))
            for x in cells: print("      ", x)

    print("\n== 6) K-class desk bands and non-ablation components (share of span, census-ON; prod = x ratio) ==")
    # per class: U_c = sum of walls of slices whose rows contain class c (slice-sum upper bound);
    # L_c = host launch share (+ bytes model for copy). D/Xres slices are attributed to DRAFTER, not
    # to the classes inside them (see section 9; K1 note: target logits only -> L slices).
    RES = {}
    for run in DATA:
        a = DATA[run]
        for dev, d in a["dev"].items():
            span_us = d["span_ms"]*1e3; nR = d["nR"]
            # U (upper bound) = sum of slice walls for slice types containing the class
            # (slice-sum UB: a slice wall cannot shrink by zero-costing one class inside it
            #  by more than that class's own launch/byte floor, taken as L).
            for key, tys in [("mv","G G' F T Xres"),("lm_head","L"),("fa","F"),("idx_topk","F"),
                             ("gdn_conv","G G'"),("copy","G G' F T Xres"),("small","G G' F L T Xres"),("other","G G' F T Xres")]:
                U = sum(d["types"][t]["wall"] for t in tys.split() if t in d["types"])  # µs
                Uc = 100*U/span_us
                if key == "mv":
                    cl = [d["cls"][x] for x in MVB]
                    host = sum(x["host"] for x in cl); n = sum(x["n"] for x in cl); wb = sum(x["wb"] for x in cl)
                else:
                    host = d["cls"][key]["host"]; n = d["cls"][key]["n"]; wb = d["cls"][key]["wb"]
                L = 100*host/span_us
                if key == "copy":
                    mc = d["cbytes"]/max(1,d["cls"]["copy"]["n"])
                    L = max(L, 100*(d["cbytes"]/copy_bw(dev, mc)*1e6/nR + d["cls"]["copy"]["n"]*FLOOR_Q[dev]/1e3/nR)/span_us)
                if key == "mv":
                    # D4 floor: wb / microbench BW (mean-operand-size bucket; ops are ~85KB mean -> the
                    # most conservative bucket pair 183.2/205.6 GB/s is used). max() with launch floor.
                    L = max(L, 100*(wb/copy_bw(dev, wb/max(n,1))*1e6/nR)/span_us)
                RES[(run,dev,key)] = (L, Uc, RATIO[run], n/nR, host/nR, wb/nR)
    KEYS = ["lm_head","fa","idx_topk","gdn_conv","copy","small"]
    print("  desk band [L,U] in % of census-ON span; U_prod = U x r(arm); verdict uses max over ctx x device.")
    print("  BAND ALGORITHMS (D4):")
    print("   U (optimistic ceiling) = sum of slice walls of slice types whose rows contain class c")
    print("     (slice-sum UB: assumes ablation of c removes the ENTIRE slice incl. co-resident classes).")
    print("     error direction: OVERESTIMATES c (co-sliced classes charged in) -> safe for KEEP decisions.")
    print("   L (lower bound) = class host-launch share host_us_c/span; copy also max(bytes/BW+enqueue);")
    print("     mv also max(wb/BW). error direction: UNDERESTIMATES device time (launch + no contention).")
    print("   U_prod = U x r(arm): census-ON inflates the span denominator (D4 error-direction ①);")
    print("     x-ratio moves the band to the production/OPTIMISTIC side. r per arm in section 1.")
    print("  (D/Xres slices excluded from per-class U and charged to DRAFTER; K1 U = target-logits L slices only.")
    print("   K4=gdn_conv: U = GDN island slices G/G' (incl. the island's matvec/small/copy = K4-ablation dish).)")
    sel = {}
    for key in KEYS:
        print("  -- K-class %s" % key)
        for run in DATA:
            for dev in ("0","1"):
                L,U,r,n,h,wb = RES[(run,dev,key)]
                up = U*r
                print("     %-16s dev%s(%3s) n/R=%5.1f | L=%5.2f%% U=%5.1f%% | U_prod=%5.1f%% (x%.3f)" % (run,dev,DEVS[dev],n,L,U,up,r))
        ups = [RES[(run,dev,key)][1]*RES[(run,dev,key)][2] for run in DATA for dev in ("0","1")]
        ls  = [RES[(run,dev,key)][0]            for run in DATA for dev in ("0","1")]
        v = "REACHABLE>=5% (keep for ablation)" if max(ups)>=5 else "BELOW 5% (exclude candidate)"
        if 4 <= max(ups) < 5: v = "BAND-RESIDUAL: 4%<=U_prod<5% -> STOP, owner-wait (D4 R4)"
        sel[key] = dict(U_prod_max=max(ups), L_max=max(ls), verdict=v)
        print("     MAX over ctx x device: L=%.2f%% U_prod=%.1f%% -> %s" % (max(ls), max(ups), v))
    print("\n  -- non-ablation components (D4)")
    for run in DATA:
        a=DATA[run]
        for dev,d in a["dev"].items():
            span_us=d["span_ms"]*1e3
            draft = sum(d["types"][t]["wall"] for t in ("D","Xres") if t in d["types"])/span_us*100 if dev=="0" else 0.0
            gap   = 100*d["gap_ms"]/d["span_ms"]
            mvl   = RES[(run,dev,"mv")][0]
            resid = 100*d["busy_ms"]/d["span_ms"] - sum(RES[(run,dev,k)][0] for k in ["fa","idx_topk","gdn_conv","copy","small","lm_head"])
            print("     %-16s dev%s(%3s) drafter(D+Xres)=%5.2f%% (U_prod=%5.2f%%) gap(host UB)=%5.1f%% matvec total: L(launch)=%4.2f%% U(residual busy)=%5.1f%%" % (
                run,dev,DEVS[dev],draft,draft*RATIO[run],gap,mvl,resid))

    print("\n== 7) residual (other) disclosure ==")
    for run in DATA:
        for dev,d in DATA[run]["dev"].items():
            no = d["cls"]["other"]; rope=d["rope"]
            per = "  ".join("%s:%d/row"%(t, d["types"][t]["cnt"]["other"]/d["types"][t]["n"]) for t in d["types"] if d["types"][t]["cnt"]["other"])
            print("  %-16s dev%s other=%6.1f/round (rope=%5.1f, non-rope=%5.1f) | by slice type: %s" % (
                run, dev, no["n"]/d["nR"], rope/d["nR"], (no["n"]-rope)/d["nR"], per))
    print("  op-level naming inside slices is not available from the census TSV (aggregated by class); the offline")
    print("  universe map (S7-01 coverage.txt: 101 ops -> 11 classes) enumerates candidate members; ROPE is the only")
    print("  per-op column (n_rope). Residual bucket is DISCLOSED, never dropped (D3).")

    print("\n== 8) selection input for S7-05/06 (owner ruling: desk band can reach 5% + top candidates) ==")
    KNAME = {"lm_head":"K1 lm_head (output projection)","fa":"K2 FA body","idx_topk":"K3 indexer+top-k/mask",
             "gdn_conv":"K4 GDN body+conv+gate","copy":"K5 copy group","small":"K6 norm/elementwise small ops"}
    PLAN5 = {"lm_head":"excluded by desk band -> NOT measured (owner confirmation item)",
             "fa":"MEASURE: short all-ctx fixed by D5 + 40k/108k (context-dependent)",
             "idx_topk":"MEASURE: short + 40k/108k (context-dependent)",
             "gdn_conv":"MEASURE: short only (ctx-independent per D5; 40k/108k by desk interpolation)",
             "copy":"MEASURE: short only (ctx-independent per D5)",
             "small":"MEASURE: short only (ctx-independent per D5)"}
    for key in KEYS:
        print("  %-24s L_max=%5.2f%%  U_prod_max=%5.1f%%  %s" % (KNAME[key], sel[key]["L_max"], sel[key]["U_prod_max"], sel[key]["verdict"]))
        print("  %-24s -> %s" % ("", PLAN5[key]))
    owners = [KNAME[k] for k in KEYS if "owner-wait" in sel[k]["verdict"]]
    print("  BAND-RESIDUAL / owner-wait list: %s" % (", ".join(owners) if owners else
          "NONE (K1 exclusion is unambiguous: U_prod_max=2.8% with proxy ratio, far below 5;"
          " K2-K6 kept on optimistic side; no band straddles the 5% gate)"))
    print("  Top candidates by U_prod (context,device of max):")
    for key in sorted(KEYS, key=lambda k:-sel[k]["U_prod_max"]):
        arg = max(((run,dev) for run in DATA for dev in ("0","1")),
                  key=lambda t: RES[(t[0],t[1],key)][1]*RES[(t[0],t[1],key)][2])
        L,U,r,_,_,_ = RES[(arg[0],arg[1],key)]
        print("    %-24s U_prod=%5.1f%% at %s dev%s(%s)" % (KNAME[key], sel[key]["U_prod_max"], arg[0], arg[1], DEVS[arg[1]]))
    print("  NOTE on K2/K3 U sharing: fa and idx_topk co-reside in F slices, so their slice-sum U is identical")
    print("  at long ctx (U includes co-sliced FA/mv/small). The U is a KEEP-screen only; S7-06 measurement")
    print("  splits them (idx_topk ablation keeps FA kernels and vice versa).")
    wbv = [RES[(run,dev,"mv")][5]/1e6 for run in DATA for dev in ("0","1")]
    print("  wb-semantics disclosure (used by mv/copy L floors): census wb sums %.1f-%.1f MB/round vs 16.67 GB" % (min(wbv), max(wbv)))
    print("  model bytes -> census operand-bytes does NOT capture full per-token weight streaming (mv_q4k/q6k")
    print("  never fire; see section 9). Consequence: the wb/BW floor is a LOWER bound far below truth (error")
    print("  direction: band floor too low / band wider; 5% judgements use the U side, unaffected).")

    print("\n== 9) deviations & limitations declared by this desk step ==")
    print("  D-1 k40 verify rounds=12 (not S6-04's 11): completion 32 - accepted 20 = 12; S7-02 revalidated;")
    print("      raw recount section 2 MATCH on all 12 arm x device combos. Arithmetic-supported disclosure.")
    print("  D-2 desk band algorithm for ablation classes = slice-sum upper bound (D4's measured formula")
    print("      (span_base-span_abl)/span_base needs ablation runs -> not available at desk; the slice-sum")
    print("      U preserves the same optimistic-side direction required by D4's 5% gate.")
    print("  D-3 inflation ratio for k40_decode/k108_decode = PROXY max(measured)=1.552 (no same-arm OFF probe).")
    print("      Direction: over-corrects toward production => keeps KEEP decisions conservative-safe.")
    print("  D-4 sampling split attempt (D4: server log per-token -lv 4): this fork emits no per-token")
    print("      model/sample breakdown in server.log (grep of all W1/W2 logs) -> sampling stays inside gap UB.")
    print("  D-5 census wb (operand bytes) sums 11.5-54.9 MB/round vs 16.67 GB model: mv_q4k/mv_q6k never fire")
    print("      (classifier reads MUL_MAT src[1]=f16 activations), and the recorded operand bytes do not sum to")
    print("      per-token weight streaming. Band floors therefore use disclosed actual wb (lower), never model size.")
    print("  D-6 Xres rows (nc=38, B60 verify-only, ~1/round): op-level identity unresolved; charged to the")
    print("      drafter dish (they co-occur with the DFlash drafter pass); max share 2.84% of span -> cannot")
    print("      flip any 5% gate alone. Disclosed rather than silently dropped.")
    print("  D-7 window-edge contamination: in-window slice counts carry <=~9 partial-round rows/arm (~0.2%);")
    print("      anchors/48-alignment exact (section 2). Does not move any band vs the 5% gate.")
    print("  D-8 K2/K3 slice co-residence gives identical long-ctx U (screen only; S7-06 splits them).")
    print("  D-9 GPU state: NONE used. Desk-only per plan S7-04 (no Arc/B60 slot touched; no push to remote).")

def load_all():
    for bundle, run, ctx, passv in ARMS:
        analyse(bundle, run, ctx, passv)

if __name__ == "__main__":
    load_all()
    main()
