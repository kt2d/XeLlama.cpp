#!/bin/bash
cd /mnt/nvme/.task003/decfa1
python3 - <<'PY' >> evidence/verdict_faces.txt
import statistics as st
pts=[(16384,71.601),(65536,123.977),(131072,193.979)]
c12=(pts[2][1]-pts[0][1])/(pts[2][0]-pts[0][0])
c23=(pts[2][1]-pts[1][1])/(pts[2][0]-pts[1][0])
c13=(pts[1][1]-pts[0][1])/(pts[1][0]-pts[0][0])
c=(c12+c23+c13)/3
floor=pts[0][1]-c*16384
print(f"slope c e-3 ms/tok: c16_131={c12*1e3:.4f} c65_131={c23*1e3:.4f} c16_65={c13*1e3:.4f} mean_c={c*1e3:.4f}")
print(f"floor a={floor:.3f} ms (48_ B.3 says ~55 ms)")
fp=c*131072/pts[2][1]
print(f"f_P={fp:.4f} (proportional-term share of 131K step; FA-class upper face)")
delta=1-250.697/193.979
print(f"O_gate_value={fp*delta:.4f} (negative => below 0.05 => RECORDED-NOT-GO)")
PY
tail -5 evidence/verdict_faces.txt
cp evidence/verdict_faces.txt evidence/analyze_face.txt /dev/null
echo HOST_FILES_OK
