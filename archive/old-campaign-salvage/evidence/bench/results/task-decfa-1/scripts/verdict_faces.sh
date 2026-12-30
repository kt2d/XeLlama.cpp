#!/bin/bash
cd /mnt/nvme/.task003/decfa1
python3 tools/py/analyze.py evidence s1-smoke-decfa1-20261214 w1-decfa1-attr-20261214 > evidence/analyze_face.txt 2>&1
python3 - <<'PY' > evidence/verdict_faces.txt
import json, statistics as st
E="evidence/"
def samples(f):
    rows=json.load(open(E+f)); out=[]
    for r in rows:
        for s in r.get("samples_ts") or []:
            out.append(s)
    return out
tg = samples("w1-decfa1-attr-20261214_anchor_head_tg131.json") + samples("w1-decfa1-attr-20261214_anchor_tail_tg131.json")
D131 = st.median([1/x for x in tg])
print(f"tg_samples={tg}")
print(f"D_131={D131*1000:.3f} ms (median of reciprocals of same-window tg131 -r2 samples)")
w_off, w_on = 193.979, 250.697   # medians (ms) from analyze_face.txt
delta_a770 = 1 - w_on/w_off
print(f"w_off_med={w_off} w_on_med={w_on} delta_measured={delta_a770:.4f}")
print(f"O_A770_direct={(w_off-w_on)/w_off:.4f} (A/B step-delta share of step time)")
print(f"O_B60=0.0 (structural no-op, 25_ 2.3 [F])")
# slope
pts=[(16384,71.601),(65536,123.977),(131072,193.979)]
c12=(pts[2][1]-pts[0][1])/(pts[2][0]-pts[0][0]); c23=(pts[2][1]-pts[1][1])/(pts[2][0]-pts[1][0]); c13=(pts[1][1]-pts[0][1])/(pts[1][0]-pts[0][0])
c=sum(c12,c and [c12,c23,c13])/3
floor=pts[0][1]-c*16384
print(f"slope c per-token per device-ms: c16_131={c12*1e3:.4f}e-3 c65_131={c23*1e3:.4f}e-3 c16_65={c13*1e3:.4f}e-3 mean_c={c*1e3:.4f}e-3")
print(f"floor a={floor:.3f} ms (48_ B.3 says ~55 ms)")
fp=c*131072/pts[2][1]
print(f"f_P={fp:.4f} (proportional-term share of 131K step; FA-class upper face)")
print(f"O_gate_value={fp*delta_a770:.4f} (negative => < 0.05 band => RECORDED-NOT-GO)")
PY
grep -E "D_131|delta|O_|slope|floor|f_P" evidence/verdict_faces.txt
cp evidence/verdict_faces.txt evidence/analyze_face.txt /mnt/nvme/.task003/decfa1/evidence/ 2>/dev/null; ls -la evidence/ | tail -4
