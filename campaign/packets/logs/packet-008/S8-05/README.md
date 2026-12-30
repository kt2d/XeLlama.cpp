# S8-05 — 発火・読み量表の確定（デスクのみ・作業1 成果物）

Executed 2026-12-19 (desk only — no GPU window, no Arc SSH). Inputs: S8-03 (W1) / S8-04 (W2)
raw 64-col census TSVs + per-run `requests.jsonl`, plus read-only raw recount of packet-007
S7-02/S7-03 census for the S7 cross-check. Round/selector logic ported from
`../S8-04/analysis/s804_analyze.py` (S7-02 finalized definitions lineage).

Reproduce the canon table:

```bash
python3 analysis/fa_reads.py > analysis/fa_reads_out.txt 2>&1   # final run rc=0 / FAIL=0
```

## Deliverables

- `analysis/fa_reads.md` — **正本表**（作業1 成果物）: (a) 発火カーネル 12 区画 仮説→実測確定
  + 補助行、(b) top-k 選択行数・mask 密度（ctx×pass×dev）、(c) 論理読取 KV バイト・無駄読み倍率
  （D2 運用的定義・誤差向き/上界射程 名指し）、(d) デバイス別 FA 時間・片側待ち + S7-04 突合、
  (e) 整合検算、(f) 早期終了分岐判定、(g) S8-06 への引き継ぎ。全数値に条件タグと 論理/実測 タグ。
- `analysis/fa_reads.py` — 再現スクリプト（全 count 生再計数・assert 内蔵）。
- `analysis/fa_reads_out.txt` — 最終実行出力（FAIL COUNT = 0）。

## Headline findings (all recounted from raw TSV; FAIL=0)

1. **発火 12/12 区画 確定**（仮説→実測のズレは 40k n_kv 39,727→実測 40,192 のパディング補正のみ）。
   verify は ≤108k で常に dense full-n_kv 読み（A770: q=4→TILE・q=2→VEC・q=1→decode 側 sparse=
   MEASURED-CORRECTION-2 再確認 15 行/窓・dev）。decode@40k/108k は常に sparse gather 2560 行。
2. **無駄読み倍率**: verify 108k **53.30×** / 40k **19.60×**（論理 2549.3 / 1015.2 MiB/round vs
   選択相当 52.1 MiB）、decode **1.248×**（gather 内密度 0.801）、short 1.00（構造オフ・対照）。
3. **早期終了分岐 = 該当なし**（倍率 ≒1 でない／FA 皿 54.2%（108k verify A770 span 比）で
   ゲート不到達も示せない）→ S8-06 は正設計メモで継続。
4. **整合検算 全セル PASS**（論理バイト÷microbench 1MiB 帯域 ≼ F slice wall。最狭は B60-108k-verify
   2.45×; A770 verify は 14× 余裕 → A770 dense は読み帯域でなくカーネル律速の含意）。
5. **S7 差分説明完了**: F wall 平均 |Δ|≤0.38%（11/12 セル ≤0.26%）。唯一の外れ 108k decode A770
   −3.94% は単一の dense prefill-tail round のゆらぎ（S7 最大 round 290.07 ms・中央値は 12.14=12.14 ms
   で完全一致・中央値基準全セル |Δ|≤0.35%）。round 数・span・busy も全一致。
6. R1/C1/C3 carry 準守: FA 行 anom≠0 = 0、非 FA anom∉{0,16} = 0、sparse∧{7,8,9} = 0、
   digest はデバイス別 2 系列交互（in-bin 使用限定）。

## Constraints honored

- No GPU, no SSH, read-only inputs; nothing written outside `S8-05/`.
- Cited constants carry sources (premise-sheet §本番構成 KV 26.0 KiB/token:33; fa_dispatch
  gather/閾値; S6-04 microbench 1MiB bucket — handoff の「45.3/51.8 GB/s @256KiB」は実在せずと
  判定し正本から差し替え）。
- Never summed per-device shares (D4); gap = host-wait upper bound (census fprintf 代込み)。
