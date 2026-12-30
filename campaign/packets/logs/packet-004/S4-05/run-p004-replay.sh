#!/bin/sh
# run-topk-mask-v3.sh - packet-002 (fused TOP_K_MASK #33697) measurement
# harness, built on run-solid-smoke-v2.sh (same production shape, same env,
# same "refuse to start while a llama-server runs" guard).
#
# v3.1 (S-08, 2026-12-15): mechanism-gate fix per S-06-gate-verification.md
# Notes/1 and S-07-challenge-findings.md F-02. The old proxy (topk_hits = any
# TOP_K_MASK-related line, gate `hits1 == 0`) can never pass a correct
# baseline: under GGML_SYCL_DEBUG=1 a actually-falling-back op necessarily
# emits `supports_op ... TOP_K_MASK ... -> false` lines, so hits1 > 0 always.
# The gate now judges topk_fallback (>0 -> 0) together with topk_exec
# (0 -> >0); topk_hits stays in summary.txt as a diagnostic line-shape count.
# The S-05 evidence bundle keeps the pinned v3 copy (sha256
# 84104ed08f31768d9e609320cd179d75668620274b6492c8bb6529f8e1b338a0); this fix
# is for future harness reuse only and touches no evidence.
#
# p004-replay (S4-05, 2026-12-16): copy of canonical v3.1 (sha256
# b1fea5823ac42571857f7ba26f7f140f16d021953ec98d195890944967f51359) turned
# into the STANDING session-replay harness for packet-004 work 2 (案E).
# 10_plan.md v1 D2: the session mechanism is reused byte-identically; every
# deviation from v3.1 is one documented hunk below and is reviewed as
# packets/logs/packet-004/S4-05/harness-diff-vs-v3.1.patch. The canonical
# campaign/run-topk-mask-v3.sh stays UNTOUCHED.
#   R1 BUILD_MODE default -> "JIT (owner-confirmed 2026-12-16)"
#      (premise-sheet v1 record completion; replaces the old "unconfirmed"
#       wording - the follow-up the 10_plan v1 Planning Notes announced)
#   R2 production env gains the 8th var ZES_ENABLE_SYSMAN=1 (D3) and the
#      conditions header env= line echoes 8 vars + an env8_note naming the
#      PROD-DIFF against the packet-003 series (env 7, ZES off)
#   R3 phase_session additionally writes checkpoint_events.txt (grep of the
#      server log; at production verbosity v=3 only WRN-visible checkpoint
#      events appear, so the line count may legitimately be 0 - the config
#      evidence is the conditions header) and fixture_shas.txt, then appends
#      checkpoint_event_lines= to session_summary.txt
#   R4 new offline command gate3 + $TOOLS/gate3.py: standalone session
#      total-time interface. Contract (= v3.1 compare.py gate3, L622-645):
#      input  TOTAL_SESSION wall_s=([\d.]+) n_requests=(\d+) lines in
#             <OUT>/<ARM>/session/session_summary.txt
#      output one [PASS|FAIL] verdict line (+ optional gate3_verdict.txt),
#             exit 0 iff pct <= WORSE_LIMIT_PCT (default 2.0)
#      Future packet gates consume either gate3.py directly or the summary
#      line itself; determinism of outputs is NOT a gate here (D5 - sha
#      equality/inequality is recorded raw only, see requests.jsonl
#      content_sha256; >=62k run-to-run nondeterminism is out of scope).
#   R5 selftest additionally exercises gate3 (PASS side and FAIL side)
#   R6 usage + command dispatch for gate3
# Everything else - phase_session body, ask.py/summarize.py acceptance
# extraction, fixtures generation, compare.py, vram machinery - is
# byte-identical to v3.1 (proof: the patch contains no hunk inside them;
# argv byte-identity is probed by orch_p004_replay.sh selftest, not by eye).
#
# Reusable entry point: campaign/orch_p004_replay.sh (guards + bin sha check
# + idempotent output dirs + replay2 = the same replay run twice).
#
# This harness is run ONCE PER ARM (baseline / after) with BIN pointed at that
# arm's llama-server. Every phase writes under ONE log directory ($OUT), and
# `compare` (offline, no GPU) evaluates the cross-arm gates:
#
#   accuracy  greedy fixed-corpus both-arms evidence (content sha256 +
#             optional logprob hash) + needle 3 arms. Anomaly arm is NOT
#             must-PASS here - the gate is both-arms agreement (S-04 rule).
#   fallback  separate run with GGML_SYCL_DEBUG=1 (D4: dump overhead must not
#             pollute timing runs). Extracts the [SYCL][OP] histogram and the
#             top_k_mask counters: topk_fallback (supports_op "-> false" lines;
#             baseline >0, after 0), topk_exec (colon-form "call ..." lines;
#             baseline 0, after >0), topk_hits (diagnostic only, v3.1 note).
#   session   session total time: initial prefill (~32k) + >=2 incremental
#             appends (default 3 x ~8k) + decode, per-step wall/timings with
#             cache_n (KV-reuse evidence) and DFlash acceptance / mean len
#             auto-extracted from the server log after every step.
#   vram      VRAM slope KiB/token at ub 2048/1024/512 x multiple probe
#             lengths (OLS regression). Sampler: VRAM_CMD or built-in Level
#             Zero sysman probe; VRAM is logged at load start AND load end
#             (post-stop) for every load (R5).
#   all       accuracy -> fallback -> session -> vram (D5: accuracy first,
#             then speed, then capacity; fallback kept right after accuracy so
#             a cut-short window still leaves the mechanism evidence).
#   compare   offline: BASE_OUT vs AFTER_OUT gate verdicts, one file.
#             Runs without GPU / without llama-server (dry-run friendly).
#   selftest  static self-check: py_compile helpers, fixture generation,
#             synthetic compare, sampler probe attempt. Never touches GPU.
#
# Run from ~/XeLlama.cpp (arm branch built) with sh. Production llama-server
# must be STOPPED first (VRAM); like v2, the script REFUSES to start while one
# is running (hard guard kept from run-solid-smoke-v2.sh).
#
#   ARM=baseline BIN=.../b_base/bin/llama-server OUT=packets/logs/packet-002/run \
#     sh campaign/run-topk-mask-v3.sh all
#   ARM=after    BIN=.../b_after/bin/llama-server OUT=packets/logs/packet-002/run \
#     sh campaign/run-topk-mask-v3.sh all
#   BASE_OUT=... AFTER_OUT=... sh campaign/run-topk-mask-v3.sh compare
#
# Env: MODEL DRAFTER BIN PORT(18099) OUT(=topk-mask-out) ARM(=arm)
#      CTX(262144) VRAM_UBS("2048 1024 512") VRAM_PROBES("2048 8192 16384")
#      SESSION_APPENDS(3, min 2) FB_GREP(top_k_mask|TOP_K_MASK)
#      VRAM_CMD(external sampler: echoes bytes-used) L0_MAX_MOD(28 GiB module cap)
#      BUILD_MODE(BUILD_MODE note, e.g. JIT/AOT from S-01) ARM_NOTES WORSE_LIMIT_PCT(2.0)
#      SLOPE_WARN_KIB(1.0) CMP_OUT
# Per-phase estimates (updated by S-05 with actuals; premise-sheet rule):
#   accuracy ~10-15 min (load 1-3, 3x greedy 1-2, 3x needle pp 2-4);
#            longest silence: model load ~3 min / one 34k prefill ~2 min
#   fallback ~5-7 min (load + 3 small probes, debug dump); silence: load ~3 min
#   session  ~10-20 min (load + 32k pp + 3 appends + decodes; worst case
#            without KV reuse all prompts re-prefill); silence: load ~3 min
#   vram     ~20-30 min (3 loads x ~3 min + probes; 6 loads total across arms,
#            R5); silence: load ~3 min
#   compare  <1 min, no GPU, no server.

set -u

ARM=${ARM:-arm}
MODEL=${MODEL:-../llama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf}
DRAFTER=${DRAFTER:-../llama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf}
BIN=${BIN:-../XeLlama.cpp/sycl/bin/llama-server}
PORT=${PORT:-18099}
OUT=${OUT:-topk-mask-out}
CTX=${CTX:-262144}
VRAM_UBS=${VRAM_UBS:-2048 1024 512}
VRAM_PROBES=${VRAM_PROBES:-2048 8192 16384}
SESSION_APPENDS=${SESSION_APPENDS:-3}
[ "$SESSION_APPENDS" -lt 2 ] && SESSION_APPENDS=2
FB_GREP=${FB_GREP:-top_k_mask|TOP_K_MASK}
VRAM_CMD=${VRAM_CMD:-}
L0_MAX_MOD=${L0_MAX_MOD:-28991029248}   # 27 GiB: keeps 24 GiB B60, drops 30 GiB host module
BUILD_MODE=${BUILD_MODE:-JIT (owner-confirmed 2026-12-16)}   # R1: premise-sheet v1 record completion (same wording as the reviewed packet-003 H1)
ARM_NOTES=${ARM_NOTES:-}
WORSE_LIMIT_PCT=${WORSE_LIMIT_PCT:-2.0}
SLOPE_WARN_KIB=${SLOPE_WARN_KIB:-1.0}
NEEDLE_CODE=KX-7391-QZ

TOOLS=$OUT/tools
RUNDIR=$OUT/$ARM
SRV_PID=""
SRV_LOG=""

die() { echo "ABORT: $*" >&2; exit 1; }
say() { echo "[$ARM] $*"; }

cleanup() {
    if [ -n "$SRV_PID" ]; then
        kill "$SRV_PID" 2>/dev/null
        wait "$SRV_PID" 2>/dev/null
        SRV_PID=""
    fi
}
trap cleanup EXIT INT TERM

# --- production env (R2/D3: production 8 vars per premise-sheet v1 record
#     completion; was the 7 of v2 + LLAMA_DFLASH_DEV in v3.1) ----------------
export GGML_SYCL_SPARSE_FA=1
export GGML_SYCL_FA_DPAS_SG8=1
export GGML_SYCL_SPARSE_FA_PREFILL=32
export GGML_SYCL_FA_ONEDNN=0
export GGML_SYCL_DPAS_GEMM=0
export LLAMA_SERVER_SLOTS_DEBUG=1
export LLAMA_DFLASH_DEV=${LLAMA_DFLASH_DEV:-0}
# R2 8th var: production llama-server environ carries ZES_ENABLE_SYSMAN=1
# (owner-confirmed 2026-12-16, sheet v1 record completion; packet-003 F-10:
# llama_params_fit free-memory query is sysman-sensitive and this packet
# measures allocation itself - D3 moves measurement onto the production set)
export ZES_ENABLE_SYSMAN=${ZES_ENABLE_SYSMAN:-1}

# --- helpers on disk --------------------------------------------------------
write_tools() {
    mkdir -p "$TOOLS" || die "cannot create $TOOLS"

    cat > "$TOOLS/fixtures.py" <<'PY_FIXTURES'
import os
out = os.environ["OUT"]
appends = int(os.environ.get("SESSION_APPENDS", "3"))
CODE = os.environ["NEEDLE_CODE"]
NEEDLE = ("IMPORTANT RECORD: the vault access code is %s. "
          "Remember this code exactly.\n" % CODE)
QUESTION = ("\nQuestion: what is the vault access code stated in the "
            "record above? Answer with the code only.\nAnswer:")

def filler(n_lines, start=0):
    # ~16 tokens/line of varied, numbered text (v2 filler, unchanged)
    return "".join(
        "Entry %05d: the warehouse ledger lists crates, barrels, "
        "and pallets moved between the north and south depots.\n" % i
        for i in range(start, start + n_lines))

GQ = ("\nQuestion: of all entries listed above, what is moved between "
      "the depots according to entry %05d? Summarize in exactly three "
      "sentences.\nAnswer:")

# --- needle arms: exact v2 geometry (comparable with past runs) ---
open(out + "/needle-early-short.txt", "w").write(
    filler(20) + NEEDLE + filler(120, 1000) + QUESTION)
open(out + "/needle-early-long.txt", "w").write(
    filler(60) + NEEDLE + filler(1110, 2000) + QUESTION)
open(out + "/needle-late-long.txt", "w").write(
    filler(1110, 5000) + NEEDLE + filler(60, 9000) + QUESTION)

# --- greedy fixed corpus (both-arms token-identity evidence) ---
open(out + "/greedy-a.txt", "w").write(filler(25, 20000) + (GQ % 20000))
open(out + "/greedy-b.txt", "w").write(filler(130, 30000) + (GQ % 30010))
open(out + "/greedy-c.txt", "w").write(filler(390, 40000) + (GQ % 40000))

# --- fallback workload (small, touches prefill + decode steps) ---
open(out + "/fb-short.txt", "w").write(filler(130, 60000) + (GQ % 60005))
open(out + "/fb-append.txt", "w").write(
    filler(130, 60000) + filler(260, 61000) + (GQ % 60005))

# --- session: initial ~32k + incremental appends (~8k each) ---
base = filler(2065, 500000)
open(out + "/session-step0.txt", "w").write(base)
SQ = ("\nNew instruction: the ledger entries above were loaded in several "
      "batches. State what the most recent batch moved, then count the "
      "entries mentioning pallets in one short sentence.\nAnswer:")
text = base
for k in range(1, max(appends, 3) + 1):
    text = text + filler(516, 700000 + k * 10000)
    open(out + "/session-step%d.txt" % k, "w").write(text + SQ)
print("fixtures written under %s (code=%s)" % (out, CODE))
PY_FIXTURES

    cat > "$TOOLS/ask.py" <<'PY_ASK'
# ask.py ID KIND FILE NPRED CACHE SEED LOGPROBS
# KIND: chat|comp.  CACHE: true|false|omit (omit = server default).
# Appends one JSON line to $REC and prints a RES summary line.
import hashlib, json, os, sys, time, urllib.request
aid, kind, path, npred, cache, seed, logprobs = sys.argv[1:8]
prompt = open(path, encoding="utf-8").read()
if kind == "chat":
    body = {"messages": [{"role": "user", "content": prompt}],
            "max_tokens": int(npred), "temperature": 0, "seed": int(seed),
            "chat_template_kwargs": {"enable_thinking": False}}
    if cache != "omit":
        body["cache_prompt"] = (cache == "true")
    if logprobs == "1":
        body["logprobs"] = True
        body["top_logprobs"] = 0
    url = "http://127.0.0.1:%s/v1/chat/completions" % os.environ["PORT"]
else:
    body = {"prompt": prompt, "n_predict": int(npred), "temperature": 0,
            "seed": int(seed)}
    if cache != "omit":
        body["cache_prompt"] = (cache == "true")
    url = "http://127.0.0.1:%s/completion" % os.environ["PORT"]
req = urllib.request.Request(url, data=json.dumps(body).encode(),
                             headers={"Content-Type": "application/json"})
rec = {"id": aid, "kind": kind, "file": os.path.basename(path),
       "t0": time.time()}
lp_sha = None
rec_path = os.environ["REC"]
if os.path.dirname(rec_path):
    os.makedirs(os.path.dirname(rec_path), exist_ok=True)
t0 = time.time()
try:
    with urllib.request.urlopen(req, timeout=3600) as r:
        resp = json.load(r)
    rec["wall_s"] = round(time.time() - t0, 3)
except Exception as e:  # noqa: BLE001
    rec["wall_s"] = round(time.time() - t0, 3)
    rec["error"] = repr(e)
    with open(rec_path, "a") as f:
        f.write(json.dumps(rec) + "\n")
    print("RES id=%s ERROR %s" % (aid, repr(e)))
    sys.exit(4)
if kind == "chat":
    content = resp["choices"][0]["message"].get("content") or ""
    usage = resp.get("usage", {})
    timings = resp.get("timings", {})
    lps = resp["choices"][0].get("logprobs") or {}
    if lps.get("content"):
        lp_sha = hashlib.sha256(json.dumps(
            [round(c.get("logprob", 0.0), 6) for c in lps["content"]]
        ).encode()).hexdigest()[:16]
    prompt_n = usage.get("prompt_tokens")
    pred_n = usage.get("completion_tokens")
else:
    content = resp.get("content", "")
    timings = resp.get("timings", {})
    prompt_n = timings.get("prompt_n")
    pred_n = timings.get("predicted_n")
code = os.environ.get("NEEDLE_CODE") or ""
rec.update({"prompt_tokens": prompt_n,
            "cache_n": timings.get("cache_n"),
            "completion_tokens": pred_n,
            "prompt_ms": timings.get("prompt_ms"),
            "predicted_ms": timings.get("predicted_ms"),
            "predicted_tps": timings.get("predicted_per_second"),
            "content_sha256": hashlib.sha256(
                content.encode("utf-8", "replace")).hexdigest(),
            "logprob_sha256": lp_sha,
            "content_head": content[:120],
            "needle_code_found": (code in content) if code else None})
with open(rec_path, "a") as f:
    f.write(json.dumps(rec) + "\n")
print("RES id=%s wall=%s prompt_n=%s cache_n=%s pred_n=%s tps=%s "
      "sha=%s lp=%s code=%s" % (
          aid, rec["wall_s"], prompt_n, rec["cache_n"], pred_n,
          rec["predicted_tps"], rec["content_sha256"][:12], lp_sha or "-",
          rec["needle_code_found"] if code else "-"))
PY_ASK

    cat > "$TOOLS/summarize.py" <<'PY_SUM'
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
PY_SUM

    cat > "$TOOLS/slope.py" <<'PY_SLOPE'
# slope.py PROBES_JSONL OUT_TXT  -> OLS of vram_used vs prompt_tokens
import json, sys
xs, ys = [], []
with open(sys.argv[1], encoding="utf-8") as f:
    for line in f:
        if not line.strip():
            continue
        r = json.loads(line)
        x = r.get("prompt_tokens")
        y = r.get("vram_used")
        if x and y:
            xs.append(float(x))
            ys.append(float(y))
out = open(sys.argv[2], "w")
n = len(xs)
if n < 2:
    out.write("slope_kib_per_token=NA n=%d\n" % n)
    print("slope: n<2, not computed")
    sys.exit(0)
mx = sum(xs) / n
my = sum(ys) / n
sxy = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
sxx = sum((x - mx) ** 2 for x in xs)
slope = sxy / sxx if sxx else float("nan")
yhat = [my + slope * (x - mx) for x in xs]
sse = sum((y - yh) ** 2 for y, yh in zip(ys, yhat))
sst = sum((y - my) ** 2 for y in ys)
r2 = 1.0 - sse / sst if sst else 1.0
kib = slope / 1024.0
out.write("slope_kib_per_token=%.4f n=%d r2=%.6f intercept_bytes=%.0f\n"
          % (kib, n, r2, my - slope * mx))
out.close()
print("slope=%.3f KiB/token n=%d r2=%.6f" % (kib, n, r2))
PY_SLOPE

    cat > "$TOOLS/l0_vram.py" <<'PY_L0'
# Built-in VRAM sampler: Level Zero sysman (zesMemoryGetState), same call
# path this fork uses in ggml/src/ggml-sycl/mem.cpp (state.free / state.size).
# Prints one line:  OK used=<bytes> total=<bytes>
# plus MOD audit lines (review these once on the Arc host - vram-modules
# audit). Modules outside (1 GiB, L0_MAX_MOD] are skipped so the 30 GiB host
# module does not contaminate the 16+24 GiB cards. Override entirely with
# VRAM_CMD in the harness (e.g. previous-campaign sysman_sampler).
import ctypes as C
import os
import sys

MAX_MOD = int(os.environ.get("L0_MAX_MOD", str(28 << 30)))
MIN_MOD = 1 << 30

def load(names):
    for n in names:
        try:
            return C.CDLL(n)
        except OSError:
            continue
    return None

ze = load(["libze_loader.so.1", "libze_loader.so"])
if ze is None:
    print("ERR libze_loader not found - set VRAM_CMD to an external sampler")
    sys.exit(2)
sysm = load(["libze_sysman.so.1", "libze_sysman.so"]) or ze
if ze.zeInit(C.c_int(1)) != 0:              # ZE_INIT_FLAG_GPU_ONLY
    print("ERR zeInit(GPU_ONLY) failed")
    sys.exit(2)
if sysm.zesInit(C.c_uint(0)) != 0:
    print("ERR zesInit failed")
    sys.exit(2)

class MemState(C.Structure):
    # zes_mem_state_t: stype, pNext, health, free, size, (+ trailing
    # fields we do not read; padded so the library can fill them)
    _fields_ = [("stype", C.c_uint),
                ("pNext", C.c_void_p),
                ("health", C.c_uint),
                ("free", C.c_uint64),
                ("size", C.c_uint64),
                ("pad", C.c_uint64 * 12)]

used = total = 0
nd = C.c_uint(0)
if ze.zeDriverGet(C.byref(nd), None) != 0 or nd.value == 0:
    print("ERR zeDriverGet")
    sys.exit(2)
drv = (C.c_void_p * nd.value)()
if ze.zeDriverGet(C.byref(nd), drv) != 0:
    print("ERR zeDriverGet(fill)")
    sys.exit(2)
best_stype = [None]

def get_state(mod):
    cands = [6, 0, 1, 2, 3, 4, 5, 7, 8, 9, 10, 11, 12]
    if best_stype[0] is not None:
        cands = [best_stype[0]] + [c for c in cands if c != best_stype[0]]
    for stype in cands:
        st = MemState()
        st.stype = stype
        if sysm.zesMemoryGetState(mod, C.byref(st)) == 0:
            best_stype[0] = stype
            return st
    return None

nmod_seen = 0
for i in range(nd.value):
    nv = C.c_uint(0)
    if ze.zeDeviceGet(drv[i], C.byref(nv), None) != 0 or nv.value == 0:
        continue
    devs = (C.c_void_p * nv.value)()
    if ze.zeDeviceGet(drv[i], C.byref(nv), devs) != 0:
        continue
    for j in range(nv.value):
        nm = C.c_uint(0)
        r = sysm.zesDeviceEnumMemoryModules(devs[j], C.byref(nm), None)
        if r != 0 or nm.value == 0:
            continue
        mods = (C.c_void_p * nm.value)()
        if sysm.zesDeviceEnumMemoryModules(devs[j], C.byref(nm),
                                           mods) != 0:
            continue
        for k in range(nm.value):
            st = get_state(mods[k])
            if st is None:
                print("ERR zesMemoryGetState (no stype worked) "
                      "- set VRAM_CMD")
                sys.exit(2)
            if st.size == 0:
                continue
            keep = MIN_MOD < st.size <= MAX_MOD
            print("MOD drv=%d dev=%d mod=%d size=%d free=%d keep=%d"
                  % (i, j, k, st.size, st.free, 1 if keep else 0))
            nmod_seen += 1
            if keep:
                used += st.size - st.free
                total += st.size
if total == 0 or nmod_seen == 0:
    print("ERR no usable memory modules (adjust L0_MAX_MOD or VRAM_CMD)")
    sys.exit(2)
print("OK used=%d total=%d" % (used, total))
PY_L0

    cat > "$TOOLS/compare.py" <<'PY_CMP'
# compare.py OUT ARM1 ARM2 CMP_OUT WORSE_LIMIT_PCT SLOPE_WARN_KIB
# Offline gate evidence. ARM1=baseline, ARM2=after. Exit 0 if all gates pass.
import json, os, re, sys
out, a1, a2, cmp_out = sys.argv[1:5]
worse_limit = float(sys.argv[5])
slope_warn = float(sys.argv[6])
os.makedirs(cmp_out, exist_ok=True)
lines = []
fails = 0

def load(p):
    if not os.path.exists(p):
        return None
    with open(p, encoding="utf-8") as f:
        return [json.loads(x) for x in f if x.strip()]

def recs(arm, phase):
    return load("%s/%s/%s/requests.jsonl" % (out, arm, phase))

def by_id(rs):
    return {r.get("id"): r for r in (rs or [])}

def gate(title, ok, evidence):
    global fails
    tag = "PASS" if ok else "FAIL"
    if ok is None:
        tag = "CANNOT-EVALUATE"
    if tag != "PASS":
        fails += 1
    lines.append("[%s] %s" % (tag, title))
    for e in evidence:
        lines.append("    %s" % e)

# --- gate 1: accuracy (greedy token identity + needle both-arms agreement)
g1_ev, g1_ok = [], True
r1, r2 = by_id(recs(a1, "accuracy")), by_id(recs(a2, "accuracy"))
if r1 is None or r2 is None or not r1 or not r2:
    gate("accuracy: requests.jsonl missing on one arm", False,
         ["arm1=%s arm2=%s" % (bool(r1), bool(r2))])
else:
    ids = sorted(set(r1) | set(r2))
    for i in ids:
        x, y = r1.get(i), r2.get(i)
        if x is None or y is None:
            g1_ok = False
            g1_ev.append("%s: missing on %s" % (i, a1 if x is None else a2))
            continue
        same = (x.get("content_sha256") == y.get("content_sha256"))
        lp = "-"
        if x.get("logprob_sha256") and y.get("logprob_sha256"):
            lp = ("lp-match" if x["logprob_sha256"] == y["logprob_sha256"]
                  else "LP-DIFF")
        g1_ev.append("%s: %s sha1=%s.. sha2=%s.. %s" % (
            i, "AGREE" if same else "DIFFER",
            (x.get("content_sha256") or "")[:12],
            (y.get("content_sha256") or "")[:12], lp))
        if not same:
            g1_ok = False
    gate("accuracy: greedy corpus + needle 3 arms - both-arms agreement "
         "(anomaly arm judged by agreement, not must-PASS)", g1_ok, g1_ev)
    code_ev = []
    for i in ids:
        if not i.startswith("needle"):
            continue
        c1 = r1.get(i, {}).get("needle_code_found")
        c2 = r2.get(i, {}).get("needle_code_found")
        code_ev.append("%s: code %s=%s %s=%s" % (i, a1, c1, a2, c2))
    lines.append("[INFO] needle code presence:")
    for e in code_ev:
        lines.append("    %s" % e)

# --- gate 2: mechanism (CPU fallback gone -> fused kernel runs on SYCL)
def fb_summary(arm):
    p = "%s/%s/fallback/summary.txt" % (out, arm)
    if not os.path.exists(p):
        return None
    d = {}
    with open(p, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"(\w+)=(-?\d+)", line.strip())
            if m:
                d[m.group(1)] = int(m.group(2))
    return d
f1, f2 = fb_summary(a1), fb_summary(a2)
if not f1 or not f2:
    gate("mechanism: fallback summary missing", False,
         ["arm1=%s arm2=%s" % (f1, f2)])
else:
    keys = ("topk_fallback", "topk_exec")
    if all(k in f for f in (f1, f2) for k in keys):
        # v3.1 (S-06 note 1 / S-07 F-02): CPU fallback decision lines
        # (supports_op ... TOP_K_MASK ... -> false) must go >0 -> 0 AND
        # fused execution lines (call ggml_sycl_op_top_k_mask:) 0 -> >0.
        fb1, fb2 = f1["topk_fallback"], f2["topk_fallback"]
        ex1, ex2 = f1["topk_exec"], f2["topk_exec"]
        ok = fb1 > 0 and fb2 == 0 and ex1 == 0 and ex2 > 0
        gate("mechanism: CPU fallback lines %s=%d -> %s=%d (expect >0 -> 0); "
             "fused SYCL executions %s=%d -> %s=%d (expect 0 -> >0)"
             % (a1, fb1, a2, fb2, a1, ex1, a2, ex2), ok,
             ["topk_hits %s=%d %s=%d (line-shape diagnostic only, never a gate "
              "input: matches -> false decision lines too)"
              % (a1, f1.get("topk_hits", -1), a2, f2.get("topk_hits", -1)),
              "sycl_op_calls %s=%d %s=%d (workload identity check)"
              % (a1, f1.get("sycl_op_calls", -1), a2, f2.get("sycl_op_calls", -1)),
              "op histograms: %s/%s/fallback/op_histogram.txt vs %s" %
              (out, a1, out + "/" + a2 + "/fallback/op_histogram.txt")])
    else:
        gate("mechanism: NOT EVALUABLE - fallback summary.txt lacks "
             "topk_fallback/topk_exec (pre-v3.1 harness output)", False,
             ["re-extract manually from <arm>/fallback/server.log.gz: "
              "zgrep -c 'op->op=TOP_K_MASK.*-> false' (expect >0 -> 0) and "
              "zgrep -c 'call ggml_sycl_op_top_k_mask:' (expect 0 -> >0)"])

# --- gate 3: session total time not worse
def session_total(arm):
    p = "%s/%s/session/session_summary.txt" % (out, arm)
    if not os.path.exists(p):
        return None
    with open(p, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"TOTAL_SESSION wall_s=([\d.]+) n_requests=(\d+)",
                         line)
            if m:
                return float(m.group(1)), int(m.group(2))
    return None
t1, t2 = session_total(a1), session_total(a2)
if not t1 or not t2:
    gate("speed: session summary missing", False,
         ["arm1=%s arm2=%s" % (t1, t2)])
else:
    pct = (t2[0] - t1[0]) / t1[0] * 100.0
    gate("speed: session total time %.1fs -> %.1fs (%+.2f%%, limit %+.1f%%)"
         % (t1[0], t2[0], pct, worse_limit), pct <= worse_limit,
         ["includes initial prefill + >=2 incremental prefills + decode; "
          "per-step table + acceptance/mean len in */session/"
          "session_summary.txt (unnamed tok/s comparison is invalid "
          "per premise-sheet)"])

# --- capacity: VRAM slope per ub level
def slopes(arm):
    res = {}
    vdir = "%s/%s/vram" % (out, arm)
    if not os.path.isdir(vdir):
        return None
    for lvl in sorted(os.listdir(vdir)):
        p = os.path.join(vdir, lvl, "slope.txt")
        if os.path.exists(p):
            with open(p, encoding="utf-8") as f:
                m = re.search(r"slope_kib_per_token=([\d.NA-]+)", f.read())
            if m and m.group(1) != "NA":
                res[lvl] = float(m.group(1))
    return res or None
s1, s2 = slopes(a1), slopes(a2)
if not s1 or not s2:
    gate("capacity: VRAM slopes missing", False,
         ["arm1=%s arm2=%s" % (s1, s2)])
else:
    ev, cap_ok = [], True
    for lvl in sorted(set(s1) | set(s2)):
        v1, v2 = s1.get(lvl), s2.get(lvl)
        if v1 is None or v2 is None:
            cap_ok = False
            ev.append("%s: missing on one arm" % lvl)
            continue
        d = v2 - v1
        flag = "  <== MOVED (sel-mask side; separate-report trigger)" \
            if abs(d) > slope_warn else ""
        if abs(d) > slope_warn:
            cap_ok = False
        ev.append("%s: %.2f -> %.2f KiB/token  delta=%+.2f%s"
                  % (lvl, v1, v2, d, flag))
    gate("capacity: VRAM slope unchanged within %.1f KiB/token "
         "(expected unchanged; moved => sel-mask cut-out report)"
         % slope_warn, cap_ok, ev)

lines.append("")
lines.append("compare exit: %s (%d non-PASS gate(s))"
             % ("PASS" if fails == 0 else "REVIEW", fails))
text = "\n".join(lines) + "\n"
with open(os.path.join(cmp_out, "verdict.txt"), "w") as f:
    f.write(text)
print(text, end="")
sys.exit(1 if fails else 0)
PY_CMP

    cat > "$TOOLS/gate3.py" <<'PY_G3'
# gate3.py OUT ARM1 ARM2 [WORSE_LIMIT_PCT] [VERDICT_DIR]   (R4, packet-004)
# Standalone session total-time gate - the interface future packets wire in.
# Parsing and tolerance logic are identical to compare.py gate3 (canonical
# v3.1 L622-645): input = the line
#     TOTAL_SESSION wall_s=([\d.]+) n_requests=(\d+)
# in <OUT>/<ARM>/session/session_summary.txt; output = one [PASS|FAIL] line
# on stdout (also written to <VERDICT_DIR>/gate3_verdict.txt when given);
# exit 0 iff pct <= WORSE_LIMIT_PCT (default 2.0, same as v3.1).
# NOTE (D5): this measures session TOTAL TIME only. Output determinism is
# not part of any gate in packet-004 (>=62k run-to-run nondeterminism is
# out of scope; content shas are recorded raw in requests.jsonl).
import os, re, sys
out, a1, a2 = sys.argv[1], sys.argv[2], sys.argv[3]
worse = float(sys.argv[4]) if len(sys.argv) > 4 else 2.0
vdir = sys.argv[5] if len(sys.argv) > 5 else None

def session_total(arm):
    p = "%s/%s/session/session_summary.txt" % (out, arm)
    if not os.path.exists(p):
        return None
    with open(p, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"TOTAL_SESSION wall_s=([\d.]+) n_requests=(\d+)",
                         line)
            if m:
                return float(m.group(1)), int(m.group(2))
    return None

t1, t2 = session_total(a1), session_total(a2)
if not t1 or not t2:
    text = "[FAIL] gate3 session total time: summary missing (%s=%s %s=%s)\n" \
           % (a1, bool(t1), a2, bool(t2))
    rc = 1
else:
    pct = (t2[0] - t1[0]) / t1[0] * 100.0
    tag = "PASS" if pct <= worse else "FAIL"
    rc = 0 if tag == "PASS" else 1
    text = ("[%s] gate3 session total time %.1fs -> %.1fs (%+.2f%%, limit "
            "%+.1f%%) n_requests=%d/%d\n"
            "    includes initial prefill + incremental prefills + decode; "
            "per-step table + acceptance/mean len in */session/"
            "session_summary.txt (unnamed tok/s comparison is invalid per "
            "premise-sheet)\n" % (tag, t1[0], t2[0], pct, worse, t1[1], t2[1]))
if vdir:
    os.makedirs(vdir, exist_ok=True)
    with open(os.path.join(vdir, "gate3_verdict.txt"), "w") as f:
        f.write(text)
print(text, end="")
sys.exit(rc)
PY_G3

    for p in "$TOOLS"/*.py; do
        python3 -m py_compile "$p" || die "py_compile failed: $p"
    done
}

# --- common: conditions header (hard gate 3: measurement conditions) ------
conditions() {
    _ub=$1
    _extra=$2
    mkdir -p "$RUNDIR/$_extra"
    {
        echo "== measurement conditions (premise-sheet v1 hard gate 3) =="
        echo "arm=$ARM phase=$_extra ub=$_ub"
        echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "model=$MODEL"
        echo "drafter=$DRAFTER"
        echo "bin=$BIN bin_sha=$( (sha256sum "$BIN" 2>/dev/null || cksum "$BIN") | cut -d' ' -f1)"
        echo "build_mode=$BUILD_MODE notes=$ARM_NOTES"
        if git rev-parse --abbrev-ref HEAD >/dev/null 2>&1; then
            echo "git=$(git rev-parse --abbrev-ref HEAD)@$(git rev-parse --short HEAD)"
        fi
        echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $_ub -c $CTX"
        echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192"
        echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99)"
        echo "env=GGML_SYCL_SPARSE_FA=$GGML_SYCL_SPARSE_FA GGML_SYCL_FA_DPAS_SG8=$GGML_SYCL_FA_DPAS_SG8 GGML_SYCL_SPARSE_FA_PREFILL=$GGML_SYCL_SPARSE_FA_PREFILL GGML_SYCL_FA_ONEDNN=$GGML_SYCL_FA_ONEDNN GGML_SYCL_DPAS_GEMM=$GGML_SYCL_DPAS_GEMM LLAMA_SERVER_SLOTS_DEBUG=$LLAMA_SERVER_SLOTS_DEBUG LLAMA_DFLASH_DEV=$LLAMA_DFLASH_DEV ZES_ENABLE_SYSMAN=$ZES_ENABLE_SYSMAN"
        echo "env8_note=(R2/D3) 8 production vars incl. ZES_ENABLE_SYSMAN (sheet v1 record completion, owner 2026-12-16). PROD-DIFF vs packet-003 series: those ran env 7 (ZES off in measurement windows; S3-06/S3-08 reservation)"
    } > "$RUNDIR/$_extra/conditions.txt"
    echo "conditions -> $RUNDIR/$_extra/conditions.txt"
}

preflight() {
    command -v python3 >/dev/null 2>&1 || die "python3 not found"
    command -v curl >/dev/null 2>&1 || die "curl not found"
    [ -x "$BIN" ] || die "llama-server not executable: $BIN"
    [ -f "$MODEL" ] || die "target model not found: $MODEL"
    [ -f "$DRAFTER" ] || die "drafter GGUF not found: $DRAFTER"
    # hard guard inherited from run-solid-smoke-v2.sh (production protection)
    if pgrep -x llama-server >/dev/null 2>&1; then
        die "a llama-server is already running - stop production first (VRAM)"
    fi
    mkdir -p "$RUNDIR"
    [ -f "$OUT/fixtures/greedy-a.txt" ] || {
        mkdir -p "$OUT/fixtures"
        OUT="$OUT/fixtures" SESSION_APPENDS="$SESSION_APPENDS" \
            NEEDLE_CODE="$NEEDLE_CODE" \
            python3 "$TOOLS/fixtures.py" || die "fixture generation failed"
    }
}

start_server() {
    _ub=$1
    _debug=$2
    _dir=$3
    SRV_LOG=$RUNDIR/$_dir/server.log
    mkdir -p "$RUNDIR/$_dir"
    say "starting server (production shape, ub=$_ub debug=$_debug)"
    SRV_ENV=""
    [ "$_debug" = debug ] && SRV_ENV="env GGML_SYCL_DEBUG=1"
    # shellcheck disable=SC2086
    $SRV_ENV "$BIN" -m "$MODEL" -md "$DRAFTER" \
        --spec-type draft-dflash --spec-draft-n-max 3 \
        --spec-draft-n-ubatch 256 -devd SYCL0 -ngld 99 \
        -ngl 99 -sm tensor -ts 6,4 \
        -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 \
        -b 4096 -ub "$_ub" -c "$CTX" \
        --ctx-checkpoints 4 --checkpoint-min-step 8192 \
        --jinja --host 127.0.0.1 --port "$PORT" \
        > "$SRV_LOG" 2>&1 &
    SRV_PID=$!
    i=0
    while [ "$i" -lt 360 ]; do
        if curl -s "http://127.0.0.1:$PORT/health" 2>/dev/null | grep -q '"status":"ok"'; then
            say "server healthy"
            return 0
        fi
        kill -0 "$SRV_PID" 2>/dev/null || { tail -30 "$SRV_LOG"; die "server exited during load"; }
        sleep 2
        i=$((i + 1))
    done
    tail -30 "$SRV_LOG"
    die "server not healthy after ~12 min"
}

stop_server() {
    if [ -n "$SRV_PID" ]; then
        kill "$SRV_PID" 2>/dev/null
        wait "$SRV_PID" 2>/dev/null
        SRV_PID=""
        say "server stopped"
    fi
}

# --- phases ---------------------------------------------------------------
phase_accuracy() {
    say "=== accuracy phase (greedy corpus + needle 3 arms; D5: first) ==="
    conditions 2048 accuracy
    start_server 2048 plain accuracy
    REC="$RUNDIR/accuracy/requests.jsonl"
    for g in greedy-a greedy-b greedy-c; do
        PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$TOOLS/ask.py" \
            "$g" chat "$OUT/fixtures/$g.txt" 64 false 1234 1
    done
    for n in needle-early-short needle-late-long needle-early-long; do
        PORT="$PORT" REC="$REC" NEEDLE_CODE="$NEEDLE_CODE" \
            python3 "$TOOLS/ask.py" \
            "$n" chat "$OUT/fixtures/$n.txt" 24 false 1234 1 ||
            say "($n request failed - recorded; anomaly arm is agreement-judged)"
    done
    stop_server
    python3 "$TOOLS/summarize.py" accuracy "$REC" \
        "$RUNDIR/accuracy/summary.txt"
    grep -c -E "GGML_ASSERT|UR_RESULT_ERROR" "$SRV_LOG" 2>/dev/null |
        sed 's/^/assert\/UR error lines: /' |
        tee -a "$RUNDIR/accuracy/summary.txt" || true
    say "needle early-long is the known anomaly zone: judged by BOTH-ARMS AGREEMENT in compare, not must-PASS (R1)"
}

phase_fallback() {
    say "=== fallback phase (separate run, GGML_SYCL_DEBUG=1; D4) ==="
    conditions 2048 fallback
    start_server 2048 debug fallback
    REC="$RUNDIR/fallback/requests.jsonl"
    PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$TOOLS/ask.py" \
        fb-short chat "$OUT/fixtures/fb-short.txt" 24 false 1234 0
    PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$TOOLS/ask.py" \
        fb-append chat "$OUT/fixtures/fb-append.txt" 24 false 1234 0
    stop_server   # flush log before extraction
    {
        echo "workload: fb-short (pp ~2k + 24 tok) then fb-append (pp ~6k + 24 tok), cache_prompt=false, GGML_SYCL_DEBUG=1"
    } > "$RUNDIR/fallback/workload.txt"
    grep -oE '\[SYCL\]\[OP\] call [A-Za-z0-9_]+' "$SRV_LOG" |
        awk '{print $3}' | sort | uniq -c | sort -rn \
        > "$RUNDIR/fallback/op_histogram.txt"
    topk=$(grep -c -E "$FB_GREP" "$SRV_LOG" 2>/dev/null || true)
    topk_exec=$(grep -c 'call ggml_sycl_op_top_k_mask:' "$SRV_LOG" 2>/dev/null || true)
    topk_fb=$(grep -c 'op->op=TOP_K_MASK.*-> false' "$SRV_LOG" 2>/dev/null || true)
    calls=$(grep -c '\[SYCL\]\[OP\] call' "$SRV_LOG" 2>/dev/null || true)
    grep -in 'fallback' "$SRV_LOG" | head -50 > "$RUNDIR/fallback/keyword_fallback.txt" 2>/dev/null || true
    {
        echo "topk_hits=$topk"
        echo "topk_exec=$topk_exec"
        echo "topk_fallback=$topk_fb"
        echo "sycl_op_calls=$calls"
    } > "$RUNDIR/fallback/summary.txt"
    say "top_k_mask SYCL-op lines: $topk ; total [SYCL][OP] calls: $calls"
    say "expected: baseline topk_fallback>0 & topk_exec=0 (CPU fallback); after topk_fallback=0 & topk_exec>0 (fused kernel); topk_hits is diagnostic only (v3.1)"
}

phase_session() {
    say "=== session phase (initial prefill + >=2 appends + decode) ==="
    conditions 2048 session
    start_server 2048 plain session
    REC="$RUNDIR/session/requests.jsonl"
    SNAP="$RUNDIR/session/acceptance_snapshots.tsv"
    : > "$SNAP"
    PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$TOOLS/ask.py" \
        step0 chat "$OUT/fixtures/session-step0.txt" 128 omit 1234 0 ||
        die "session step0 failed"
    python3 "$TOOLS/summarize.py" acc-snap "$SRV_LOG" "$SNAP" step0
    k=1
    while [ "$k" -le "$SESSION_APPENDS" ]; do
        PORT="$PORT" REC="$REC" NEEDLE_CODE="" python3 "$TOOLS/ask.py" \
            "step$k" chat "$OUT/fixtures/session-step$k.txt" 128 omit 1234 0 ||
            die "session step$k failed"
        python3 "$TOOLS/summarize.py" acc-snap "$SRV_LOG" "$SNAP" "step$k"
        k=$((k + 1))
    done
    stop_server
    grep 'draft acceptance' "$SRV_LOG" > "$RUNDIR/session/acceptance_lines.txt" 2>/dev/null || true
    python3 "$TOOLS/summarize.py" session "$REC" "$SNAP" \
        "$RUNDIR/session/session_summary.txt"
    # R3 (packet-004 work2 raw evidence, appended AFTER summarize so the
    # TOTAL_SESSION line keeps its machine-readable shape at write time):
    # checkpoint events at production verbosity (v=3) are only the WRN-level
    # ones (create/evict traces are SRV/SLT_TRC and not emitted); capture
    # whatever matches so the count itself is the raw fact (0 allowed - the
    # --ctx-checkpoints 4 --checkpoint-min-step 8192 config is on conditions).
    grep -in 'checkpoint' "$SRV_LOG" > "$RUNDIR/session/checkpoint_events.txt" 2>/dev/null || true
    echo "checkpoint_event_lines=$(grep -c '' "$RUNDIR/session/checkpoint_events.txt" 2>/dev/null || echo 0)" \
        >> "$RUNDIR/session/session_summary.txt"
    ( cd "$OUT/fixtures" && sha256sum session-step*.txt ) \
        > "$RUNDIR/session/fixture_shas.txt" 2>/dev/null || true
    say "cache_n column is the incremental-prefill (KV reuse) evidence; acceptance/mean len are per-step deltas"
}

vram_sample() {  # vram_sample DIR LABEL -> appends TSV row, echoes used bytes
    _dir=$1
    _label=$2
    if [ -n "$VRAM_CMD" ]; then
        _val=$($VRAM_CMD 2>/dev/null | grep -oE '[0-9]+' | tail -1)
        _tot=-1
    else
        _l0=$(python3 "$TOOLS/l0_vram.py" 2>/dev/null | tail -1)
        case "$_l0" in
            OK\ used=*)
                _val=$(echo "$_l0" | sed -E 's/OK used=([0-9]+) total=([0-9]+)/\1/')
                _tot=$(echo "$_l0" | sed -E 's/OK used=([0-9]+) total=([0-9]+)/\2/')
                ;;
            *) _val="" ;;
        esac
        python3 "$TOOLS/l0_vram.py" > "$RUNDIR/$_dir/vram_l0_audit.txt" 2>&1
    fi
    [ -n "$_val" ] || { echo "VRAM sample failed for $_label" >> "$RUNDIR/$_dir/vram_samples.tsv"; return 1; }
    printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$_label" "$_val" "$_tot" \
        >> "$RUNDIR/$_dir/vram_samples.tsv"
    echo "$_val"
}

phase_vram_level() {  # phase_vram_level UB
    _ub=$1
    _dir=vram/ub$_ub
    mkdir -p "$RUNDIR/$_dir"
    conditions "$_ub" "$_dir"
    say "--- VRAM level ub=$_ub (load-start sample) ---"
    printf 'epoch\tlabel\tused_bytes\ttotal_bytes\n' > "$RUNDIR/$_dir/vram_samples.tsv"
    : > "$RUNDIR/$_dir/probes.jsonl"
    _used=$(vram_sample "$_dir" pre_load) || die "VRAM sampler unusable at ub=$_ub - set VRAM_CMD to the host sampler (e.g. previous-campaign sysman_sampler)"
    say "VRAM at load start: $_used bytes"
    start_server "$_ub" plain "$_dir"
    _used=$(vram_sample "$_dir" loaded) || say "warn: post-load sample failed"
    say "VRAM after load: $_used bytes"
    for p in $VRAM_PROBES; do
        _f="$RUNDIR/$_dir/probe-$p.txt"
        python3 - "$_f" "$p" <<'PY_PROBE'
import sys
# ~16 tokens/line filler (same as v2); probe target = approximate tokens
out, tokens = sys.argv[1], int(sys.argv[2])
n_lines = max(1, int(tokens / 15.5))
with open(out, "w") as w:
    for i in range(n_lines):
        w.write("Probe line %05d: the warehouse ledger lists crates, "
                "barrels, and pallets moved between the depots.\n" % i)
PY_PROBE
        REC="$RUNDIR/$_dir/probes.jsonl" PORT="$PORT" NEEDLE_CODE="" \
            python3 "$TOOLS/ask.py" "probe-$p" comp "$_f" 1 false 1234 0 ||
            die "probe $p failed at ub=$_ub"
        _used=$(vram_sample "$_dir" "probe_$p") || say "warn: probe sample failed"
        python3 - "$RUNDIR/$_dir/probes.jsonl" "$_used" <<'PY_PATCH'
import json, sys
path, used = sys.argv[1], int(sys.argv[2])
lines = [json.loads(x) for x in open(path) if x.strip()]
if lines:
    lines[-1]["vram_used"] = used
    with open(path, "w") as f:
        for l in lines:
            f.write(json.dumps(l) + "\n")
PY_PATCH
    done
    stop_server
    sleep 5   # let device memory teardown settle before the load-end sample
    _used=$(vram_sample "$_dir" post_stop) || say "warn: post-stop sample failed (R5: load-end evidence)"
    say "VRAM after stop: $_used bytes (should return near pre_load)"
    python3 "$TOOLS/slope.py" "$RUNDIR/$_dir/probes.jsonl" "$RUNDIR/$_dir/slope.txt"
}

phase_vram() {
    say "=== vram phase (slope KiB/token at ub: $VRAM_UBS; R5: VRAM at every load start/end) ==="
    for u in $VRAM_UBS; do
        phase_vram_level "$u"
    done
}

cmd_compare() {
    _base=${BASE_OUT:-$OUT}
    _after=${AFTER_OUT:-$OUT}
    _a1=${ARM1:-baseline}
    _a2=${ARM2:-after}
    _out=${CMP_OUT:-$OUT/compare}
    say "compare $_base/$_a1 vs $_after/$_a2 -> $_out (offline, no GPU)"
    [ "$_base" = "$_after" ] || {
        # merge missing subtree: inputs may live in different OUT roots
        die "single OUT tree expected (BASE_OUT must equal AFTER_OUT; run both arms with the same OUT)"
    }
    python3 "$TOOLS/compare.py" \
        "$_base" "$_a1" "$_a2" "$_out" "$WORSE_LIMIT_PCT" "$SLOPE_WARN_KIB"
}

cmd_gate3() {
    # R4: session-total-time gate between two run dirs (offline, no GPU).
    # Defaults match the standing replay2 pair; override BASE_OUT/AFTER_OUT/
    # ARM1/ARM2/WORSE_LIMIT_PCT/CMP_OUT as needed. Exit 0 iff pct <= limit.
    _base=${BASE_OUT:-$OUT}
    _after=${AFTER_OUT:-$OUT}
    _a1=${ARM1:-replay_r1}
    _a2=${ARM2:-replay_r2}
    _out=${CMP_OUT:-$OUT}
    say "gate3 $_base/$_a1 vs $_after/$_a2 limit=$WORSE_LIMIT_PCT (offline, no GPU)"
    python3 "$TOOLS/gate3.py" "$_base" "$_a1" "$_a2" "$WORSE_LIMIT_PCT" "$_out"
}

cmd_selftest() {
    say "selftest (no GPU, no llama-server)"
    command -v python3 >/dev/null || die "python3 required"
    write_tools
    _tmp=${SELFTEST_TMP:-/tmp/opencode/v3-selftest-$$}
    mkdir -p "$_tmp/fixtures"
    OUT="$_tmp/fixtures" SESSION_APPENDS="$SESSION_APPENDS" \
        NEEDLE_CODE="$NEEDLE_CODE" python3 "$TOOLS/fixtures.py" ||
        die "fixtures selftest failed"
    ls -l "$_tmp/fixtures" | head -20
    # synthetic two-arm tree -> compare must run and judge
    for arm in baseline after; do
        for ph in accuracy fallback session; do
            mkdir -p "$_tmp/tree/$arm/$ph"
        done
        mkdir -p "$_tmp/tree/$arm/vram/ub2048"
    done
    for arm in baseline after; do
        for id in greedy-a greedy-b greedy-c needle-early-short needle-late-long needle-early-long; do
            echo "{\"id\":\"$id\",\"content_sha256\":\"deadbeef$id\",\"logprob_sha256\":null,\"needle_code_found\":true,\"wall_s\":1.5,\"prompt_tokens\":100,\"completion_tokens\":24}" >> "$_tmp/tree/$arm/accuracy/requests.jsonl"
        done
        if [ "$arm" = baseline ]; then
            # realistic v3.1 shape: a correct baseline HAS topk_hits > 0
            # (the -> false decision lines) but no fused executions
            { echo "topk_hits=5"; echo "topk_exec=0"; echo "topk_fallback=3";
              echo "sycl_op_calls=1234"; } > "$_tmp/tree/$arm/fallback/summary.txt"
            echo "TOTAL_SESSION wall_s=100.000 n_requests=4" > "$_tmp/tree/$arm/session/session_summary.txt"
            echo "slope_kib_per_token=42.6000 n=3 r2=0.99" > "$_tmp/tree/$arm/vram/ub2048/slope.txt"
        else
            { echo "topk_hits=12"; echo "topk_exec=3"; echo "topk_fallback=0";
              echo "sycl_op_calls=1234"; } > "$_tmp/tree/$arm/fallback/summary.txt"
            echo "TOTAL_SESSION wall_s=101.000 n_requests=4" > "$_tmp/tree/$arm/session/session_summary.txt"
            echo "slope_kib_per_token=42.5800 n=3 r2=0.99" > "$_tmp/tree/$arm/vram/ub2048/slope.txt"
        fi
    done
    python3 "$TOOLS/compare.py" "$_tmp/tree" baseline after "$_tmp/tree/compare" 2.0 1.0
    _rc=$?
    echo "compare selftest exit=$_rc (expect 0)"
    [ "$_rc" -eq 0 ] || die "synthetic compare failed"
    # R5: gate3 standalone interface, both sides of the tolerance line
    python3 "$TOOLS/gate3.py" "$_tmp/tree" baseline after 2.0 \
        "$_tmp/tree/gate3pass" || die "gate3 selftest PASS-side failed"
    echo "gate3 PASS-side OK (100.0 -> 101.0 = +1.00% <= 2.0%)"
    _rc=0
    python3 "$TOOLS/gate3.py" "$_tmp/tree" baseline after 0.5 \
        "$_tmp/tree/gate3fail" || _rc=$?
    echo "gate3 FAIL-side exit=$_rc (expect 1 = +1.00% > 0.5%)"
    [ "$_rc" -eq 1 ] || die "gate3 selftest FAIL-side failed (rc=$_rc)"
    # sampler probe: allowed to fail off-host, but must fail cleanly
    python3 "$TOOLS/l0_vram.py" || say "info: built-in L0 sampler unavailable here (expected off the Arc host; VRAM_CMD covers S-05)"
    echo "SELFTEST OK (tree left at $_tmp)"
}

usage() {
    cat <<'USAGE'
usage: sh run-topk-mask-v3.sh <command>
commands:
  accuracy  greedy fixed corpus + needle 3 arms (production shape, ub 2048)
  fallback  GGML_SYCL_DEBUG=1 run; [SYCL][OP] histogram + top_k_mask hits (D4)
  session   initial prefill + >=2 incremental appends + decode; acceptance/
            mean len per step (premise-sheet rule)
  vram      VRAM slope at ub 2048/1024/512 x probe lengths (R5 sampling)
  all       accuracy -> fallback -> session -> vram (D5 order)
  compare   offline both-arms gate verdict (BASE_OUT/AFTER_OUT/ARM1/ARM2)
  gate3     offline session total-time gate, replay_r1 vs replay_r2 by
            default (BASE_OUT/AFTER_OUT/ARM1/ARM2/WORSE_LIMIT_PCT/CMP_OUT);
            machine-readable interface for future packet gates (R4)
  selftest  static checks; never touches the GPU
USAGE
}

CMD=${1:-}
case "$CMD" in
    help|-h|"") usage; exit 0 ;;
esac
write_tools
case "$CMD" in
    accuracy) preflight; phase_accuracy ;;
    fallback) preflight; phase_fallback ;;
    session)  preflight; phase_session ;;
    vram)     preflight; phase_vram ;;
    all)      preflight; phase_accuracy; phase_fallback; phase_session; phase_vram ;;
    compare)  cmd_compare ;;
    gate3)    cmd_gate3 ;;
    selftest) cmd_selftest ;;
    *) usage; die "unknown command: $CMD" ;;
esac
