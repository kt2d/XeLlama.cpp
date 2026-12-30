#!/bin/bash
cd /mnt/nvme/.task003/decfa1
E=evidence
grep -E "CELL .* rc=|DET rc=|I_OBSERVE|SL16|SL65|AB_OFF|AB_ON|CRL3 STOP|LADDER|CRL3_VERIFY|ANCHOR|IDLE|PHASE" $E/window_w1-decfa1-attr-20261214.log
echo ===ANALYZE===
python3 tools/py/analyze.py $E w1-decfa1-attr-20261214 2>&1 | grep -vE "first16|mod8"
echo ===ANCHOR-JSON===
for j in $E/w1-decfa1-attr-20261214_anchor_*.json; do
  echo "-- $j"
  python3 -c "import json,sys; rows=json.load(open('$j'))
for r in rows:
    tg=r.get('tg'); pp=r.get('pp')
    print('p',r.get('n_pref'),'n',r.get('n_gen'),'d',r.get('n_depth'),'tg',tg,'pp',pp)"
done
