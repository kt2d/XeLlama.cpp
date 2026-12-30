#!/usr/bin/env python3
# s604_analyze.py -- packet-006 S6-04 census analysis (raw TSV -> tables + D3 arithmetic).
# Row semantics (from instrument source, census-block.txt):
#   1 row = one ggml_backend_sycl_graph_compute call (device subgraph slice).
#   label: empty = n_computed==0; verify = n_gdn_replay>0 (rs_replay GDN present);
#          decode = max_ne1<=8; else prefill.
# Empirical structure (verified): every verify row carries exactly 1 GDN island;
# per device the verify rows come in runs of 48 (= one target-verify round, 48 GDN layers).
#   short_verify_on: 1056 verify rows/dev = 22 rounds (64 tok / 2.9 tok-per-round, acc 0.772)
#   k40_verify_on:   1536 verify rows/dev = 32 rounds (npred=32 cap reached, acc 0.645)
# All counts below are recounted from raw rows (standing lesson).
import csv, json, statistics as st, collections, os

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # bundle dir
CEN = os.path.join(BASE, "arc_evidence", "census")
MIC = os.path.join(BASE, "arc_evidence", "micro", "microbench-b12987.tsv")
RUNS = ["short_verify_on", "k40_verify_on", "short_decode_on", "k40_decode_on"]

def rows(path):
    with open(path) as f:
        return list(csv.DictReader(f, delimiter="\t"))

def i(r, k): return int(r[k])

# ---------- microbench envelope (C-6) ----------
# get_devices() enumerated the same 2 physical GPUs under two runtimes (level_zero+opencl):
# join key = device_name == dev_phys. Envelope = MAX launch floor, MIN bandwidth per bucket.
mic = rows(MIC)
launch_q = collections.defaultdict(list); floor_sync = collections.defaultdict(list)
pipe = collections.defaultdict(dict)
for r in mic:
    n = r["device_name"]
    if r["test"] == "launch_floor_q": launch_q[n].append(float(r["median_ns_per_iter"]))
    if r["test"] == "launch_floor_sync": floor_sync[n].append(float(r["median_ns_per_iter"]))
    if r["test"] == "copy_pipe":
        s = int(r["size_bytes"]); gb = float(r["gb_per_s"])
        pipe[n][s] = gb if s not in pipe[n] else min(pipe[n][s], gb)
SIZES = sorted(next(iter(pipe.values())).keys())
def env_launch_q(name): return max(launch_q[name])          # ns, conservative (max)
def env_bw(name, mean_bytes):                               # GB/s == bytes/us
    d = pipe[name]
    b = SIZES[0]
    for s in SIZES:
        if s <= max(mean_bytes, 1): b = s
    idx = SIZES.index(b)
    cands = [d[b]] + ([d[SIZES[idx + 1]]] if idx + 1 < len(SIZES) else [])
    return min(cands), b

print("== microbench envelope (join: device_name == dev_phys; conservative across runtime dupes) ==")
print("   launch_floor_q = queued-launch floor (runtime-memcpy envelope, C-6); copy_pipe bandwidth per size bucket")
for n in sorted(pipe):
    print(" %-38s launch_floor_q=%.0f ns  launch_floor_sync=%.0f ns  copy_pipe: 1MiB=%.1f 64MiB=%.1f 256MiB=%.1f GB/s" % (
        n, env_launch_q(n), max(floor_sync[n]), pipe[n][1048576], pipe[n][67108864], pipe[n][268435456]))

# ---------- census tables ----------
print("\n== census table (raw recount; sums over all rows of run x device x label) ==")
hdr = "%-16s %-36s %-8s %5s %8s %8s %6s %6s %5s %6s %12s %9s %7s %6s %6s"
print(hdr % ("run", "device", "label", "rows", "nodes", "computed", "gdn", "replay", "cpy",
             "get_rows", "copy_bytes", "wall_s", "alpha", "gdnC", "unM"))
data = {}
for run in RUNS:
    rs = rows(os.path.join(CEN, run + ".tsv")); data[run] = rs
    t = collections.defaultdict(collections.Counter); bys = collections.Counter()
    for r in rs:
        key = (r["dev_phys"], r["label"])
        for k in ["n_nodes_total","n_computed","n_gdn","n_gdn_replay","n_cpy","n_get_rows",
                  "fuse_alpha","fuse_gdn_cache","fuse_unary_mul","wall_us"]:
            t[key][k] += i(r, k)
        t[key]["rows"] += 1
        bys[key] += i(r, "copy_bytes")
    for key in sorted(t):
        c = t[key]
        print("%-16s %-36s %-8s %5d %8d %8d %6d %6d %5d %6d %12d %9.3f %7d %6d %6d" % (
            run, key[0], key[1], c["rows"], c["n_nodes_total"], c["n_computed"],
            c["n_gdn"], c["n_gdn_replay"], c["n_cpy"], c["n_get_rows"],
            bys[key], c["wall_us"]/1e6, c["fuse_alpha"], c["fuse_gdn_cache"], c["fuse_unary_mul"]))

# ---------- firing recount (C-1) ----------
print("\n== fusion firing recount (raw sums) ==")
print("   C-1: fuse_gdn_cache==0 is NOT evidence that replay is not firing: the early return")
print("   inspects src[6]; n_gdn_replay>0 rows below ARE the verify-round replay evidence.")
for run in RUNS:
    rs = data[run]
    nrep = sum(1 for r in rs if i(r, "n_gdn_replay") > 0)
    f = {k: sum(i(r, k) for r in rs) for k in ["fuse_alpha","fuse_convwin","fuse_gdn_cache","fuse_unary_mul"]}
    print(" %-16s rows_with_n_gdn_replay>0=%5d  alpha=%5d convwin=%4d gdn_cache=%4d unary_mul=%5d" % (
        run, nrep, f["fuse_alpha"], f["fuse_convwin"], f["fuse_gdn_cache"], f["fuse_unary_mul"]))

# ---------- verify rounds ----------
print("\n== verify rounds ==")
# Empirical structure (verified below): every verify row carries exactly 1 GDN island
# (n_gdn==1 and n_gdn_replay==1). Per device, one target-verify round = 48 consecutive
# verify rows (48 GDN layers). rs_replay slices ALSO occur in the prefill phase
# (checkpoint replay at --checkpoint-min-step 8192); the D3 gate targets the DECODE-phase
# DFlash verify rounds, so rounds are grouped from verify rows inside the request's decode
# window [t0+prompt_ms, t0+wall]. Leading strays (separated by a >100 ms gap, verified
# per run) are trimmed; last round boundary = last row entry + its wall_us.
print("   round = 48 consecutive verify rows (1 GDN island each) within decode window;")
print("   round wall = entry(round k) -> entry(round k+1) [full device-side cycle period]")
def req(run):
    p = os.path.join(BASE, "arc_evidence", "runs", run, "requests.jsonl")
    return json.loads(open(p).read().strip())

dev_of = {}
for run in RUNS:
    for r in data[run]: dev_of[r["dev_id"]] = r["dev_phys"]
print("dev_id -> dev_phys map (raw):", dev_of)

def rounds_of(run, verbose=True):
    q = req(run)
    dec_start = (q["t0"] + q["prompt_ms"]/1000.0) * 1e9
    dec_end = (q["t0"] + q["wall_s"]) * 1e9
    rs = data[run]
    out = {}
    for dev in sorted({r["dev_id"] for r in rs}):
        v = sorted([r for r in rs if r["label"] == "verify" and r["dev_id"] == dev], key=lambda r: int(r["seq"]))
        pre = [r for r in v if int(r["epoch_ns"]) < dec_start - 1e9]
        win = [r for r in v if int(r["epoch_ns"]) >= dec_start - 1e9 and int(r["epoch_ns"]) <= dec_end + 1e9]
        eps = [int(r["epoch_ns"]) for r in win]
        # trim leading strays: smallest h with (len-h) % 48 == 0 and a >100ms gap before h
        h = 0
        for cand in range(len(win) % 48, -1, -1):
            if (len(win) - cand) % 48 == 0 and (cand == 0 or (eps[cand] - eps[cand-1]) > 100e6):
                h = cand
                break
        assert (len(win) - h) % 48 == 0, "%s dev%s: window %d strays=%d not 48-aligned" % (run, dev, len(win), h)
        win = win[h:]
        rounds = [win[k:k+48] for k in range(0, len(win), 48)]
        starts = [int(r["epoch_ns"]) for r in win[::48]]
        spans_ns = []
        for k in range(len(rounds)):
            if k + 1 < len(rounds):
                spans_ns.append(starts[k+1] - starts[k])
            else:
                last = rounds[-1][-1]
                spans_ns.append(int(last["epoch_ns"]) + i(last, "wall_us")*1000 - starts[-1])
        if verbose:
            prew = sum(i(r, "wall_us") for r in pre)/1e6
            preb = sum(i(r, "copy_bytes") for r in pre)
            winmed = st.median([i(r, "wall_us") for r in win])
            premed = st.median([i(r, "wall_us") for r in pre]) if pre else 0
            print("   %-16s dev%s %-36s total=%4d prefill-phase(pre-window)=%4d (slice wall med %6.0f us) | decode-window=%4d (stray trimmed=%d, rounds=%d, slice wall med %6.0f us)" % (
                run, dev, dev_of[dev], len(v), len(pre), premed, len(win), h, len(rounds), winmed))
            print("        prefill-phase replay slices (info only, NOT in D3): bytes=%.1f MB wall_total=%.2f s" % (preb/1e6, prew))
        out[dev] = (rounds, spans_ns)
    return out

for run in ["short_verify_on", "k40_verify_on"]:
    rounds_of(run, verbose=True)

print("\nON/OFF census perturbation (same binary/fixture/seed; C-3/D9 disclosure):")
infl_dec = {}
for shape, on, off in [("short", "short_verify_on", "short_verify_off"), ("40k", "k40_verify_on", "k40_verify_off")]:
    a, b = req(on), req(off)
    infl_dec[shape] = b["predicted_tps"]/a["predicted_tps"]
    print("  %-6s ON tps=%.3f prompt_ms=%.0f predicted_ms=%.0f wall=%.3fs | OFF tps=%.3f predicted_ms=%.0f wall=%.3fs" % (
        shape, a["predicted_tps"], a["prompt_ms"], a["predicted_ms"], a["wall_s"], b["predicted_tps"], b["predicted_ms"], b["wall_s"]))
    print("        decode-phase inflation census-ON/OFF = tps_OFF/tps_ON = %.3f (request-wall ratio %.3f is prefill-dominated, NOT used)" % (
        infl_dec[shape], a["wall_s"]/b["wall_s"]))

print("\n== D3 arithmetic ==")
print("   numerator (removable UPPER BOUND per round): ALL CPY inside the round's 48 verify slices")
print("   (superset of what GDN-cache replay fusion could remove):")
print("     t = copy_bytes / copy_pipe_bw(bucket of mean per-copy size, conservative MIN across")
print("         runtime dupes and adjacent buckets) + n_cpy * launch_floor_q (runtime-memcpy")
print("         enqueue envelope, C-6). Per-copy-size bandwidth already contains per-op latency,")
print("     so adding the launch floor double-counts latency => deliberate upper bound.")
print("   denominator = decode-window round span (census-ON serialized wall=entry+wait).")
print("   C-3: census-ON wall is INFLATED by split-end wait serialization => ceiling understated;")
print("   production estimate scales ceiling by decode-phase tps ratio (OFF/ON).")

for run, shape in [("short_verify_on", "short"), ("k40_verify_on", "40k")]:
    infl = infl_dec[shape]
    for dev, (rr, spans) in sorted(rounds_of(run, verbose=False).items()):
        name = dev_of[dev]
        stats = []
        for blk, span in zip(rr, spans):
            # per-SLICE bucketing: census gives per-slice bytes and n_cpy; mean per-copy
            # size per slice selects the bandwidth bucket (conservative MIN across runtime
            # dupes + adjacent bucket). The round-mean-bucket variant is reported for
            # sensitivity (a round mean can straddle a bucket boundary, e.g. A770 260,096 B
            # vs the 262,144 B bucket).
            bts = sum(i(r, "copy_bytes") for r in blk)
            n = sum(i(r, "n_cpy") for r in blk)
            bw_rm, bucket_rm = env_bw(name, bts / max(n, 1))
            num_ns = 0.0
            for r in blk:
                b1, n1 = i(r, "copy_bytes"), i(r, "n_cpy")
                if b1 and n1:
                    bw1, _ = env_bw(name, b1 / n1)
                    num_ns += b1 / bw1          # bytes/(GB/s) == ns
            num_ns += n * env_launch_q(name)
            num_rm = bts / bw_rm + n * env_launch_q(name)
            stats.append((span/1e3, num_ns/1e3, num_rm/1e3, bts, n, bucket_rm))  # us
        walls = [w for w, *_ in stats]
        med = st.median
        ceils = [100.0*s[1]/s[0] for s in stats]
        ceils_rm = [100.0*s[2]/s[0] for s in stats]
        print("  %-5s dev%s %-36s rounds=%2d wall_med=%6.0f ms cpy_med=%5.1f MB n_cpy_med=%3.0f (round-mean bucket %d)" % (
            shape, dev, name, len(rr), med(walls)/1e3, med([s[3] for s in stats])/1e6,
            med([s[4] for s in stats]), stats[len(stats)//2][5]))
        print("        ceiling(census-ON wall, per-slice bw): min=%.2f%% med=%.2f%% max=%.2f%%  [round-mean-bucket sensitivity: med=%.2f%%]" % (
            min(ceils), med(ceils), max(ceils), med(ceils_rm)))
        print("        ceiling(production-scaled x%.3f, C-3): min=%.2f%% med=%.2f%% max=%.2f%%   [2%% gate: verdict deferred to S6-05]" % (
            infl, min(ceils)*infl, med(ceils)*infl, max(ceils)*infl))
