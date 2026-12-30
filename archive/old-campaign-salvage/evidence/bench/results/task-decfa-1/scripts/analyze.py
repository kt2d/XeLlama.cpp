#!/usr/bin/env python3
# TASK-B-DECFA-1 — evidence face extractor. Runs OFF the GPU host (workspace)
# over copied window evidence. Emits machine faces; adjudication is done in
# the report from these faces only.
# usage: analyze.py <evidence-dir> <window-prefix...>
import sys, re, glob, os, json, statistics as st

def parse_fadisp(path):
    """[FA-DISP] #seq KNAME D=d n_kv=n delta=x V_ne1=v -> list of dicts."""
    out = []
    try:
        txt = open(path, errors="replace").read()
    except FileNotFoundError:
        return out
    for m in re.finditer(r"\[FA-DISP\] #(\d+) (\w+) D=(-?\d+) n_kv=(-?\d+) delta=(-?\d+) V_ne1=(-?\d+)", txt):
        out.append(dict(seq=int(m[1]), k=m[2], D=int(m[3]), nkv=int(m[4]),
                        delta=int(m[5]), vne1=int(m[6])))
    return out

def step_walls(path, skip):
    """b005_decode timeline STEP rows -> list of (step, wall_ms) wall=t3-t0 (ns/1e6)."""
    out = []
    try:
        for line in open(path, errors="replace"):
            f = line.split()
            if len(f) >= 7 and f[0] == "STEP" and int(f[1]) >= skip:
                t0, t3 = int(f[2]), int(f[5])
                out.append((int(f[1]), (t3 - t0) / 1e6))
    except FileNotFoundError:
        pass
    return out

SKIP_MAP = (("aboff", 16), ("abon", 16))  # warmup counts per leg face

def med(xs):
    return st.median(xs) if xs else float("nan")

def fadisp_summary(rows, label):
    if not rows:
        print(f"  {label}: NO FA-DISP ROWS")
        return {}
    ks = sorted(set(r["k"] for r in rows))
    decode = [r for r in rows if r["k"] in ("VEC", "TILE", "DPAS") and r["nkv"] > 100]
    print(f"  {label}: n={len(rows)} kernels={ks}")
    # per-kernel n_kv ranges (whole leg: prefill classes included in counts only)
    for k in ks:
        nks = [r["nkv"] for r in rows if r["k"] == k]
        print(f"    {k}: n={len(nks)} nkv_min={min(nks)} nkv_max={max(nks)}")
    # decode-region analysis: last contiguous block of decode-class rows
    if decode:
        nkvmin = min(r["nkv"] for r in decode)
        decd = [r for r in decode if r["nkv"] >= nkvmin]  # all decode rows
        print(f"    decode-class rows: {len(decd)}, D set={sorted(set(r['D'] for r in decd))}, "
              f"V_ne1 set(first16)={[r['vne1'] for r in decd[:16]]}")
        # Step boundaries are invisible in the trace at constant padded n_kv
        # (the natural experiment is structurally absent — S-1 finding); the
        # identity face needs counts/ratios only (delta comes from timelines).
        alt = sum(1 for a, b in zip(decd, decd[1:]) if a["k"] != b["k"])
        kt = {}
        for r in decd:
            kt[r["k"]] = kt.get(r["k"], 0) + 1
        print(f"    decode counts={kt} alternations={alt}/{len(decd)-1} "
              f"delta_markers={sum(1 for r in decd if r['delta'] not in (0,))}")
        # n_kv face at step boundaries (row-8 / 256 divisibility [U-1])
        nb = sorted(set(r["nkv"] for r in decd[:32]))
        print(f"    first-step nkv values: {nb}")
        print(f"    mod8 of nkv: {sorted(set(n%8 for n in nb))}, mod256: {sorted(set(n%256 for n in nb))}")

def main():
    ev = sys.argv[1]
    for w in sys.argv[2:]:
        print(f"== window {w} ==")
        # token SHAs
        for f in sorted(glob.glob(os.path.join(ev, f"{w}_*_tokens.txt"))):
            import hashlib
            h = hashlib.sha256(open(f, "rb").read()).hexdigest()
            print(f"  token_sha {os.path.basename(f)} {h}")
        # per-leg dispatch faces
        for lg in sorted(glob.glob(os.path.join(ev, f"{w}_*.log"))):
            if "_sampler" in lg or "_procface" in lg or lg.endswith(".timeline"):
                continue
            rows = parse_fadisp(lg)
            if rows:
                base = os.path.basename(lg)
                fadisp_summary(rows, base)
        # step wall faces
        for tl in sorted(glob.glob(os.path.join(ev, f"{w}_*.timeline"))):
            skip = next((s for tag, s in SKIP_MAP if tag in os.path.basename(tl)), 0)
            sw = step_walls(tl, skip)
            if sw:
                ws = [x for _, x in sw]
                print(f"  timeline {os.path.basename(tl)}: n={len(ws)} skip={skip} med={med(ws):.3f}ms "
                      f"p05={sorted(ws)[int(len(ws)*0.05)]:.3f} p95={sorted(ws)[int(len(ws)*0.95)]:.3f} "
                      f"min={min(ws):.3f} max={max(ws):.3f}")
        # anchor JSONs
        for jf in sorted(glob.glob(os.path.join(ev, f"{w}_anchor_*.json"))):
            try:
                rows = json.load(open(jf))
            except Exception as e:
                print(f"  anchor {os.path.basename(jf)}: UNPARSEABLE {e}"); continue
            for row in rows:
                key = f"p{row.get('n_pref')}x n{row.get('n_gen')}"
                for m in ("pp", "tg"):
                    v = row.get(m) if not isinstance(row.get(m), dict) else None
                    if v is None and isinstance(row.get(m), dict):
                        v = row[m].get("avg")
                    if v is not None:
                        print(f"  anchor {os.path.basename(jf)}: {m}={v:.3f} t/s")
        # sampler VRAM faces: M,<mono_ns>,<device>,<free_bytes>,<phys_bytes>
        for cs in sorted(glob.glob(os.path.join(ev, f"{w}_*_sampler.csv"))):
            mins, devname = {}, {}
            n = 0
            for line in open(cs, errors="replace"):
                f = line.rstrip().split(",")
                if len(f) == 3 and f[0] == "H" and f[1] == "device":
                    devname[f[2]] = "B60" if "B60" in f[2] else ("A770" if "A770" in f[2] else f[2])
                if len(f) == 5 and f[0] == "M":
                    k = devname.get(f[2], f[2])
                    mins[k] = min(mins.get(k, float("inf")), int(f[3]))
                    n += 1
            if mins:
                gi = lambda b: f"{b/2**30:.3f}"
                print(f"  sampler {os.path.basename(cs)}: M-rows={n} "
                      + " ".join(f"minfree[{k}]={gi(v)}GiB" for k, v in mins.items()))

main()
