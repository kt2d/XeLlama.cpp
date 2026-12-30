# summarize.py <subcommand> ...
#   accuracy  REQS_JSONL OUT_TXT     -> RESULT lines (id, sha, code)
#   acc-snap  SERVERLOG TSV STEP     -> append latest acceptance snapshot
#   session   REQS_JSONL TSV OUT_TXT -> per-step table + TOTAL + per-step
#                                        acceptance deltas (derived)
import json, re, sys
ACC_RE = re.compile(
    r"draft acceptance = ([0-9.]+) \( *([0-9]+) accepted / *([0-9]+) "
    r"generated\), mean len = *([0-9.]+)")

def load(path):
    with open(path, encoding="utf-8") as f:
        return [json.loads(x) for x in f if x.strip()]

def accuracy(reqs, out):
    with open(out, "w") as w:
        for r in load(reqs):
            w.write("RESULT id=%s sha=%s lp=%s code=%s wall=%s "
                    "prompt_n=%s pred_n=%s\n" % (
                        r.get("id"), r.get("content_sha256", "ERR"),
                        r.get("logprob_sha256") or "-",
                        r.get("needle_code_found"), r.get("wall_s"),
                        r.get("prompt_tokens"),
                        r.get("completion_tokens")))
    print("accuracy summary -> %s" % out)

def acc_snap(serverlog, tsv, step):
    last = None
    with open(serverlog, encoding="utf-8", errors="replace") as f:
        for line in f:
            m = ACC_RE.search(line)
            if m:
                last = m
    if last is None:
        with open(tsv, "a") as w:
            w.write("%s\tNA\tNA\tNA\tNA\n" % step)
        print("acc-snap step=%s: no acceptance line yet" % step)
        return
    with open(tsv, "a") as w:
        w.write("%s\t%s\t%s\t%s\t%s\n" % (step, last.group(1),
                                          last.group(2), last.group(3),
                                          last.group(4)))
    print("acc-snap step=%s rate=%s accepted=%s generated=%s meanlen=%s"
          % (step, last.group(1), last.group(2), last.group(3),
             last.group(4)))

def session(reqs, tsv, out):
    rows = load(reqs)
    snaps = []
    try:
        with open(tsv, encoding="utf-8") as f:
            for line in f:
                p = line.rstrip("\n").split("\t")
                if len(p) == 5:
                    snaps.append(p)
    except FileNotFoundError:
        pass
    def num(x):
        try:
            return float(x)
        except ValueError:
            return None
    cum = {}
    for s in snaps:
        if s[1] == "NA":
            cum[s[0]] = None
            continue
        rate, acc, gen, mean = float(s[1]), float(s[2]), float(s[3]), float(s[4])
        verif = acc / (mean - 1.0) if mean > 1.0 else None
        cum[s[0]] = (acc, gen, verif)
    with open(out, "w") as w:
        w.write("STEP\tWALL_S\tPROMPT_N\tCACHE_N\tPRED_N\tTPS\t"
                "ACC_STEP\tMEANLEN_STEP\n")
        prev = None
        total = 0.0
        for r in rows:
            wall = r.get("wall_s") or 0.0
            total += wall
            c = cum.get(r["id"])
            acc_s = mean_s = "-"
            if c and prev:
                d_acc = c[0] - prev[0]
                d_gen = c[1] - prev[1]
                if c[2] is not None and prev[2] is not None:
                    d_ver = c[2] - prev[2]
                    if d_ver > 0:
                        mean_s = "%.3f" % (1.0 + d_acc / d_ver)
                if d_gen > 0:
                    acc_s = "%.4f" % (d_acc / d_gen)
            if c:
                prev = c
            w.write("%s\t%.3f\t%s\t%s\t%s\t%s\t%s\t%s\n" % (
                r["id"], wall, r.get("prompt_tokens"), r.get("cache_n"),
                r.get("completion_tokens"), r.get("predicted_tps"),
                acc_s, mean_s))
        w.write("TOTAL_SESSION wall_s=%.3f n_requests=%d\n"
                % (total, len(rows)))
    print("session summary -> %s" % out)

sub = sys.argv[1]
if sub == "accuracy":
    accuracy(sys.argv[2], sys.argv[3])
elif sub == "acc-snap":
    acc_snap(sys.argv[2], sys.argv[3], sys.argv[4])
elif sub == "session":
    session(sys.argv[2], sys.argv[3], sys.argv[4])
else:
    sys.exit("unknown subcommand")
