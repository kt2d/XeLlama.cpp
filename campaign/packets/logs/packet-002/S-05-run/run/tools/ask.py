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
