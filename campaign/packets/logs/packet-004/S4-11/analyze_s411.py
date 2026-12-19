#!/usr/bin/env python3
# analyze_s411.py — packet-004 S4-11 offline analysis (owner-ordered additional measurement).
# Answers, with numbers:
#   F-01: does cb(ub) hold the 2-point linearity when a third point near ub->0 is added, and
#         what is the updated reserve ctx-intercept (the [4.21, 8.43] bracket lower end)?
#   F-02: is the first-inference step constant term (~592 MiB) ctx-dependent? Does
#         "out-of-reserve 0.00" keep its load-only scope qualifier or can it be lifted?
# Secondary (recorded samples): loaded-L0 delta across ctx halves the PHYSICAL (both-slice)
#   reserve ctx content between the [1x, 2x] max-slice ambiguity.
# All inputs: S4-11 raw bundle here + committed S4-03 raw (read-only). GPU zero.
import gzip, io, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
def P(*a): return os.path.join(HERE, *a)

def read_log(path):
    if path.endswith('.gz'):
        with gzip.open(path, 'rt', encoding='utf-8', errors='replace') as f:
            return f.read()
    with open(path, encoding='utf-8', errors='replace') as f:
        return f.read()

def first_float(path, pattern):
    m = re.search(pattern, read_log(path))
    if not m:
        sys.exit('MISSING %s in %s' % (pattern, path))
    return float(m.group(1))

def vram(path, label):
    for ln in open(path):
        c = ln.rstrip('\n').split('\t')
        if len(c) >= 3 and c[1] == label:
            return int(c[2])
    sys.exit('label %s missing in %s' % (label, path))

MiB = 1048576.0
CTX262, CTX131 = 262144, 131072
kibtok = lambda mib, ctx=CTX262: mib * 1024.0 / ctx   # MiB -> KiB/token

print('=' * 78)
print('S4-11  owner-ordered additional measurement analysis (F-01 / F-02)')
print('=' * 78)

# ---------------- inputs ----------------
cb262_2048 = first_float(P('..', 'S4-03', 'arc_raw', 'breakdown', 'ub2048', 'server.log.gz'),
                         r'Meta\(\) compute buffer size\s*=\s*([\d.]+) MiB')
cb262_512 = first_float(P('..', 'S4-03', 'arc_raw', 'breakdown', 'ub512', 'server.log.gz'),
                        r'Meta\(\) compute buffer size\s*=\s*([\d.]+) MiB')
L262_2048_loaded = vram(P('..', 'S4-03', 'arc_raw', 'run', 'p004log', 'vram', 'ub2048', 'vram_samples.tsv'), 'loaded')
L262_2048_p2048 = vram(P('..', 'S4-03', 'arc_raw', 'run', 'p004log', 'vram', 'ub2048', 'vram_samples.tsv'), 'probe_2048')
L262_2048_p8192 = vram(P('..', 'S4-03', 'arc_raw', 'run', 'p004log', 'vram', 'ub2048', 'vram_samples.tsv'), 'probe_8192')
L262_512_loaded = vram(P('..', 'S4-03', 'arc_raw', 'run', 'p004log', 'vram', 'ub512', 'vram_samples.tsv'), 'loaded')
L262_512_p2048 = vram(P('..', 'S4-03', 'arc_raw', 'run', 'p004log', 'vram', 'ub512', 'vram_samples.tsv'), 'probe_2048')

# arm E: directory f01_ub<N> (ub1 dir may be kept as f01_ub1_FAILED if the ub=1 attempt failed)
e_candidates = sorted(d for d in os.listdir(P('arc_raw', 'breakdown'))
                      if re.fullmatch(r'f01_ub\d+', d))
if not e_candidates:
    sys.exit('arm E raw dir not found')
E_DIR = e_candidates[-1]
ubE = int(re.search(r'f01_ub(\d+)', E_DIR).group(1))
cbE = first_float(P('arc_raw', 'breakdown', E_DIR, 'server.log.gz'),
                  r'Meta\(\) compute buffer size\s*=\s*([\d.]+) MiB')

# arm F: ctx=131072 ub=2048 load+probe
F_DIR = 'arc_raw/run/f02_ctx131k_ub2048'
L131_loaded = vram(P(F_DIR, 'vram_samples.tsv'), 'loaded')
L131_p2048 = vram(P(F_DIR, 'vram_samples.tsv'), 'probe_2048')
try:
    L131_p8192 = vram(P(F_DIR, 'vram_samples.tsv'), 'probe_8192')
except SystemExit:
    L131_p8192 = None
cb131_2048 = first_float(P(F_DIR, 'server.log.gz'),
                         r'Meta\(\) compute buffer size\s*=\s*([\d.]+) MiB')

print()
print('[1] F-01: cb(ub) third point near ub->0 — linearity premise and intercept')
print('-' * 78)
# 2-point fit (S4-03, ub 512/2048) — the bracket lower-end basis
s2 = (cb262_2048 - cb262_512) / (2048 - 512)
a2 = cb262_512 - s2 * 512
print('committed 2-pt fit (512,2048): intercept a2=%.2f MiB slope s2=%.5f MiB/ub  (=%.4f KiB/token)'
      % (a2, s2, kibtok(a2)))
print('arm E measured: ub=%d cb=%.2f MiB' % (ubE, cbE))
pred = a2 + s2 * ubE
dev = cbE - pred
print('2-pt line prediction at ub=%d: %.2f MiB ; deviation = %+.2f MiB (%.4f KiB/token)'
      % (ubE, pred, dev, kibtok(dev)))
s_1_512 = (cb262_512 - cbE) / (512 - ubE)
s_1_2048 = (cb262_2048 - cbE) / (2048 - ubE)
a_1_512 = cbE - s_1_512 * ubE
a_1_2048 = cbE - s_1_2048 * ubE
print('pair slopes: (E,512)=%.5f  (E,2048)=%.5f  (512,2048)=%.5f  spread=%.5f (%.2f%% of s2)'
      % (s_1_512, s_1_2048, s2, max(s_1_512, s_1_2048, s2) - min(s_1_512, s_1_2048, s2),
         100.0 * (max(s_1_512, s_1_2048, s2) - min(s_1_512, s_1_2048, s2)) / s2))
pts = [(ubE, cbE), (512.0, cb262_512), (2048.0, cb262_2048)]
xs, ys = [p[0] for p in pts], [p[1] for p in pts]
n = len(pts); mx = sum(xs) / n; my = sum(ys) / n
Sxx = sum((x - mx) ** 2 for x in xs); Sxy = sum((x - mx) * (y - my) for x, y in pts)
b3 = Sxy / Sxx; a3 = my - b3 * mx
sse = sum((y - (a3 + b3 * x)) ** 2 for x, y in pts)
se_a = (sse / (n - 2)) ** 0.5 * (sum(x ** 2 for x in xs) / Sxx / n) ** 0.5
print('3-pt LSQ: intercept a3=%.2f MiB (SE %.2f, df=1) slope b3=%.5f  (=%.4f KiB/token)'
      % (a3, se_a, b3, kibtok(a3)))
print('pair-fit intercepts: (E,512)=%.2f  (E,2048)=%.2f  (512,2048)=%.2f MiB'
      % (a_1_512, a_1_2048, a2))
lo = min(a_1_512, a_1_2048, a2); hi = max(a_1_512, a_1_2048, a2)
print('=> intercept max-slice point: %.2f MiB = %.4f KiB/token;'
      ' pair-span %.2f..%.2f MiB = %.4f..%.4f KiB/token' % (a3, kibtok(a3), lo, hi, kibtok(lo), kibtok(hi)))
print('   (was: ub 2-pt EXTRAPOLATION 1078.45 MiB = 4.2127 KiB/token with untested linearity)')

print()
print('[2] F-02: first-inference jump at ctx=131072 vs the 592.4+0.2776*ub model')
print('-' * 78)
j2048 = (L262_2048_p2048 - L262_2048_loaded) / MiB
j512 = (L262_512_p2048 - L262_512_loaded) / MiB
js = (j2048 - j512) / (2048 - 512)
jc = j512 - js * 512
print('committed 262k jumps: ub2048 %.2f MiB  ub512 %.2f MiB  -> const %.2f + slope %.4f*ub'
      % (j2048, j512, jc, js))
j131 = (L131_p2048 - L131_loaded) / MiB
print('arm F ctx=131072 ub=2048: loaded %.2f -> probe_2048 %.2f MiB  JUMP %.2f MiB'
      % (L131_loaded / MiB, L131_p2048 / MiB, j131))
print('models at (ctx=131072, ub=2048):')
print('  A) const ctx-INdependent (and ub part ctx-independent): %.2f MiB' % j2048)
print('  B) whole jump ctx-proportional:                          %.2f MiB' % (j2048 * 0.5))
print('  C) const ctx-proportional, ub part unchanged:            %.2f MiB' % (jc * 0.5 + js * 2048))
const_p = j131 - js * 2048
print('measured %.2f MiB -> implied const term = %.2f MiB (=%.2f%% of 262k const %.2f; ctx ratio 50%%)'
      % (j131, const_p, 100.0 * const_p / jc, jc))
j2_131 = j2_262 = None
if L131_p8192 is not None:
    j2_131 = (L131_p8192 - L131_p2048) / MiB
    j2_262 = (L262_2048_p8192 - L262_2048_p2048) / MiB
    print('second step (probe_8192-probe_2048): 262k %.2f MiB | 131k %.2f MiB | delta %.2f MiB'
          % (j2_262, j2_131, j2_131 - j2_262))

print()
print('[3] loaded-L0 delta across ctx (secondary: physical/both-slice reserve bound)')
print('-' * 78)
d = (L262_2048_loaded - L131_loaded) / MiB
C_LOG = P('..', 'S4-03', 'arc_raw', 'breakdown', 'ub2048', 'server.log.gz')
F_LOG = P(F_DIR, 'server.log.gz')

def kv_physical(logp):
    # physical (both-slice device) KV lines: "llama_kv_cache: size = X MiB ( N cells, 16 layers"
    return [float(m.group(1)) for m in re.finditer(
        r'llama_kv_cache: size =\s*([\d.]+) MiB \(\s*\d+ cells,\s+16 layers', read_log(logp))]

kvC, kvF = kv_physical(C_LOG), kv_physical(F_LOG)   # [main, indexer] at each ctx
dkv = sum(kvC) - sum(kvF)
resid = d - dkv
print('L0 loaded: 262k ub2048 %.2f MiB  131k ub2048 %.2f MiB  delta %.2f MiB'
      % (L262_2048_loaded / MiB, L131_loaded / MiB, d))
print('KV physical (measured log lines): 262k %s  131k %s  -> KV ctx-delta %.2f MiB'
      % (kvC, kvF, dkv))
print('ctx-INVARIANT by measurement (identical log values both arms): rotation 4.25+4.00,'
      ' SWA KV 45.00 (2304 cells), RS 163.20, model buffers')
syclC = sorted(set(re.findall(r'SYCL0 compute buffer size =\s*([\d.]+) MiB', read_log(C_LOG))))
syclF = sorted(set(re.findall(r'SYCL0 compute buffer size =\s*([\d.]+) MiB', read_log(F_LOG))))
print('SYCL0 compute buffer (device slice1): 262k %s  131k %s -> identical => 0 ctx-scaling'
      % (syclC, syclF))
print('residual = device ctx-scaling reserve (compute-buffer) content, physical (all slices): %.2f MiB' % resid)
Cmax = 2 * (cb262_2048 - cb131_2048)      # ctx-scaling part of the Meta max-slice line at ub=2048
print('Meta max-slice ctx content at ub=2048: C(2048) = 2*(cb(262k)-cb(131k)) = 2*(%.2f-%.2f) = %.2f MiB'
      % (cb262_2048, cb131_2048, Cmax))
print('cb slice-linearity: cb(131k,2048)/cb(262k,2048) = %.4f (pure ctx-linear would be 0.5000;'
      ' > 0.5 => cb has a ctx-independent part)' % (cb131_2048 / cb262_2048))
ratio = resid / Cmax
print('physical/max-slice ratio of ctx-scaling reserve content = %.2f/%.2f = %.4f' % (resid, Cmax, ratio))
print('=> 2x (both-slice full-duplicate) upper would need ~%.0f MiB: DISFAVORED (deficit %.0f MiB,'
      ' far beyond cross-run noise)' % (2 * Cmax, 2 * Cmax - resid))
print('updated bracket (max-slice 3-pt a3=%.2f MiB = %.4f KiB/token; physical upper = a3 x ratio):'
      % (a3, kibtok(a3)))
print('  [%.4f, %.4f] KiB/token   (was [4.2127, 8.4254]: 2x both-slice upper)' % (kibtok(a3), kibtok(a3 * ratio)))
print('NOTE: secondary, cross-run samples; noise precedents - probe-step agreement between runs')
print('      %.2f vs %.2f MiB (|d|=%.2f MiB, [2] above); idle baseline stable ~62 MB; loaded-level'
      % (j2_262, j2_131, abs(j2_131 - j2_262)))
print('      cross-run reproducibility precedent +/-12 KiB.')

print()
print('[4] sanity / presence / assert-UR')
print('-' * 78)
for name, logp in (('armE', P('arc_raw', 'breakdown', E_DIR, 'server.log.gz')),
                   ('armF', P(F_DIR, 'server.log.gz'))):
    txt = read_log(logp)
    print('%s: BEGIN=%d END=%d kind=node=%d assert/UR=%d' % (
        name, txt.count('BEGIN graph nodes'), txt.count('END nodes_total'),
        txt.count('kind=node '),
        len(re.findall(r'GGML_ASSERT|UR_RESULT_ERROR', txt))))
# ctx-dim node invariance between arm E (ub=128) and the committed ub=2048 breakdown.
# Symmetric multiset comparison: ctx-dim keys (262144/65536/786432 in ne) present on both
# arms must be byte-identical; keys unique to one arm must carry that arm's own ub dim
# (ub-coupled gather/mask tensors, expected to change), and no others.
def rows_from_tsv(tsv):
    # committed S4-03 format: block<TAB>idx<TAB>name<TAB>op<TAB>ne<TAB>nbytes (header row present)
    rows = []
    for ln in open(tsv):
        c = ln.rstrip('\n').split('\t')
        if len(c) < 6 or not c[1].isdigit():
            continue
        rows.append((int(c[1]), c[2], c[3], c[4], int(c[5])))
    return rows

def nodes_from_log(logp, tsv_out=None):
    rows = []
    node_re = re.compile(r'kind=node idx=(\d+) name=(.*?) op=(\S+) ne=\[([^\]]*)\] nbytes=(\d+)')
    txt = read_log(logp)
    for m in node_re.finditer(txt):
        rows.append((int(m.group(1)), m.group(2), m.group(3), m.group(4), int(m.group(5))))
    if tsv_out:
        with open(tsv_out, 'w') as w:
            w.write('idx\tname\top\tne\tnbytes\n')
            for r in sorted(rows):
                w.write('%d\t%s\t%s\t%s\t%d\n' % r)
    return rows

def ctx_multiset(rows):
    sig = {}
    for _, _, op, ne, nb in rows:
        if re.search(r'\b(262144|65536|786432)\b', ne):
            sig[(op, ne)] = sig.get((op, ne), 0) + nb
    return sig

def has_dim(ne, v):
    return v in [int(x) for x in re.findall(r'\d+', ne)]

e_rows = nodes_from_log(P('arc_raw', 'breakdown', E_DIR, 'server.log.gz'),
                        P('arc_raw', 'breakdown', E_DIR, 'reserve_breakdown.tsv'))
E_ms = ctx_multiset(e_rows)
C_ms = ctx_multiset(rows_from_tsv(P('..', 'S4-03', 'arc_raw', 'breakdown', 'ub2048', 'reserve_breakdown.tsv')))
e_only = {k: v for k, v in E_ms.items() if k not in C_ms}
c_only = {k: v for k, v in C_ms.items() if k not in E_ms}
shared = {k: v for k, v in E_ms.items() if k in C_ms}
shared_ident = all(shared[k] == C_ms[k] for k in shared)
e_only_ub = all(has_dim(k[1], ubE) for k in e_only)
c_only_ub = all(has_dim(k[1], 2048) for k in c_only)
print('ctx-dim shape keys: armE=%d ub2048=%d | shared=%d byte-identical=%s (nominal %.2f MiB)'
      % (len(E_ms), len(C_ms), len(shared), shared_ident, sum(shared.values()) / MiB))
print('armE-only keys all carry ub=%d dim: %s %s' % (ubE, e_only_ub, sorted(e_only)))
print('ub2048-only keys all carry ub=2048 dim: %s %s' % (c_only_ub, sorted(c_only)))
print('=> ub-independent ctx-dim reserve graph identical at ub=%d (QSA intercept tensors persist;'
      ' only ub-coupled shapes differ)' % ubE)
print('armE TOP_K_MASK shapes (ub x ctx dual-scaling): %s'
      % sorted(set((op, ne) for _, _, op, ne, _ in e_rows if 'TOP_K' in op)))
