#!/usr/bin/env python3
"""[TAG_P009] S9-05FU desk addendum (b13538/#35226 candidate check; packet-009).

Usage: python3 s905fu_b13538.py <S9-05 arc_evidence dir>

Owner dispatch (S9-05FU): does a DFlash feature-buffer full copy FIRE at production
shape (tensor split B60 dev0 + A770 dev1, drafter SYCL0) as a ~400 MiB/round-order
copy in ANY K5-A bucket? Decision band declared: FIRES iff any bucket is in
[100, 1000] MiB/round. Zero GPU contact; recomputes from W1 sub/census bundles.

Method (declared):
  rounds            = census rows row_kind==target & n_gdn==1 on dev_id==0
                      (each round closes one target row per device; dev0 count
                      asserted == dev1 count)
  canon-join        = sub rows whose seq joins a canon census row (strict round set)
  superset cap      = ALL sub rows of the stream / rounds (upper bound regardless of
                      row attribution: includes prefill, draft graphs, everything)
  1 MiB = 2^20 bytes
Outputs per arm:
  [SHAPE]   conditions.txt + banner device-mapping evidence
  [ROUNDS]  canon round counts + integrity re-checks (CHK pairs)
  [BUCKET]  bucket bytes: canon-join, superset, MiB/round both, band check
  [SRC]     top src_name groups (canon join) bytes/round; nextn/dflash grep counts
  [DIFF]    dflash-specific (sv minus nov) src_name groups per fixture, MiB/round
  [VERDICT] per-arm FIRES/ABSENT against the declared band
Exit 0 = audit ran; verdicts are declarations (F-01 style), zero GPU contact.
"""
import glob
import os
import sys

MIB = 1024 * 1024
BAND_LO, BAND_HI = 100.0, 1000.0  # declared: "~400 MiB/round order" reading band


def census_load(path):
    hdr = None
    seq2canon = {}
    rounds_dev = {0: 0, 1: 0}
    with open(path) as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            p = line.rstrip("\n").split("\t")
            if p[0] == "seq":
                hdr = {c: i for i, c in enumerate(p)}
                continue
            if hdr is None:
                raise SystemExit(f"{path}: header not found")
            rk = p[hdr["row_kind"]]
            ngdn = p[hdr["n_gdn"]]
            dev = int(p[hdr["dev_id"]])
            canon = (rk == "target" and ngdn == "1")
            seq2canon[p[hdr["seq"]]] = canon
            if canon:
                rounds_dev[dev] = rounds_dev.get(dev, 0) + 1
    return seq2canon, rounds_dev


def sub_load(path, seq2canon):
    rows = []  # (seq, dev, op, bucket, bytes, src_name, canon)
    chk_pairs_ok = 0
    chk_pairs_bad = 0
    with open(path) as f:
        for line in f:
            if line.startswith("#"):
                continue
            p = line.rstrip("\n").split("\t")
            if p[0] == "P009_SUB":
                canon = seq2canon.get(p[1])
                rows.append((p[1], int(p[2]), p[3], p[4], int(p[5]), p[6] if len(p) > 6 else "",
                             canon is True))
            elif p[0] == "P009_CHK":
                ok = (int(p[2]) == int(p[3]) and int(p[4]) == int(p[5]) and int(p[6]) == int(p[7]))
                chk_pairs_ok += ok
                chk_pairs_bad += (not ok)
    return rows, chk_pairs_ok, chk_pairs_bad


def bucket_table(rows, use_canon, rounds):
    agg = {}
    for (_s, _d, _op, b, by, _n, canon) in rows:
        if use_canon and not canon:
            continue
        agg[b] = agg.get(b, 0) + by
    return agg


def src_groups(rows, use_canon, rounds):
    agg = {}
    for (_s, _d, op, b, by, n, canon) in rows:
        if use_canon and not canon:
            continue
        k = (op, b, n)
        agg[k] = agg.get(k, 0) + by
    out = []
    for (op, b, n), v in agg.items():
        out.append((v, op, b, n, v / rounds / MIB if rounds else 0.0))
    out.sort(reverse=True)
    return out


def main(ev):
    arms = {}
    print("== [ROUNDS] canon round counts + CHK integrity (raw recount) ==")
    for sf in sorted(glob.glob(os.path.join(ev, "sub", "*.sub"))):
        base = os.path.basename(sf)[:-4]  # strip .sub
        cf = os.path.join(ev, "census", base + ".tsv")
        if not os.path.exists(cf):
            print(f"!! {base}: census companion missing")
            continue
        seq2canon, rounds_dev = census_load(cf)
        rows, chk_ok, chk_bad = sub_load(sf, seq2canon)
        assert rounds_dev[0] == rounds_dev[1], f"{base}: dev canon mismatch {rounds_dev}"
        arms[base] = (rows, rounds_dev[0])
        print(f"{base}: rounds(dev0)==rounds(dev1)={rounds_dev[0]} "
              f"chk_pairs_ok={chk_ok} chk_pairs_bad={chk_bad} sub_rows={len(rows)}")

    print()
    print(f"== [BUCKET] bytes/round vs declared band [{BAND_LO:.0f}, {BAND_HI:.0f}] MiB/round ==")
    verdicts = {}
    for base, (rows, rounds) in arms.items():
        print(f"{base}:")
        canon_agg = bucket_table(rows, True, rounds)
        all_agg = bucket_table(rows, False, rounds)
        mx = 0.0
        for b in sorted(set(canon_agg) | set(all_agg)):
            c = canon_agg.get(b, 0)
            a = all_agg.get(b, 0)
            cr = c / rounds / MIB
            ar = a / rounds / MIB
            mx = max(mx, ar)
            print(f"  bucket {b:10s} canon-join {c / MIB:12.1f} MiB ({cr:9.4f} MiB/round) | "
                  f"superset {a / MIB:12.1f} MiB ({ar:9.4f} MiB/round)")
        fires = mx >= BAND_LO  # in band [100,1000] reads as ~400 MiB order; above the band fires too
        verdicts[base] = (fires, mx)
        print(f"  max bucket superset = {mx:.4f} MiB/round -> "
              f"{'FIRES' if fires else 'ABSENT'} (400 MiB/round ratio: "
              f"{400.0 / mx if mx else float('inf'):.1f}x below)"
              f"{'' if mx <= BAND_HI else ' [ABOVE BAND]'}")

    print()
    print("== [SRC] top src_name groups (canon-join) per arm, bytes/round ==")
    for base, (rows, rounds) in arms.items():
        print(f"{base} (top 12):")
        for v, op, b, n, per in src_groups(rows, True, rounds)[:12]:
            print(f"  {per:9.4f} MiB/round  {v:>13} B  op={op} bucket={b} src_name={n!r}")

    print()
    print("== [SRC-ALL] feature-buffer-name search across ALL sub rows (any bucket) ==")
    for base, (rows, _rounds) in arms.items():
        hits = {}
        for (_s, _d, op, b, by, n, _c) in rows:
            ln = n.lower()
            if any(tok in ln for tok in ("nextn", "dflash", "draft", "feat", "hidden", "lattice", "packed")):
                k = (op, b, n)
                hits[k] = hits.get(k, 0) + by
        tot = sum(hits.values())
        print(f"{base}: rows matching nextn|dflash|draft|feat|hidden|lattice|packed = "
              f"{len(hits)} distinct (op,bucket,name), {tot} B total")
        for (op, b, n), v in sorted(hits.items(), key=lambda kv: -kv[1])[:10]:
            print(f"    {v} B op={op} bucket={b} src_name={n!r}")

    print()
    print("== [DIFF] dflash-specific src_name groups (sv minus nov, per fixture) ==")
    pairs = [("K5A_sv_short", "K5A_nov_short"), ("K5A_sv_40k", "K5A_nov_40k")]

    def find(prefix):
        for base in arms:
            if base.startswith(prefix):
                return base
        return None

    for sv, nov in pairs:
        sv, nov = find(sv), find(nov)
        if sv is None or nov is None:
            print(f"!! pair {sv}/{nov}: arm missing")
            continue
        rows_sv, rounds_sv = arms[sv]
        rows_nov, _ = arms[nov]
        g_sv = {(op, b, n): v for v, op, b, n, _ in src_groups(rows_sv, True, rounds_sv)}
        g_nov = {(op, b, n) for _v, op, b, n, _ in src_groups(rows_nov, True, 1)}
        only = [(v, op, b, n, v / rounds_sv / MIB) for (op, b, n), v in g_sv.items() if (op, b, n) not in g_nov]
        only.sort(reverse=True)
        tot_only = sum(o[4] for o in only)
        print(f"{sv} minus {nov}: {len(only)} sv-only groups, total {tot_only:.4f} MiB/round")
        for _v, op, b, n, per in only[:12]:
            print(f"  {per:9.4f} MiB/round  op={op} bucket={b} src_name={n!r}")

    print()
    print("== [VERDICT] per arm against declared band ==")
    for base, (fires, mx) in verdicts.items():
        print(f"{base}: {'FIRES' if fires else 'ABSENT'} "
              f"(max bucket {mx:.4f} MiB/round vs band [{BAND_LO:.0f},{BAND_HI:.0f}])")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    main(sys.argv[1])
