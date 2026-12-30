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
