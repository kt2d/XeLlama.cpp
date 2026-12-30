#!/usr/bin/env python3
# RECORD #16 reporting-face extraction (read-only; informational).
import json, sys, glob, os, statistics as st
E = "/mnt/nvme/llama.cpp/xellama/bench/results/task-b-005"
REC_PP, REC_TG, REC_TG262 = 380.448, 5.162, 3.004

def med(f):
    r = json.load(open(f))[0]
    s = r.get("samples_ts") or [r["avg_ts"]]
    return st.median(s)

for w in sorted(glob.glob(f"{E}/window_w*-r16-20261212.log")):
    W = os.path.basename(w)[7:-4]
    log = open(w, errors="replace").read()
    anchors = {}
    for k in ("head_pp131", "tail_pp131", "head_tg131", "tail_tg131"):
        f = f"{E}/{W}_anchor_{k}.json"
        if os.path.exists(f):
            anchors[k] = med(f)
    if len(anchors) == 4:
        dp = abs(anchors["tail_pp131"] - anchors["head_pp131"]) / anchors["head_pp131"] * 100
        dt = abs(anchors["tail_tg131"] - anchors["head_tg131"]) / anchors["head_tg131"] * 100
        xpp = (anchors["head_pp131"] + anchors["tail_pp131"]) / 2 / REC_PP * 100 - 100
        xtg = (anchors["head_tg131"] + anchors["tail_tg131"]) / 2 / REC_TG * 100 - 100
        print(f"{W}: anchors drift pp={dp:.4f}% tg={dt:.4f}% | vs-rec pp={xpp:+.3f}% tg={xtg:+.3f}%")
    for f in sorted(glob.glob(f"{E}/{W}_arm_*.json")):
        r = json.load(open(f))[0]
        s = r.get("samples_ts") or [r["avg_ts"]]
        tag = os.path.basename(f).split("_arm_")[1][:-5]
        print(f"{W} arm {tag}: avg={r['avg_ts']:.5f} samples={['%.5f' % x for x in s]}")
    tl = f"{E}/{W}_harness.timeline"
    if os.path.exists(tl):
        for line in open(tl):
            if line.startswith("RUN"):
                print(f"{W} {line.strip()}")
