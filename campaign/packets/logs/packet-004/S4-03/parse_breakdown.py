#!/usr/bin/env python3
# parse_breakdown.py SERVER_LOG OUT_PREFIX  (S4-03, F-02: kind=node line head + key anchors)
# Block-aware: the patch emits BEGIN/END around every sched_reserve() invocation; blocks are
# labelled by order and bracketing sched_reserve INFO lines (compute buffer size etc.).
import re, sys, json, collections
log, pref = sys.argv[1], sys.argv[2]
node_re = re.compile(r'kind=node idx=(\d+) name=(.*?) op=(\S+) ne=\[([^\]]*)\] nbytes=(\d+)')
begin_re = re.compile(r'BEGIN graph nodes = (\d+)')
end_re = re.compile(r'END nodes_total = ([\d.]+) MiB')
blocks = []
cur = None
res_lines = []   # existing sched_reserve INFO lines with line numbers
with open(log, encoding='utf-8', errors='replace') as f:
    for lno, ln in enumerate(f, 1):
        if 'sched_reserve' in ln or 'compute buffer size' in ln or 'reserve took' in ln:
            res_lines.append((lno, ln.rstrip()[:180]))
        m = begin_re.search(ln)
        if m:
            cur = {'begin_n_nodes': int(m.group(1)), 'begin_line': lno, 'nodes': [],
                   'end_MiB': None, 'end_line': None}
            blocks.append(cur)
            continue
        if 'kind=node ' in ln:
            m = node_re.search(ln)
            if m is None:
                print('PARSE-MISS line %d: %s' % (lno, ln[:140]), file=sys.stderr)
                continue
            if cur is None:
                print('ORPHAN node line %d' % lno, file=sys.stderr)
                continue
            idx, name, op, ne, nbytes = m.groups()
            cur['nodes'].append({'idx': int(idx), 'name': name, 'op': op, 'ne': ne,
                                 'nbytes': int(nbytes)})
            continue
        m = end_re.search(ln)
        if m and cur is not None:
            cur['end_MiB'] = float(m.group(1))
            cur['end_line'] = lno

with open(pref + '_breakdown.tsv', 'w') as w:
    w.write('block\tidx\tname\top\tne\tnbytes\n')
    for bi, b in enumerate(blocks):
        for r in b['nodes']:
            w.write('%d\t%d\t%s\t%s\t%s\t%d\n' % (bi, r['idx'], r['name'], r['op'], r['ne'], r['nbytes']))

summ = {'log': log.rsplit('/', 1)[-1], 'n_blocks': len(blocks), 'blocks': []}
for bi, b in enumerate(blocks):
    total = sum(r['nbytes'] for r in b['nodes'])
    byop = collections.Counter()
    for r in b['nodes']:
        byop[r['op']] += r['nbytes']
    top = sorted(b['nodes'], key=lambda r: -r['nbytes'])[:15]
    blk = {
        'block': bi, 'begin_line': b['begin_line'], 'end_line': b['end_line'],
        'BEGIN_n_nodes': b['begin_n_nodes'], 'parsed_nodes': len(b['nodes']),
        'parsed_MiB': round(total / 1048576.0, 2),
        'END_nodes_total_MiB': b['end_MiB'],
        'top15': [(r['name'], r['op'], r['ne'], r['nbytes']) for r in top],
        'by_op_MiB': {op: round(bb / 1048576.0, 2) for op, bb in byop.most_common(25)},
    }
    summ['blocks'].append(blk)
summ['existing_sched_reserve_lines'] = res_lines[:80]
with open(pref + '_summary.json', 'w') as w:
    json.dump(summ, w, indent=1, ensure_ascii=False)
for bi, b in enumerate(blocks):
    total = sum(r['nbytes'] for r in b['nodes'])
    print('block %d: begin=%d parsed=%d sum=%.2f MiB END=%s (lines %s-%s)' %
          (bi, b['begin_n_nodes'], len(b['nodes']), total / 1048576.0, b['end_MiB'],
           b['begin_line'], b['end_line']))
    empty = sum(1 for r in b['nodes'] if not r['name'].strip())
    if empty:
        print('  empty-name nodes: %d' % empty)
