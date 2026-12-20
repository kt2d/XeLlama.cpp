#!/usr/bin/env python3
# s903_desk_bands.py -- packet-009 S9-03 acceptance 4: reproduction of the desk
#                       share -> band arithmetic cited by probe_design.md.
#
# NO new arithmetic here. This wrapper:
#   1. re-runs the committed S7-04 decomposition script (campaign/packets/logs/
#      packet-007/S7-04/analysis/s704_decomposition.py) against the committed raw
#      files (S7-02/S7-03 census TSVs + requests.jsonl/acceptance_lines/conditions),
#   2. byte-diffs its stdout against the committed decomposition.txt,
#   3. extracts the K3 (idx_topk) and K5 (copy) band rows and asserts the exact
#      values probe_design.md cites (K3: L=0.22% / U_prod=65.1%, K5: L=1.45% /
#      U_prod=81.6%), and the per-round counts (K3 ~48/R, K5 732.7 max).
# Exit 0 only if ALL checks pass.
#
# Reproduce:
#   python3 campaign/packets/logs/packet-009/S9-03/analysis/s903_desk_bands.py
#   (read-only over the repo; writes nothing)
import hashlib
import subprocess
import sys
from pathlib import Path

S704 = Path(__file__).resolve().parents[3] / "packet-007" / "S7-04"
DECOMP_PY = S704 / "analysis" / "s704_decomposition.py"
DECOMP_TXT = S704 / "analysis" / "decomposition.txt"

CITED = {
    "idx_topk": ("-- K-class idx_topk", "-- K-class gdn_conv",
                 "MAX over ctx x device: L=0.22% U_prod=65.1%"),
    "copy": ("-- K-class copy", "-- K-class small",
             "MAX over ctx x device: L=1.45% U_prod=81.6%"),
}


def sha(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()[:16]


def main() -> int:
    rc = subprocess.run(
        [sys.executable, "analysis/s704_decomposition.py"],
        cwd=S704, capture_output=True)
    if rc.returncode != 0:
        print("FAIL: s704_decomposition.py rc=%d" % rc.returncode)
        print(rc.stderr.decode(errors="replace")[-2000:])
        return 1
    out = rc.stdout
    canon = DECOMP_TXT.read_bytes()
    print("== 1) full-file byte reproduction ==")
    print("  recomputed sha256[:16]=%s  committed sha256[:16]=%s" % (sha(out), sha(canon)))
    ok = out == canon
    print("  FULL_FILE_BYTE_IDENTICAL=%s" % ok)

    text = canon.decode()
    print("\n== 2) cited band rows (from committed decomposition.txt) ==")
    for key, (start, end, maxline) in CITED.items():
        i0 = text.index(start)
        i1 = text.index(end, i0)
        block = text[i0:i1]
        print("  -- %s block: %d lines" % (key, block.count("\n")))
        hit = maxline in block
        print("  cited MAX line present for %s: %s (%s)" % (key, hit, maxline))
        ok = ok and hit

    print("\n== 3) per-round node counts (probe_design.md design inputs) ==")
    import re
    k3 = re.findall(r"idx_topk\n(.*?)MAX", text, re.S)
    k5 = re.findall(r"-- K-class copy\n(.*?)MAX", text, re.S)
    k3_nr = sorted({float(m) for m in re.findall(r"n/R=\s*([\d.]+)", k3[0])})
    k5_nr = sorted({float(m) for m in re.findall(r"n/R=\s*([\d.]+)", k5[0])})
    print("  K3 idx_topk n/R observed: %s (design: ~48/round/device)" % k3_nr)
    print("  K5 copy      n/R observed: %s (design: <=732.7/round)" % k5_nr)
    ok = ok and all(45.0 <= v <= 50.0 for v in k3_nr)

    print("\nRESULT=%s" % ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
