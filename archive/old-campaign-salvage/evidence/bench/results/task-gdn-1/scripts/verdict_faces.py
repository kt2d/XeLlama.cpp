#!/usr/bin/env python3
"""TASK-B-GDN-1 — §6 verdict-face computation (host, no GPU; re-computable).

usage: verdict_faces.py <E> <W>                 # single-window faces
       verdict_faces.py <E> --pair <W1> <W2>    # final adjudication (median of
                                                # per-window gate quantities,
                                                # §6.3 cross-window rule)

Inputs: leg CSVs written by gdn_micro (H face row + R rep rows), per §6.1:
  T_gdn   = median R-row ns of {W}_{d}-gdn-{T}_micro.csv
  BW_meas = bw_copy ladder {W}_{d}-bw_{F}_micro.csv medians; BW(F) = bytes_touched
            / median (region rounding replicated EXACTLY as in gdn_micro.cpp:
            W=(w*F+1023)&~1023, R=((1-w)*F+1023)&~1023); log-space linear
            interpolation between the two frozen ladder sizes bracketing B(s);
            both bracket values reported; NO extrapolation.
  FLOPS   = 2*N^3 / median of {W}_{d}-fl_micro.csv (N=1024 frozen).
B(s)/F(s) formulas are the frozen gdn1-shapes-v1 arithmetic (recomputed here
from the frozen constants; Code Review §5.4e checks them against the shapes).
Never adjudicates from anything but these measured faces (§6.4)."""
import glob
import math
import os
import statistics
import sys

SV, H, HK = 128, 48, 16
K1 = 6_291_456            # state R+W bytes at S=1 (2*H*SV*SV*4)
LIN = 65_920              # per-token bytes (q,k,v,g,beta,dst)
FPT = 4_761_600           # F per (T*S): H*(6*SV^2 + 7*SV)
T_UBATCH = 5.383          # s, recorded pp131K 380.448 t/s anchor (2048/380.448)
SHAPES = [1, 32, 128, 512, 2048]
LADDER = [4_000_000, 8_000_000, 16_000_000, 32_000_000, 64_000_000, 128_000_000, 256_000_000]
MIX = 0.40
DEV = {"d0": "B60", "d1": "A770"}

def B(T, S=1): return T * S * LIN + S * K1
def F(T, S=1): return T * S * FPT

def rows(path):
    out = []
    with open(path) as f:
        for l in f:
            if l.startswith("R,"):
                out.append(float(l.split(",")[2]))
    return out

def bw_rounded(Fb):
    Wt = (int(MIX * Fb) + 1023) & ~1023
    Rt = (int((1.0 - MIX) * Fb) + 1023) & ~1023
    return Rt + Wt

def window_faces(E, W):
    """returns dict dev -> {gdn: T->med_ns, bw: [(F,bws)], flop_flops}"""
    r = {}
    for p in DEV:
        gdn = {}
        for T in SHAPES:
            fp = f"{E}/{W}_{p}-gdn-{T}_micro.csv"
            if os.path.exists(fp):
                gdn[T] = statistics.median(rows(fp))
        pts = []
        for Fs in LADDER:
            hits = glob.glob(f"{E}/{W}_{p}-bw_{Fs}_micro.csv")
            if hits:
                v = statistics.median(rows(hits[0]))
                pts.append((float(bw_rounded(Fs)), bw_rounded(Fs) / (v * 1e-9)))
        fp = f"{E}/{W}_{p}-fl_micro.csv"
        flop = None
        if os.path.exists(fp):
            flop = 2.0 * 1024 ** 3 / (statistics.median(rows(fp)) * 1e-9)
        r[p] = dict(gdn=gdn, bw=pts, flop=flop)
    return r

def bw_at(pts, btarget):
    pts = sorted(pts)
    for i in range(len(pts) - 1):
        (f0, y0), (f1, y1) = pts[i], pts[i + 1]
        if f0 <= btarget <= f1:
            t = (math.log(btarget) - math.log(f0)) / (math.log(f1) - math.log(f0))
            return math.exp(math.log(y0) + t * (math.log(y1) - math.log(y0))), (f0, y0), (f1, y1)
    return None, None, None  # unbracketed -> refuse (never extrapolate)

def spread_frac(E, W, p, T=2048):
    v = sorted(rows(f"{E}/{W}_{p}-gdn-{T}_micro.csv"))
    m = statistics.median(v)
    p05 = v[max(0, int(round(0.05 * (len(v) - 1))))]
    p95 = v[min(len(v) - 1, int(round(0.95 * (len(v) - 1))))]
    return (p95 - p05) / m if m else float("inf")

def faces_table(E, W, out):
    wf = window_faces(E, W)
    out.append(f"\n== window {W} faces (measured grade only) ==")
    hs = {}
    for p, dn in DEV.items():
        d = wf[p]
        out.append(f"-- device {dn} ({p}): bw_pts={[int(a) for a,_ in d['bw']]} flop_rate={('%.3e' % d['flop']) if d['flop'] else 'MISSING'}")
        for T in SHAPES:
            if T not in d["gdn"] or not d["flop"]:
                out.append(f"   T={T}: INCOMPLETE (leg missing) — unadjudicable inputs (§8-2)")
                continue
            bws, b0, b1 = bw_at(d["bw"], B(T))
            if bws is None:
                out.append(f"   T={T}: BW_UNBRACKETED — refuse (never extrapolate, §6.1)")
                continue
            tf = max(B(T) / bws, F(T) / d["flop"])
            h = d["gdn"][T] * 1e-9 / tf
            hs[(p, T)] = (h, "memory" if B(T) / bws >= F(T) / d["flop"] else "compute")
            out.append(f"   T={T}: T_gdn={d['gdn'][T]/1e6:.3f}ms B={B(T)} BW={bws/1e9:.1f}GB/s "
                       f"[brackets {int(b0[0])},{int(b1[0])}] F={F(T)} floor={tf*1e3:.3f}ms "
                       f"dom={hs[(p,T)][1]} H={h:.3f}")
        # s* H*
    for p, dn in DEV.items():
        if (p, 2048) in hs:
            out.append(f"   H*({dn}) = {hs[(p,2048)][0]:.4f} (floor dom: {hs[(p,2048)][1]})")
    return wf, hs

def final(E, W1, W2, out):
    out.append("\n== FINAL adjudication (medians of per-window gate quantities, §6.3) ==")
    Hw = {}
    for W in (W1, W2):
        wf, hs = faces_table(E, W, out)
        for p, _ in DEV.items():
            if (p, 2048) in hs:
                Hw.setdefault(p, {})[W] = hs[(p, 2048)][0]
    # §6.3 cross-window rule (pre-declared): sign disagreement around a band edge
    # + |delta| > 2 x max within-window p05-p95 spread => GRAY by rule.
    gray_rule = []
    for p in DEV:
        if len(Hw.get(p, {})) != 2:
            continue
        a, b = Hw[p][W1], Hw[p][W2]
        sp = max(spread_frac(E, W1, p), spread_frac(E, W2, p))
        for edge in (2.0, 1.5):
            if (a - edge) * (b - edge) < 0 and abs(a - b) > 2 * sp * edge:
                gray_rule.append((DEV[p], edge, a, b, sp))
    hmed = {p: statistics.median(list(v.values())) for p, v in Hw.items() if len(v) == 2}
    out.append(f"per-window H*: { {DEV[p]: {W: round(v,4) for W,v in d.items()} for p,d in Hw.items()} }")
    out.append(f"median H*:     { {DEV[p]: round(v,4) for p,v in hmed.items()} }")
    if len(hmed) != 2:
        verdict = "UNADJUDICABLE — d* faces incomplete (§6.4 STOP-and-ask, never estimate-fallback)"
    elif gray_rule:
        verdict = "GRAY (cross-window rule: %s)" % gray_rule
    elif all(v >= 2.0 for v in hmed.values()):
        verdict = "GO (H* >= 2.0 on EACH d*; §6.3 — makes GDN-2 draft-ELIGIBLE only, itself a later owner act)"
    elif any(v < 1.5 for v in hmed.values()):
        verdict = "RECORDED-NOT-GO (NO-GO-first rule; closes candidate 2 with attribution data; ends one hypothesis, not the campaign)"
    else:
        verdict = "GRAY (1.5 <= min H* < 2.0 on some d*; STOP; owner act required to close or redefine)"
    out.append(f"VERDICT: {verdict}")
    # mandatory companion (§6.5 + NIT-1 reading): per-device + placement-weighted
    out.append("-- share_ctx (ESTIMATE-GRADE context; never a gate input) --")
    ws = []
    for p, dn in DEV.items():
        f1 = f"{E}/{W1}_{p}-gdn-2048_micro.csv"
        f2 = f"{E}/{W2}_{p}-gdn-2048_micro.csv"
        if os.path.exists(f1) and os.path.exists(f2):
            t = statistics.median([statistics.median(rows(f1)), statistics.median(rows(f2))]) * 1e-9
            s = 48 * t / T_UBATCH
            ws.append((p, s))
            out.append(f"   share_ctx({dn}) = 48 x {t*1e3:.2f}ms / {T_UBATCH}s = {s:.4f}")
    if len(ws) == 2:
        wsum = (7 * dict(ws)["d0"] + 3 * dict(ws)["d1"]) / 10
        flag = "ATTENTION-FLAG(<0.15): headroom may exist while mattering little end-to-end" if wsum < 0.15 else "flag not raised"
        out.append(f"   share_ctx_weighted (7:3 placement) = {wsum:.4f} — {flag}")
    return verdict

if __name__ == "__main__":
    E = sys.argv[1]
    out = []
    if "--pair" in sys.argv:
        i = sys.argv.index("--pair")
        v = final(E, sys.argv[i + 1], sys.argv[i + 2], out)
        with open(f"{E}/verdict_faces.txt", "w") as f:
            f.write("TASK-B-GDN-1 verdict faces (computed by scripts/verdict_faces.py; re-computable)\n")
            f.write("\n".join(out) + "\n")
        print("\n".join(out))
    else:
        W = sys.argv[2]
        faces_table(E, W, out)
        print("\n".join(out))
