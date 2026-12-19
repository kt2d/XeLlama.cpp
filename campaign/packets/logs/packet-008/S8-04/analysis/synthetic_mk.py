#!/usr/bin/env python3
# Synthetic S8-04 evidence tree to smoke-test s804_analyze.py BEFORE the window.
# Schema/sentinels copied from REAL S8-03 TSVs (bundle fe25f3451):
#   non-FA rows: fa_branch=0 fa_sparse=0 fa_q_rows=-1 fa_n_kv=0 eff=0 sel_cap=-1
#                digest=0000000000000000 anom in {0,16}
#   rounds: 48 G' rows; verify step ~0.35s (S7 span 390ms incl), decode ~0.090s (S7 98.9ms)
#   verify: prod br4 q4 (dev0), br9 q4 + br8 q2 (dev1), drafter n_fa=2; decode: br1/2 q1 sparse eff2560 cap2051
#   prefill: br6 dense q>4; plus 48 prefill G' rows inside [lo,hi] to exercise 48-trim (verify)
import os, shutil, json, csv, collections
ROOT = "/tmp/opencode/s804/smoke/arc_evidence"
if os.path.exists(ROOT): shutil.rmtree(ROOT)
os.makedirs(os.path.join(ROOT, "census"))
COLS53 = "seq epoch_ns dev_id dev_name dev_phys n_nodes_total n_computed n_gdn n_gdn_replay n_ssm_conv n_cpy n_get_rows n_cont n_concat copy_bytes max_ne1 gdn_tokens_max wall_us fuse_alpha fuse_convwin fuse_gdn_cache fuse_unary_mul label n_mv_q4k n_mv_q6k n_mv_f16 n_mv_other n_lm_head n_fa n_idx_topk n_gdn_conv n_copy n_small n_other wb_mv_q4k wb_mv_q6k wb_mv_f16 wb_mv_other wb_lm_head host_us_mv_q4k host_us_mv_q6k host_us_mv_f16 host_us_mv_other host_us_lm_head host_us_fa host_us_idx_topk host_us_gdn_conv host_us_copy host_us_small host_us_other cov_gap n_rope row_kind".split()
FA_COLS = ["fa_branch","fa_sparse","fa_q_rows","fa_n_kv","fa_n_kv_eff","fa_sel_cap",
           "fa_shape_digest","fa_anom","fa_mask_rows","fa_mask_finite","fa_mask_nonzero_finite"]
# NOTE order = TSV cols 54..64 (gate reads $54 branch $55 sparse $56 q_rows); the analyzer
# accesses by NAME, and s804_analyze reads names from header -> keep canonical names, order here as in probe_spec.
NONFA = dict(fa_branch=0, fa_sparse=0, fa_q_rows=-1, fa_n_kv=0, fa_n_kv_eff=0, fa_sel_cap=-1,
             fa_anom=0, fa_shape_digest="0000000000000000", fa_mask_rows=0, fa_mask_finite=0,
             fa_mask_nonzero_finite=0)
T0 = 1768800000.0

def gen_arm(arm, passv, ncols, nR, comp, wall_s, prompt_ms, sha, probe_on, census_on):
    rows, seq = [], [0]
    def nr(dev, ts, n_computed, n_fa=0, n_gdn=0, n_gdn_replay=0, n_lm_head=0, wall_us=1000,
           host_us_fa=100, anom=0, row_kind="decode", **fakw):
        seq[0] += 1
        r = dict.fromkeys(COLS53, 0)
        r.update(seq=seq[0], epoch_ns=int(ts), dev_id=dev, dev_name="d%s" % dev, dev_phys="p%s" % dev,
                 n_computed=n_computed, n_gdn=n_gdn, n_gdn_replay=n_gdn_replay, n_lm_head=n_lm_head,
                 n_fa=n_fa, wall_us=wall_us, host_us_fa=host_us_fa, cov_gap=0, row_kind=row_kind)
        r.update(NONFA); r["fa_anom"] = anom; r.update(fakw)
        return r
    replay = 1 if passv == "verify" else 0
    for dev in ("0", "1"):
        B = 1 if dev == "0" else 2
        # warm FA rows before request window (dense, non-sparse)
        for k in range(4):
            rows.append(nr(dev, (T0 - 30 + k*0.1)*1e9, 1, n_fa=1, wall_us=900,
                fa_branch=4 if dev == "0" else 9, fa_q_rows=1, fa_n_kv=512, fa_n_kv_eff=512,
                fa_shape_digest="warndig%sa" % dev))
        # prefill dense FA rows (q>4, branch 6) just before end of prompt processing
        for k in range(6):
            rows.append(nr(dev, (T0 + prompt_ms/1000.0 - 4 + k*0.2)*1e9, 2048, n_fa=1, wall_us=8000,
                row_kind="ubatch", fa_branch=6, fa_q_rows=999, fa_n_kv=1000+k, fa_n_kv_eff=1000+k,
                fa_shape_digest="pfdig%sa" % dev))
        # 48 prefill G' rows inside [lo,hi] (0.5s before rounds) -> exercise trim on verify
        pf_g = prompt_ms/1000.0 - (0.5 if passv == "verify" else 30.0)  # decode: before lo -> excluded
        for j in range(30):  # stray count NOT a multiple of 48 (real prefill strays can't be 48-aligned)
            rows.append(nr(dev, (T0 + pf_g + j*0.002)*1e9, 2048, n_gdn=1, n_gdn_replay=replay,
                           wall_us=900, row_kind="ubatch", anom=16 if replay else 0))
        rt = T0 + prompt_ms/1000.0 + 1.0
        step = 0.35 if passv == "verify" else 0.090
        for r48 in range(nR):
            for j in range(48):
                rows.append(nr(dev, (rt + r48*step + j*0.0015)*1e9, 1, n_gdn=1, n_gdn_replay=replay,
                               wall_us=800, anom=16 if (passv == "verify" and j % 2) else 0))
            for j in range(4):
                e = (rt + r48*step + step*0.5 + j*0.001)*1e9
                nk = 109158 + r48
                if passv == "decode":
                    fkw = dict(fa_branch=B, fa_q_rows=1, fa_sparse=1, fa_n_kv=nk, fa_n_kv_eff=2560,
                               fa_sel_cap=2051, fa_shape_digest=["aaaa11112222aa","bbbb33334444bb"][(r48+j) % 2])
                    ncomp = 1
                elif dev == "0":
                    fkw = dict(fa_branch=4, fa_q_rows=4, fa_n_kv=nk, fa_n_kv_eff=nk,
                               fa_shape_digest=["cccc55556666cc","dddd77778888dd"][(r48+j) % 2])
                    ncomp = 4
                else:
                    br, q = (9, 4) if j < 3 else (8, 2)
                    fkw = dict(fa_branch=br, fa_q_rows=q, fa_n_kv=nk, fa_n_kv_eff=nk,
                               fa_shape_digest=["eeee9999aaaeee","ffffbbbbcccfff"][(r48+j) % 2])
                    ncomp = q
                rows.append(nr(dev, e, ncomp, n_fa=1, wall_us=15000 if passv == "verify" else 12000,
                               host_us_fa=200, **fkw))
            if passv == "verify":
                e = (rt + r48*step + step*0.68)*1e9
                rows.append(nr(dev, e, 4, n_fa=2, wall_us=3000, fa_branch=4, fa_q_rows=4,
                               fa_n_kv=1000, fa_n_kv_eff=1000, fa_shape_digest="drafter%dig" % int(dev)))
            rows.append(nr(dev, (rt + r48*step + step*0.8)*1e9, 1, n_lm_head=1, wall_us=400))
    rows.sort(key=lambda r: (r["dev_id"], r["epoch_ns"]))
    for i2, r in enumerate(rows, 1): r["seq"] = i2
    names = COLS53 + (FA_COLS if ncols == 64 else [])
    with open(os.path.join(ROOT, "census", arm + ".tsv"), "w") as f:
        f.write("\t".join(names) + "\n")
        for r in rows: f.write("\t".join(str(r[n]) for n in names) + "\n")
    d = os.path.join(ROOT, "runs", arm); os.makedirs(d, exist_ok=True)
    json.dump(dict(t0=T0, prompt_ms=prompt_ms, wall_s=wall_s, completion_tokens=comp,
                   predicted_tps=round(comp/wall_s, 3), content_sha256=sha),
              open(os.path.join(d, "requests.jsonl"), "w"))
    open(os.path.join(d, "conditions.txt"), "w").write(
        "fa_probe=ACTUAL GGML_SYCL_FA_PROBE=%s\ncensus=ACTUAL GGML_SYCL_GRAPH_CENSUS=%s\n"
        "mkl_fa_debug=ACTUAL GGML_SYCL_MKL_FA_DEBUG=%s\nenv=GGML_SYCL_SPARSE_FA=1 X=2\n" % (
        "1" if probe_on else "unset", ("/x/%s.tsv" % arm) if census_on else "unset", "unset"))
    open(os.path.join(d, "census_on_evidence.txt"), "w").write(
        "banner_lines_p006=3 banner_lines_p008=%d\ncols=%d\nrows=%d\n" % (1 if probe_on else 0, ncols, len(rows)))
    open(os.path.join(d, "c1_gate.txt"), "w").write(
        "rows=0 fa_rows(q!=-1)=0 nonFA_bit4sentinel=0\n"
        "FATAL branch=-1:0 []\nFATAL FArow anom!=0:0 []\nFATAL nonFA anom outside{0,16}:0 []\n"
        "FATAL sparse&branch{7,8,9}:0 []\nFATAL branch_out_of_range(-1..9):0\n"
        "WARN sparse&!(eff<n_kv):0 []\nWARN sparse&eff!=2560:0 []\nWARN sparse&cap!=2051:0 []\n"
        "C4(measured) mask_cols_nonzero_rows:0 []\nGATE_VERDICT: PASS\ngate_rc=0 mode=%s\n" % ("measured" if probe_on else "off"))
    for jf in ("jit_before.txt", "jit_after.txt"):
        open(os.path.join(d, jf), "w").write("neo_cache_files=398 neo_cache_kb=731680 at=x\n")
    open(os.path.join(d, "assert_scan.txt"), "w").write("assert_or_UR=0\n")
    open(os.path.join(d, "greedy_sha_evidence.txt"), "w").write("GREEDY_VERDICT: MATCH\n")
    with open(os.path.join(d, "vram_poll.tsv"), "w") as f:
        for k in range(10):
            used = 6e9 + k*3e9
            f.write("ts MOD drv=0 dev=0 mod=0 size=25669140480 free=%d keep=1\n" % (25669140480 - used*0.6))
            f.write("ts MOD drv=1 dev=0 mod=0 size=17079205888 free=%d keep=1\n" % (17079205888 - used*0.4))
            f.write("ts OK used=%d total=42748346368\n" % used)
    if passv == "verify":
        open(os.path.join(d, "acceptance_lines.txt"), "w").write(
            "5.18 I slot print_timing: draft acceptance = 0.66667 (   20 accepted /    30 generated), mean len =  3.00\n")
    return rows

SHA108 = "a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72"
SHASH  = "ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630"
gen_arm("w2_k108_verify_on", "verify", 64, 12, 32, 1012.1, 1007691, SHA108, True, True)
gen_arm("w2_k108_decode_on", "decode", 64, 32, 32, 980.4, 977298, SHA108, True, True)
gen_arm("w2_k108_warm_off", "verify", 53, 12, 32, 1010.0, 1007000, SHA108, False, True)
d = os.path.join(ROOT, "runs", "w2_short_censoff"); os.makedirs(d)
json.dump(dict(t0=T0, prompt_ms=800, wall_s=11.0, completion_tokens=64, predicted_tps=5.8, content_sha256=SHASH),
          open(os.path.join(d, "requests.jsonl"), "w"))
open(os.path.join(d, "conditions.txt"), "w").write(
    "fa_probe=ACTUAL GGML_SYCL_FA_PROBE=unset\ncensus=ACTUAL GGML_SYCL_GRAPH_CENSUS=unset\n"
    "mkl_fa_debug=ACTUAL GGML_SYCL_MKL_FA_DEBUG=unset\nenv=GGML_SYCL_SPARSE_FA=1 X=2\n")
open(os.path.join(d, "census_off_probe.txt"), "w").write("new_files=[]\np008_probe_lines=0\nserver_log_p006_census_lines=0\n")
for jf in ("jit_before.txt", "jit_after.txt"):
    open(os.path.join(d, jf), "w").write("neo_cache_files=398 neo_cache_kb=731680 at=x\n")
open(os.path.join(d, "assert_scan.txt"), "w").write("assert_or_UR=0\n")
open(os.path.join(d, "greedy_sha_evidence.txt"), "w").write("GREEDY_VERDICT: MATCH\n")

tl = ["2026-12-19T11:00:00.000Z BATCH_START runs='w2_k108_warm_off w2_k108_verify_on w2_k108_decode_on w2_short_censoff'"]
fmt = lambda s: "2026-12-19T%02d:%02d:%02d.000Z" % (s//3600, (s%3600)//60, s%60)
for i2, (a, load) in enumerate([("w2_k108_warm_off", 15), ("w2_k108_verify_on", 16),
                                ("w2_k108_decode_on", 14), ("w2_short_censoff", 13)]):
    t = 11*3600 + i2*1200
    for off, ev in [(0, "%s start variant=v probe=1 census=1 npred=32 fixture_sha=abc"),
                    (16, "%s server_healthy variant=v load_s=" + str(load) + " pid=1"),
                    (17, "%s vram_postload OK used=35000000000 total=42748346368 pagecache_kb=1000000"),
                    (18, "%s request_send npred=32"), (1018, "%s request_done rc=0 wall_total_s=1000"),
                    (1030, "%s jit_pre_evidence pagecache_kb=1200000"), (1040, "%s end rc=0")]:
        tl.append("%s " % fmt(t+off) + (ev % a))
tl.append("2026-12-19T12:20:00.000Z BATCH_DONE all-ok")
open(os.path.join(ROOT, "timeline.txt"), "w").write("\n".join(tl) + "\n")

MAP = {1:"DPAS",2:"DPAS",3:"MKL",4:"DPAS",5:"DPAS",6:"MKL",7:"ONEDNN",8:"VEC",9:"TILE"}
hist = collections.Counter()
with open(os.path.join(ROOT, "census", "w2_k108_decode_on.tsv")) as f:
    for r in csv.DictReader(f, delimiter="\t"):
        if int(r["fa_q_rows"]) == -1: continue
        hist[MAP[int(r["fa_branch"])]] += 1
n = sum(hist.values())
lines = ["FA-DISP cross-check", "fa_disp_lines=%d" % n, "-- kernel name histogram:"] + \
        ["      %d %s" % (v, k) for k, v in sorted(hist.items())]
open(os.path.join(ROOT, "runs/w2_k108_decode_on/fa_disp_evidence.txt"), "w").write("\n".join(lines) + "\n")
print("synthetic tree rebuilt (real schema); decode hist:", dict(hist), "n:", n)
