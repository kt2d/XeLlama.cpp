#!/usr/bin/env python3
"""[TAG_P009] S9-05 desk audit (packet-009 W1).

Usage: python3 s905_desk.py <evidence_dir>
  evidence_dir contains: runs/<RUN>/census*.tsv (via symlink or copy), sub*.sub,
  micro/k3a-*.tsv. Reads census/, sub/, micro/ under the given dir.

Outputs (stdout, sections):
  [CENSUS]  per-TSV: rows, target rows, canon rows (row_kind=target & n_gdn==1), idx rows
  [SUBAUDIT] per-sub: seq join integrity, CHK pair balance, spill rows
  [C8]      bucket-wise sub bytes distribution (named share declared)
  [K3A]     per-scenario per-graph medians; U_mic(chain3) vs 132/151/162 us band
Exit 0 = audit ran; findings are DECLARATIONS (F-01), not arm invalidations.
"""
import csv, glob, os, statistics, sys

def census_rows(path):
    with open(path) as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            yield line.rstrip("\n").split("\t")

def header(path):
    with open(path) as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            return line.rstrip("\n").split("\t")
    return []

def main(ev):
    cen_files = sorted(glob.glob(os.path.join(ev, "census", "*.tsv")))
    cen_by_run = {}
    print("== [CENSUS] ==")
    for cf in cen_files:
        hdr = header(cf)
        rows = list(census_rows(cf))
        rows = [r for r in rows if r[0] != "seq"]
        if not hdr or "seq" not in hdr or hdr[0] != "seq":
            print(f"!! {os.path.basename(cf)}: unexpected header"); continue
        ik = {k: hdr.index(k) for k in hdr if k}
        tgt = [r for r in rows if r[ ik["row_kind"] ] == "target" ] if "row_kind" in ik else []
        canonr = [r for r in tgt if int(r[ik["n_gdn"]]) == 1]
        idx = [r for r in rows if "n_idx_topk" in ik and int(r[ik["n_idx_topk"]]) >= 1]
        cen_by_run[os.path.basename(cf)] = {"_hdr": hdr, "seq2row": {r[0]: r for r in rows}, "ik": ik}
        print(f"{os.path.basename(cf)}: rows={len(rows)} target={len(tgt)} canon(target&n_gdn==1)={len(canonr)} idx_rows={len(idx)}")

    print("\n== [SUBAUDIT] ==")
    for sf in sorted(glob.glob(os.path.join(ev, "sub", "*.sub"))):
        run_ts = os.path.basename(sf)
        ckey = run_ts.replace("-", "", 0)
        # census file shares the run token: <RUN>-<ts>.tsv vs <RUN>-<ts>.sub
        cf = os.path.join(ev, "census", run_ts.replace(".sub", ".tsv"))
        cdata = cen_by_run.get(os.path.basename(cf))
        subs, chks, spills, bad_bal, orphan = [], [], 0, [], 0
        with open(sf) as f:
            for line in f:
                if line.startswith("#"):
                    continue
                p = line.rstrip("\n").split("\t")
                if p[0] == "P009_SUB":
                    subs.append(p)
                elif p[0] == "P009_CHK":
                    chks.append(p)
                    nsub_cpy, n_cpy, nsub_get, n_get, nsub_cont, n_cont = (int(x) for x in p[2:8])
                    if not (nsub_cpy == n_cpy and nsub_get == n_get and nsub_cont == n_cont):
                        bad_bal.append(p[1])
                    if int(p[10]) == 1:
                        spills += 1
                elif p[0] == "P009_SKIP":
                    pass
        seq_ok = all(int(chks[i][1]) < int(chks[i+1][1]) for i in range(len(chks)-1))
        if cdata:
            cseqs = set(cdata["seq2row"].keys())
            orph_sub = {p[1] for p in subs} - cseqs
            orph_chk = {p[1] for p in chks} - cseqs
            orphan = len(orph_sub) + len(orph_chk)
            # census-column equality for CHK rows (the stronger check vs census TSV itself)
            mism = 0
            hdr = cdata["_hdr"]; ik = cdata["ik"]
            for p in chks:
                cr = cdata["seq2row"].get(p[1])
                if cr is None: continue
                if not (int(cr[ik["n_cpy"]]) == int(p[3]) and int(cr[ik["n_get_rows"]]) == int(p[5]) and int(cr[ik["n_cont"]]) == int(p[7])):
                    mism += 1
        else:
            print(f"!! {run_ts}: companion census TSV not found (seq-join skipped)"); continue
        print(f"{run_ts}: sub={len(subs)} chk={len(chks)} chk_bad_pairs={len(bad_bal)} spill={spills} "
              f"seq_monotonic={seq_ok} orphan_vs_census={orphan} chk_vs_census_col_mismatch={mism}")

    print("\n== [C8] bucket bytes distribution (P009_SUB) ==")
    for sf in sorted(glob.glob(os.path.join(ev, "sub", "*.sub"))):
        agg = {}
        with open(sf) as f:
            for line in f:
                if line.startswith("#") or not line.startswith("P009_SUB"):
                    continue
                p = line.rstrip("\n").split("\t")
                b, by = p[4], int(p[5])
                a = agg.setdefault(b, [0, 0]); a[0] += 1; a[1] += by
        tot = sum(v[1] for v in agg.values()) or 1
        parts = [f"{b}:{v[1]/tot*100:.1f}%({v[0]}r)" for b, v in sorted(agg.items(), key=lambda kv: -kv[1][1])]
        named = agg.get("named", [0, 0])[1] / tot * 100
        un = agg.get("unnamed", [0, 0])[1] / tot * 100
        print(f"{os.path.basename(sf)}: total={tot} | " + " ".join(parts) + f" || NAMED_SHARE={named:.2f}% UNNAMED={un:.2f}% (5% guard is a DECLARATION, F-01)")

    print("\n== [K3A] ==")
    for mf in sorted(glob.glob(os.path.join(ev, "micro", "k3a-*.tsv"))):
        rows = []
        with open(mf) as f:
            head = ""
            for line in f:
                if line.startswith("#"): head = line.strip(); continue
                if not line.startswith("K3A\t"): continue
                p = line.rstrip("\n").split("\t")
                d = {"label": p[1]}
                for kv in p[2:]:
                    k, v = kv.split("=", 1); d[k] = v
                rows.append(d)
        print(f"{os.path.basename(mf)}  {head}")
        scen = {}
        for r in rows:
            scen.setdefault((r["label"], r["nt"], r["n_pool"], r["k"]), {})[r["graph"]] = r
        for key in scen:
            g = scen[key]
            line = f"  {key[0]}(nt={key[1]},n_pool={key[2]},k={key[3]}): "
            for graph in ("lightning_indexer", "top_k", "top_k_mask", "chain3"):
                if graph in g:
                    line += f"{graph}={g[graph]['median_us']}us(min {g[graph]['min_us']}) "
            if "chain3" in g:
                m = float(g["chain3"]["median_us"])
                band = "BELOW<132" if m < 132 else ("MARGINAL" if m <= 162 else "ABOVE>162")
                line += f"|| U_mic(node)=chain3={m:.0f}us vs 132/151/162 -> {band}"
            print(line)

def load_k3a(ev):
    tbl = []
    for mf in sorted(glob.glob(os.path.join(ev, "micro", "k3a-SUCCESS-*.tsv"))):
        with open(mf) as f:
            for line in f:
                if not line.startswith("K3A\t"):
                    continue
                p = line.rstrip("\n").split("\t")
                d = {"label": p[1]}
                for kv in p[2:]:
                    k, v = kv.split("=", 1); d[k] = float(v) if v.replace(".", "").isdigit() else v
                tbl.append(d)
    return tbl

def us_for(tbl, graph, nt, n_pool):
    """nearest scenario (nt bucket exact-ish, n_pool nearest) -> median_us of graph"""
    ntb = 1 if nt <= 2 else (49 if nt < 200 else 256)
    cands = {}
    for r in tbl:
        if int(r["nt"]) == ntb:
            cands[int(r["n_pool"])] = cands.get(int(r["n_pool"]), {}) 
            cands[int(r["n_pool"])][graph] = float(r["median_us"])
    if not cands:
        return None, ntb, None
    npn = min(cands, key=lambda x: abs(x - n_pool))
    return cands[npn].get(graph), ntb, npn

def uk3(ev):
    print("\n== [U_K3] design §3.2 arithmetic (per-round, span_prod denominators from S7-04 decomposition) ==")
    tbl = load_k3a(ev)
    # census file glob-token: (arm label, rounds, span_med_us, busy_us_total_B60)
    #   spans/busy: S7-04 decomposition.txt lines 35-42 (census-ON, same genealogy)
    arms = {
        "A0_short": ("short_verify", 20, 144600.0, 1191800.0),
        "A0_k40": ("k40_verify", 12, 231600.0, 822400.0),
        "K5A_nov_short": ("short_decode", 64, 89500.0, 2883000.0),
        "K5A_nov_40k": ("k40_decode", 32, 93600.0, 1514000.0),
    }
    # fixture -> n_pool for the q-bracket scenarios (census has NO pool column: max_ne1 is NOT a
    # pool proxy [declared]; fixture ctx/4 = pool. short ctx<=6400 -> 1280/1600 scenarios;
    # 40k ctx 40960 -> 10240 scenarios).
    poolfix = {"A0_short": ("v5120", "d6400"), "K5A_nov_short": ("v5120", "d6400"),
               "A0_k40": ("v40k", "d40k"), "K5A_nov_40k": ("v40k", "d40k")}
    for cf in sorted(glob.glob(os.path.join(ev, "census", "*.tsv"))):
        base = os.path.basename(cf)
        arm = next((v for k, v in arms.items() if base.startswith(k)), None)
        if not arm:
            continue
        label, rounds, span, busy_tot = arm
        hdr = header(cf)
        hdr = [h for h in hdr if h]
        ik = {k: hdr.index(k) for k in hdr}
        rows = [r for r in census_rows(cf) if r[0] != "seq"]
        dev0 = [r for r in rows if "B60" in r[ik["dev_phys"]]]
        # steady-state round rows ONLY (denominator alignment with S7-04 span/R: 256-token prefill
        # chunk rows belong to the prefill phase, not to any round; load/warmup rows excluded by row_kind)
        tgt = [r for r in dev0 if r[ik["row_kind"]] == "target"]
        idx = [r for r in tgt if int(r[ik["n_idx_topk"]]) >= 1 and int(r[ik["n_computed"]]) < 200]
        prefill_excluded = sum(1 for r in tgt if int(r[ik["n_idx_topk"]]) >= 1 and int(r[ik["n_computed"]]) >= 200)
        # n_computed is UNIFORMLY 49 in this fork (graph capacity, not real q per call -
        # disclosed). Bracket per-call cost at q=49 (full slice) and q=1 (floor) on the
        # fixture's pool scenario; the truth lies between and is NOT resolvable from census.
        tok49, tok1 = next(v for k, v in poolfix.items() if base.startswith(k))
        ch49 = next(float(r["median_us"]) for r in tbl if r["label"] == tok49 and r["graph"] == "chain3")
        ch1 = next(float(r["median_us"]) for r in tbl if r["label"] == tok1 and r["graph"] == "chain3")
        in_situ_us = 0.0
        n_nodes = 0.0
        n_chains = 0.0
        for r in idx:
            nop = int(r[ik["n_idx_topk"]])
            in_situ_us += float(r[ik["host_us_idx_topk"]])
            n_nodes += nop
            n_chains += nop / 3.0  # 3 ops (indexer+top_k+mask) per chain; nop==3 on ALL observed rows
        u49 = n_chains * ch49 / rounds
        u1 = n_chains * ch1 / rounds
        l_round = in_situ_us / rounds
        busy_r = busy_tot / rounds
        s49, s1, ls = u49 / span * 100, u1 / span * 100, l_round / span * 100
        band49 = "BELOW<4.5" if s49 < 4.5 else ("MARGINAL" if s49 <= 5.5 else "ABOVE>5.5")
        band1 = "BELOW<4.5" if s1 < 4.5 else ("MARGINAL" if s1 <= 5.5 else "ABOVE>5.5")
        feas = "" if u49 <= busy_r else f" !! u49({u49:.0f}us/R) > busy/R({busy_r:.0f}us/R) -> q=49-full-SLICE interpretation PHYSICALLY EXCLUDED"
        print(f"{label} ({base}): idx_rows(B60 target,steady)={len(idx)} prefill_excl={prefill_excluded} chains/R={n_chains/rounds:.1f} nodes/R={n_nodes/rounds:.1f} "
              f"| bracket q=1 {u1:.0f}us/R ({s1:.2f}% [{band1}]) .. q=49 {u49:.0f}us/R ({s49:.2f}% [{band49}]) "
              f"| in-situ host_us_idx_topk {l_round:.0f}us/R ({ls:.3f}% census-ON) | span/R={span:.0f}us busy/R={busy_r:.0f}us{feas}")

def main2(ev):
    main(ev)
    uk3(ev)

if __name__ == "__main__":
    main2(sys.argv[1] if len(sys.argv) > 1 else ".")
