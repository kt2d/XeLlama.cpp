#!/usr/bin/env python3
# TASK-B-005 / Gate B — D1 cell config-identity check (DESIGN r1 §10).
# Diffs a llama-bench -o json output against the predeclared expected config
# face (§6.3 + per-cell -ts/-p/-n/-d/-r). Any diff in
# -sm/-ts/-dev/-fa/-ctk/-ctv/-b/-ub/ctx/-r (and n_threads face) => window invalid.
import json, sys

f, ts, p, n, d, r = sys.argv[1:7]
p, n, d, r = int(p), int(n), int(d), int(r)
ta, tb = [float(x) for x in ts.split('/')]
ratio = ta / (ta + tb)
try:
    rows = json.load(open(f))
except Exception as e:
    print(f"CONFIG_CHECK {f} FAIL unparseable: {e}")
    sys.exit(1)
if not isinstance(rows, list) or not rows:
    print(f"CONFIG_CHECK {f} FAIL empty")
    sys.exit(1)
ok = True
msgs = []
def chk(k, exp):
    global ok
    got = rows[0].get(k)
    if got != exp:
        ok = False
        msgs.append(f"{k}: got {got!r} want {exp!r}")
chk("model_filename", "/mnt/nvme/llama.cpp/models/MTP/Qwen3.8-27B-UD-Q4_K_XL.gguf")
chk("n_batch", 4096)          # -b
chk("n_ubatch", 2048)         # -ub
chk("n_threads", 6)           # recorded implicit face
chk("poll", 50)
chk("n_gpu_layers", 99)       # -ngl
chk("split_mode", "tensor")   # -sm
chk("devices", "SYCL0/SYCL1") # -dev
chk("flash_attn", 1)          # -fa on
chk("type_k", "q8_0")         # -ctk
chk("type_v", "q5_1")         # -ctv
chk("main_gpu", 0)
chk("no_kv_offload", False)
chk("repack", True)
chk("n_prompt", p)
chk("n_gen", n)
chk("n_depth", d)             # ctx-tier face
ts_s = str(rows[0].get("tensor_split", ""))
try:
    a, b = [float(x) for x in ts_s.split('/')]
    if abs(a / (a + b) - ratio) > 1e-3:
        ok = False
        msgs.append(f"tensor_split: got {ts_s!r} want {ts}")
except Exception:
    ok = False
    msgs.append(f"tensor_split unparseable: {ts_s!r}")
smp = rows[0].get("samples_ts") or rows[0].get("samples_ns") or []
if len(smp) != r:
    ok = False
    msgs.append(f"reps: samples={len(smp)} want -r {r}")
print(f"CONFIG_CHECK {f} {'PASS' if ok else 'FAIL: ' + '; '.join(msgs)}")
sys.exit(0 if ok else 1)
