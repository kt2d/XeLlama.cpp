#!/usr/bin/env python3
# S6-05P analysis: decode-window round times from raw census TSVs (probe vs matched baselines).
# Round definition per S6-05: 48 consecutive verify rows (n_gdn_replay>0) in decode window
# (window start = requests.jsonl t0 + prompt_ms/1000, host clock).
import csv, json, statistics, sys
from collections import Counter

def load(tsv_path, req_path):
    rec = json.loads(open(req_path).readlines()[-1])
    win_end_ns = (rec['t0'] + rec['prompt_ms']/1000.0) * 1e9
    rows = []
    with open(tsv_path) as f:
        rd = csv.DictReader(f, delimiter='\t')
        for r in rd:
            if int(r['n_gdn_replay']) > 0 and int(r['epoch_ns']) > win_end_ns:
                rows.append({k: r[k] for k in ('dev_id','epoch_ns','n_cpy','n_get_rows','wall_us','gdn_tokens_max','copy_bytes')})
    return rec, rows

def per_dev(rows):
    d = {}
    for r in rows:
        d.setdefault(r['dev_id'], []).append(r)
    out = {}
    for dev, rs in d.items():
        rs.sort(key=lambda r: int(r['epoch_ns']))
        n = len(rs)
        rounds, rem = divmod(n, 48)
        wall = [int(r['wall_us']) for r in rs]
        cpyv = Counter(r['n_cpy'] for r in rs)
        grv = Counter(r['n_get_rows'] for r in rs)
        gtm = Counter(r['gdn_tokens_max'] for r in rs)
        # round spans: round i starts at rs[48*i], span to next round start
        spans = [(int(rs[48*(i+1)]['epoch_ns']) - int(rs[48*i]['epoch_ns']))/1e6 for i in range(rounds-1)]
        out[dev] = dict(rows=n, rounds=rounds, rem=rem, wall_sum_us=sum(wall),
                        wall_per_round_us=sum(wall)/rounds if rounds else 0,
                        span_med_ms=statistics.median(spans) if spans else 0,
                        span_sum_ms=sum(spans), n_spans=len(spans),
                        cpy_dist=dict(cpyv), gr_dist=dict(grv), gtm_dist=dict(gtm),
                        bytes_sum=sum(int(r['copy_bytes']) for r in rs))
    return out

runs = {
  'probe':  ('/tmp/opencode/s605p/pull/census/probe_verify.tsv', '/tmp/opencode/s605p/pull/runs/probe/requests.jsonl'),
  'base':   ('/tmp/opencode/s605p/pull/census/base_verify.tsv', '/tmp/opencode/s605p/pull/runs/base/requests.jsonl'),
  'S604orig': ('/workspaces/XeLlama.cpp/campaign/packets/logs/packet-006/S6-04/arc_evidence/census/short_verify_on.tsv',
               '/workspaces/XeLlama.cpp/campaign/packets/logs/packet-006/S6-04/arc_evidence/runs/short_verify_on/requests.jsonl'),
}
res = {}
for name, (tsv, req) in runs.items():
    rec, rows = load(tsv, req)
    res[name] = per_dev(rows)
    res[name]['_req'] = {k: rec.get(k) for k in ('completion_tokens','prompt_ms','predicted_ms','predicted_tps','content_sha256')}

devmap = {'0':'B60','1':'A770'}
print('=== decode-window verify rounds (48-row), per device ===')
for name in ('probe','base','S604orig'):
    for d in ('0','1'):
        m = res[name][d]
        print(f"{name:9s} {devmap[d]} rows={m['rows']} rounds={m['rounds']}(rem{m['rem']}) "
              f"wall_sum_ms={m['wall_sum_us']/1000:.3f} wall_per_round_ms={m['wall_per_round_us']/1000:.3f} "
              f"span_med_ms={m['span_med_ms']:.2f} span_sum_ms(n-1={m['n_spans']})={m['span_sum_ms']:.1f} "
              f"cpy={m['cpy_dist']} get_rows={m['gr_dist']} gtm={m['gtm_dist']} MB={m['bytes_sum']/1e6:.1f}")
print()
def sav(p, b): return (1 - p/b) * 100
print('=== savings 1 - probe/baseline ===')
for d in ('0','1'):
    p, b = res['probe'][d], res['base'][d]
    print(f"{devmap[d]} wall_sum_savings={sav(p['wall_sum_us'], b['wall_sum_us']):+.2f}%  "
          f"per_round={sav(p['wall_per_round_us'], b['wall_per_round_us']):+.2f}%  "
          f"span_savings(n-1 spans)={sav(p['span_sum_ms']/max(p['n_spans'],1), b['span_sum_ms']/max(b['n_spans'],1)):+.2f}%")
# combined (sum of both devices = total census device time in decode-window rounds)
pw = res['probe']['0']['wall_sum_us'] + res['probe']['1']['wall_sum_us']
bw = res['base']['0']['wall_sum_us'] + res['base']['1']['wall_sum_us']
pr_ = pw / (res['probe']['0']['rounds'] + res['probe']['1']['rounds'])
br_ = bw / (res['base']['0']['rounds'] + res['base']['1']['rounds'])
print(f"COMBINED wall_sum_savings={sav(pw, bw):+.2f}% (probe rounds {res['probe']['0']['rounds']}/{res['probe']['1']['rounds']} vs base {res['base']['0']['rounds']}/{res['base']['1']['rounds']})")
print(f"COMBINED per_round(dev-round unit)={sav(pr_, br_):+.2f}%")
# day-over-day: base re-run vs S6-04 original
print('=== day-over-day sanity (base re-run vs S6-04 original) ===')
for d in ('0','1'):
    b, o = res['base'][d], res['S604orig'][d]
    print(f"{devmap[d]} wall_sum {b['wall_sum_us']/1000:.1f} vs {o['wall_sum_us']/1000:.1f} ms -> delta {sav(b['wall_sum_us'], o['wall_sum_us']):+.2f}% (negative=base re-run faster)")
