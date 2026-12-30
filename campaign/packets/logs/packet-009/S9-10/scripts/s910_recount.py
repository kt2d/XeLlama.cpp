#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
packet-009 S9-10 (desk) — raw recount for the next-candidate ranking.

Zero GPU, zero build, zero Arc contact, zero web. All inputs are committed
files under campaign/packets/. This script RECOMPUTES the ranking-scale values
(ceiling deltas from reported spans, over-attribution correction, session-wall
shares from raw requests.jsonl, VRAM minima from raw vram_poll.tsv, capacity
bracket arithmetic, K5 residual time order). Transcribed constants are printed
with source path/line. Deterministic: 3 runs diff=0 (../determinism_evidence.txt).

Shell-side pre-reruns (canonical analyzers, evidence recorded in the evidence file):
  s908_analyze.py  / s909b_ceiling.py / s909d_ceiling.py -> all diff 0 vs committed outputs.
"""
import hashlib, json, os, re

HERE = os.path.dirname(os.path.abspath(__file__))             # .../S9-10/scripts
S10  = os.path.dirname(HERE)                                  # .../S9-10
P9   = os.path.dirname(os.path.dirname(S10))                  # .../logs
PK   = os.path.dirname(P9)                                    # .../campaign/packets
MIB, GIB = 1024.0 ** 2, 1024.0 ** 3

def pp(*a): return os.path.join(P9, "packet-009", *a)

def sha16(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()[:16]

def find_line(path, needle):
    with open(path, encoding="utf-8") as f:
        for n, ln in enumerate(f, 1):
            if needle in ln:
                return n, ln.rstrip("\n")
    raise SystemExit(f"NOT FOUND: {needle!r} in {path}")

def num(ln, pat):
    m = re.search(pat, ln)
    assert m, f"pattern {pat!r} not in: {ln}"
    return float(m.group(1))

A08    = pp("S9-08", "analysis", "analysis-out.txt")
DEC    = pp("S9-08", "analysis", "decomposition_qmax4.md")
CW4    = pp("S9-09b", "analysis", "ceiling_w4.txt")
CW5    = pp("S9-09d", "analysis", "ceiling_w5.txt")
BUCK   = pp("S9-05", "addendum-b13538", "bucket_rounds.txt")
REQ_W5 = pp("S9-09d", "arc_evidence", "runs", "W5_b_k108", "requests.jsonl")
REQ_FA = pp("S9-09d", "arc_evidence", "runs", "W5_fa_k108", "requests.jsonl")
VRAM_W5 = pp("S9-09d", "arc_evidence", "runs", "W5_b_k108", "vram_poll.tsv")
REQ_40 = pp("S9-09b", "arc_evidence", "runs", "W4_b_k40", "requests.jsonl")
REQ_SH = pp("S9-09b", "arc_evidence", "runs", "W4_b_short", "requests.jsonl")
R004   = os.path.join(PK, "result-004-capacity-and-replay.md")
R003   = os.path.join(PK, "result-003-determinism-and-promotion-gate.md")
R005   = os.path.join(PK, "result-005-xmx-intake.md")
W5RC   = pp("S9-09c", "analysis", "w5_recount.txt")

print("== 0) input files (sha256[:16]) ==")
for tag, path in [("s908 table", A08), ("decomp md", DEC), ("ceiling_w4", CW4), ("ceiling_w5", CW5),
                  ("s905fu buckets", BUCK), ("W5_b req", REQ_W5), ("W5_fa req", REQ_FA),
                  ("W5_b vram_poll", VRAM_W5), ("W4_b_k40 req", REQ_40), ("W4_b_short req", REQ_SH),
                  ("w5_recount", W5RC), ("result-003", R003), ("result-004", R004), ("result-005", R005)]:
    print(f"  {tag:16s} {sha16(path)}  {os.path.relpath(path, PK)}")

# ---------- 1) fa ceilings: recompute from the printed med spans (rounding-level check) ----
print("\n== 1) fa ablation ceilings: recomputed from reported med spans (spans printed at 2dp) ==")
CEIL = {}
for path, runs in ((CW4, ("W4_fa_short", "W4_fa_k40")), (CW5, ("W5_fa_k108",))):
    with open(path, encoding="utf-8") as f:
        lines = f.readlines()
    for ln in lines:
        for run in runs:
            if run in ln and "ceiling_med=" in ln:
                base = num(ln, r"med\s+([\d.]+) ->")
                arm  = num(ln, r"->\s+([\d.]+) ms")
                rep  = num(ln, r"ceiling_med=\s*([\d.]+)%")
                dev  = "dev0(B60)" if "dev0" in ln else "dev1(A770)"
                comp = (base - arm) / base * 100.0
                CEIL[(run, dev)] = (base, arm, rep, comp)
                ok = abs(comp - rep) <= 0.02   # 2dp span rounding => <=0.02pp
                print(f"  {run:12s} {dev}: {base:.2f} -> {arm:.2f} ms | reported {rep:.2f}% / recomputed {comp:.3f}%"
                      f" | save {base-arm:.2f} ms/R | {'MATCH(2dp)' if ok else 'MISMATCH'}")
                assert ok
d_s, d_40, d_108 = CEIL[("W4_fa_short", "dev0(B60)")], CEIL[("W4_fa_k40", "dev0(B60)")], CEIL[("W5_fa_k108", "dev0(B60)") ]
sv_s, sv_40, sv_108 = (x[0] - x[1] for x in (d_s, d_40, d_108))
print(f"  absolute save ms/R: short {sv_s:.2f} -> 40k {sv_40:.2f} -> 108k {sv_108:.2f}"
      f" | 108k/40k = {sv_108/sv_40:.4f} ({(sv_108/sv_40-1)*100:+.2f}%) -> SATURATION at 40k (TASK-S9-09d §7 mechanism, confirmed)")

# ---------- 2) over-attribution correction factor and sensitivities ----------
print("\n== 2) screen over-attribution (U_prod screen vs measured ceiling) ==")
_, ln_f40  = find_line(A08, "[QMAX=4] W2_d_k40         dev1(A770) n/R=  15.9 | L= 2.18%")
_, ln_f108 = find_line(A08, "[QMAX=4] W3_d_k108        dev1(A770) n/R=  15.9 | L= 2.04%")
U40, U108 = num(ln_f40, r"U_prod=\s*([\d.]+)%"), num(ln_f108, r"U_prod=\s*([\d.]+)%")
ratio40  = d_40[2] / U40
ratio108 = d_108[2] / U108
print(f"  U_prod(fa@40k verify dev1) = {U40:.1f}%  vs measured 15.23% -> ratio {ratio40:.4f}")
print(f"  U_prod(fa@108k verify dev1)= {U108:.1f}%  vs measured 13.47% -> ratio {ratio108:.4f} (looser side, TASK-S9-09d §5)")
sh_no, sh_ln = find_line(W5RC, "20.46")
SHARE108 = num(sh_ln, r"share med=([\d.]+)%")
assert abs(SHARE108 - 20.46) < 0.005
print(f"  raw med-span share fa@108k dev1 = {SHARE108:.2f}%  (re-parsed from w5_recount.txt L{sh_no})")
print(f"  raw share x {ratio40:.4f} = {SHARE108*ratio40:.2f}%  vs measured 13.47 (delta {SHARE108*ratio40-13.47:+.2f} pp)")
print(f"  corrected U_prod(fa@108k) = {U108*ratio40:.2f}% (TASK-S9-09b §7 '~16%' territory)")
K3_HI = 6.21
print(f"  K3 bracket top {K3_HI}% x {ratio40:.4f} = {K3_HI*ratio40:.2f}% -> BELOW 5%"
      f" [correction-coefficient sensitivity: needed ratio > {5/K3_HI:.3f} to keep K3 >= 5%]"
      if K3_HI*ratio40 < 5 else f"  K3 top stays above 5% under correction ({K3_HI*ratio40:.2f}%)")

# ---------- 3) session-wall arithmetic (raw requests.jsonl) ----------
print("\n== 3) session-wall shares (raw requests.jsonl) ==")
def reqd(path):
    return json.loads(open(path, encoding="utf-8").readline())
d5, dfa, d40j, dsh = reqd(REQ_W5), reqd(REQ_FA), reqd(REQ_40), reqd(REQ_SH)
for tag, d in (("108k base W5_b_k108", d5), ("40k base W4_b_k40", d40j), ("short base W4_b_short", dsh)):
    print(f"  {tag}: prompt_ms {d['prompt_ms']:.1f} / wall {d['wall_s']*1000:.0f} ms ="
          f" {d['prompt_ms']/(d['wall_s']*1000)*100:.3f}% prefill | completion {d['completion_tokens']} | cache_n {d['cache_n']}")
N_R108 = 12
leg = N_R108 * d_108[0]
fa_all = N_R108 * sv_108
print(f"  108k: {N_R108} verify rounds x {d_108[0]:.2f} = {leg:.0f} ms of round floor = {leg/d5['prompt_ms']*100:.3f}% of prefill")
print(f"  ENTIRE fa@108k ceiling in session currency: {N_R108} x {sv_108:.2f} = {fa_all:.0f} ms"
      f" = {fa_all/d5['prompt_ms']*100:.4f}% of prefill wall ({d5['prompt_ms']/1000:.1f} s)")
print(f"  => 1% of prefill wall = {d5['prompt_ms']/100/fa_all:.0f}x the entire fa verify ceiling (single cold run, cache_n=0;"
      f" production prefix reuse unmeasured)")
print(f"  fa-ablate prompt_ms {dfa['prompt_ms']:.1f} vs base {d5['prompt_ms']:.1f} ->"
      f" {(dfa['prompt_ms']/d5['prompt_ms']-1)*100:+.2f}% (structural disclosure re-derived; -19.23% in TASK-S9-09d §7; NOT operational)")

# ---------- 4) VRAM headroom (raw vram_poll.tsv) + capacity bracket arithmetic ----------
print("\n== 4) VRAM headroom raw minima (W5_b_k108 vram_poll.tsv) + capacity bracket ==")
mins = {}
with open(VRAM_W5, encoding="utf-8") as f:
    for ln in f:
        m = re.search(r"MOD drv=(\d) dev=\d mod=\d size=\d+ free=(\d+)", ln)
        if m:
            drv, fr = m.group(1), int(m.group(2))
            mins[drv] = min(mins.get(drv, 1 << 62), fr)
for drv in sorted(mins):
    name = {"0": "B60(drv0)", "1": "A770(drv1)"}.get(drv, f"drv{drv}")
    print(f"  {name}: min free = {mins[drv]/GIB:.2f} GiB over {sum(1 for l in open(VRAM_W5) if 'MOD' in l and f'drv={drv} ' in l)} MOD samples")
LO, HI = 4.19, 4.88
l_br, _ = find_line(R004, "区間 **[4.19, 4.88] KiB/token**")
l_es, _ = find_line(R004, "効果上限 ≤1.5 GiB@262k")
print(f"  bracket [{LO}, {HI}] KiB/token (result-004 L{l_br}) x 262144 tok = [{LO*262144/1024:.1f}, {HI*262144/1024:.1f}] MiB;"
      f"  intercept cross-check 4.1919 x 262144 / 1024 = {4.1919*262144/1024:.1f} MiB (recorded 1073.12)")
print(f"  estimate line: result-004 L{l_es} (1-2 dev-weeks, <=1.5 GiB@262k ctx-linear, R7 owner-ruling required)")

# ---------- 5) K5 named-residual time order ----------
print("\n== 5) K5 residual (named copy members) — time order from cited-bandwidth arithmetic ==")
with open(BUCK, encoding="utf-8") as f:
    blines = f.readlines()
sec = None
named_40k = named_sh = None
for i, ln in enumerate(blines):
    if ln.startswith("K5A_sv_40k-") and ln.rstrip().endswith(":"):
        sec = "40k"
    elif ln.startswith("K5A_sv_short-") and ln.rstrip().endswith(":"):
        sec = "short"
    elif "bucket named" in ln and "canon-join" in ln:
        v = num(ln, r"canon-join\s+[\d.]+ MiB \(\s*([\d.]+) MiB/round\)")
        if sec == "40k": named_40k = v
        elif sec == "short": named_sh = v
print(f"  named canon MiB/round (bucket_rounds.txt, re-parsed): sv_40k {named_40k:.4f} / sv_short {named_sh:.4f}"
      f"  (S9-05FU table: 51.233 / 5.408)")
assert abs(named_40k - 51.233) < 0.01 and abs(named_sh - 5.408) < 0.01
l_cont, cont_ln = find_line(BUCK, "47.6207 MiB/round")
CONT_parsed = num(cont_ln, r"([\d.]+) MiB/round")
assert abs(CONT_parsed - 47.6207) < 1e-4 and "op=T" in cont_ln and "' (transposed)'" in cont_ln
print(f"  CONT src_name line (sv_40k top member, bucket_rounds.txt L{l_cont}): {CONT_parsed:.4f} MiB/round op=T src=' (transposed)'")
CONT = 47.62  # MiB/R dflash-specific CONT ' (transposed)' — S9-05FU §② / TASK-S9-05 §⑥ (transcribed, sha above)
bw = min(225.4, 225.7) * 1e9   # s908_analyze.py L65 COPY_BW dev1, >=32MiB branch -> min(b1,b2) GB/s
t_us = CONT * MIB / bw * 1e6
_, ln_c40 = find_line(A08, "[QMAX=4] W2_d_k40         dev1(A770) n/R= 657.4")
L_copy = num(ln_c40, r"L=\s*([\d.]+)%")
print(f"  CONT {CONT} MiB/R / {bw/1e9:.1f} GB/s = {t_us:.0f} us/R = {t_us/168500*100:.3f}% of 40k verify span")
print(f"  copy launch-floor L@40k dev1 = {L_copy:.2f}%  => K5 named-residual upper order = low single-digit %")
print("  (bytes != time; class not ablatable (R3); this is an upper ORDER from cited bandwidth, not a measurement)")

# ---------- 6) carried denominators ----------
print("\n== 6) denominator compression carried (s908 decomposition, s704-verbatim both sides) ==")
l40, _  = find_line(DEC, "**x1.374**")
l108, _ = find_line(DEC, "**x2.176**")
print(f"  40k verify x1.374 (decomposition_qmax4.md L{l40}) / 108k verify x2.176 (L{l108}); decode legs x1.000-1.002 (unchanged)")

# ---------- 7) >=62k determinism fact line ----------
l62, ln62 = find_line(R003, "3/3 別値 = MOVES")
print(f"\n== 7) >=62k baseline-side nondeterminism (commu_fast diagnostic target) ==")
print(f"  result-003 L{l62}: {ln62.strip()[:100]}")

# ---------- 8) XMX non-fire static chain (indexer-f16 prerequisite) ----------
lxmx, lnxmx = find_line(R005, "type_bit=0")
print(f"\n== 8) production XMX non-fire (indexer-f16 / #34190 domain) ==")
print(f"  result-005 L{lxmx}: {lnxmx.strip()[:110]}")

print("\nRECOUNT DONE rc=0")
