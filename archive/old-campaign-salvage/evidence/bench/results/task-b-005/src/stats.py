#!/usr/bin/env python3
# TASK-B-005 campaign analysis (post-window): anchors, H1 decomposition (O-share
# fallback face), H3 comparison (tie rule), VRAM envelopes, sampler stats.
import json, glob, os, statistics as st, sys

E = "/mnt/nvme/llama.cpp/xellama/bench/results/task-b-005"
REC_PP131, REC_TG131, REC_TG262 = 380.448, 5.162, 3.004
TIE_TG, TIE_PP = 0.17, 0.007

def med(f):
    rows = json.load(open(f))
    s = rows[0].get("samples_ts") or [rows[0]["avg_ts"]]
    return st.median(s)

def iqr(f):
    rows = json.load(open(f))
    s = sorted(rows[0].get("samples_ts") or [rows[0]["avg_ts"]])
    return st.median(s), ((s[-1] - s[0]) / 2 if len(s) > 1 else 0.0), s

print("== ANCHORS (head/tail per window; drift limits 1.0% pp / 0.5% tg; recorded comparators 380.448/5.162) ==")
for wlog in sorted(glob.glob(f"{E}/window_w[1-8]*.log")):
    w = os.path.basename(wlog)[7:-4]
    if "MISDECLARED" in w:
        continue
    hp = f"{E}/{w}_anchor_head_pp131.json"; tp = f"{E}/{w}_anchor_tail_pp131.json"
    ht = f"{E}/{w}_anchor_head_tg131.json"; tt = f"{E}/{w}_anchor_tail_tg131.json"
    if not all(os.path.exists(x) for x in (hp, tp, ht, tt)):
        print(f"{w}: anchors incomplete")
        continue
    m = {k: med(f) for k, f in (("hpp", hp), ("tpp", tp), ("htg", ht), ("ttg", tt))}
    dp = abs(m["tpp"] - m["hpp"]) / m["hpp"] * 100
    dt = abs(m["ttg"] - m["htg"]) / m["htg"] * 100
    xpp = (m["hpp"] + m["tpp"]) / 2 / REC_PP131 * 100 - 100
    xtg = (m["htg"] + m["ttg"]) / 2 / REC_TG131 * 100 - 100
    print(f"{w}: pp head={m['hpp']:.3f} tail={m['tpp']:.3f} drift={dp:.3f}% vs-rec={xpp:+.3f}% | tg head={m['htg']:.4f} tail={m['ttg']:.4f} drift={dt:.3f}% vs-rec={xtg:+.3f}%")

print("\n== H1 harness decomposition (mode-B fallback: O-share only; f inside D_s NOT measurable) ==")
for tl in sorted(glob.glob(f"{E}/w[123]-h1-*_harness.timeline")):
    w = os.path.basename(tl).split("_")[0]
    O, W, Dcpu = [], [], []
    run = ""
    for line in open(tl):
        if line.startswith("STEP"):
            p = line.split()
            s = int(p[1])
            if s < 16:
                continue  # warmup
            t0, t1, t2, t3 = map(int, p[2:6])
            c0, c1, c2 = map(int, p[6:9])
            if t3 <= t0:
                continue
            O.append(((t1 - t0) + (t3 - t2)) / (t3 - t0) * 100)
            W.append((t3 - t0) / 1e6)
            if t2 > t1:
                Dcpu.append((c2 - c1) / (t2 - t1) * 100)
        elif line.startswith("RUN"):
            run = line.strip()
    if O:
        print(f"{w}: n={len(O)} step-wall med={st.median(W):.1f}ms | O_s/W med={st.median(O):.4f}% "
              f"p75={sorted(O)[int(len(O)*0.75)]:.4f}% max={max(O):.4f}% | D_s thread-CPU-busy med={st.median(Dcpu):.2f}% | {run}")

print("\n== Sampler host/CPU + VRAM envelopes (min free GiB per device per window) ==")
for sc in sorted(glob.glob(f"{E}/w[1-8]_*_sampler.csv")):
    w = os.path.basename(sc).split("_")[0]
    lo = {}
    cpu = poll = 0
    for line in open(sc):
        p = line.split(",")
        if p[0] == "M" and len(p) >= 4:
            dev = p[2]; free = int(p[3]) / 2**30
            lo[dev] = min(lo.get(dev, 99), free)
        elif p[0] == "H" and p[1] == "cpu_frac_pct":
            cpu = float(p[2])
        elif p[0] == "H" and p[1] == "polls":
            poll = int(p[2])
    print(f"{w}: polls={poll} sampler_cpu_frac={cpu:.3f}% minfree=" +
          " ".join(f"{d.split()[-1]}:{v:.3f}GiB" for d, v in lo.items()))

print("\n== H3 faces @131K (r2 x windows => n up to 6; tie floor 0.17% tg) ==")
vals = {}
for jf in sorted(glob.glob(f"{E}/w[456]-h3-*_arm_ts*_json".replace("_json", ".json"))):
    b = os.path.basename(jf)
    w = b.split("-")[0]; ts = b.split("arm_ts")[1].split(".")[0]
    tsn = f"{ts[0]}/{ts[1]}"
    rows = json.load(open(jf))
    for x in (rows[0].get("samples_ts") or [rows[0]["avg_ts"]]):
        vals.setdefault(tsn, []).append(x)
    vals.setdefault(w, [])  # marker noop
for tsn in [k for k in vals if "/" in k]:
    v = sorted(vals[tsn])
    print(f"ts {tsn}: n={len(v)} med={st.median(v):.4f} samples={[round(x,4) for x in v]}")
keys = [k for k in ("7/3", "6/4", "5/5") if k in vals]
for i in range(len(keys)):
    for j in range(i + 1, len(keys)):
        a, b = keys[i], keys[j]
        if vals[a] and vals[b]:
            ma, mb = st.median(vals[a]), st.median(vals[b])
            dlt = (mb - ma) / ma * 100
            v = "TIE" if abs(dlt) < TIE_TG else ("WIN " + (b if dlt > 0 else a))
            print(f"pairwise {a} vs {b}: delta={dlt:+.3f}% -> {v}")

print("\n== 262K tier (r1; REFUSE=recorded outcome c) ==")
for jf in sorted(glob.glob(f"{E}/w7-*_arm_ts*.json")):
    b = os.path.basename(jf)
    try:
        m, h, s = iqr(jf)
        print(f"{b}: med={m:.4f} vs-rec-262({REC_TG262})={m/REC_TG262*100-100:+.3f}% samples={[round(x,4) for x in s]}")
    except Exception as ex:
        print(f"{b}: parse-fail {ex}")

print("\n== W8 pp arm ==")
for jf in sorted(glob.glob(f"{E}/w8-*_arm_pp131.json")):
    m, h, s = iqr(jf)
    print(f"{os.path.basename(jf)}: med={m:.3f} vs-rec({REC_PP131})={m/REC_PP131*100-100:+.3f}% samples={[round(x,3) for x in s]}")
