# S6-05P 節約率メトリクス分解（round=decode 窓内連続 48 行・S6-05 検証済定義。生 TSV から再計算）

window = requests.jsonl `t0+prompt_ms`（プロンプト終了）。verify 行 = `n_gdn_replay>0`。
capture: probe 24 ラウンド (1152 行/dev・25 中 1 本は窓頭丸め)、base 19 ラウンド (912 行/dev・20 中 1 本同)。
span = ラウンド頭→次ラウンド頭（global。dev フィルタしても同一事象）。census wall_us = slice の entry+wait。

## 主指標（matched・フルラウンド head-to-head span）

| 指標 | probe | baseline (同一窓再走) | 節約率 1−probe/base |
|---|---|---|---|
| span 平均 (ms; n=23/18) | 143.81 | 146.54 | **1.86%** |
| span 中央値 (ms) | 141.75 | 143.94 | 1.52% |
| span 平均・各腕の 166 ms ホストストール除外 | 142.80 | 145.38 | 1.78% |
| dev 列別 span 節約 (B60 / A770) | — | — | 1.87% / 1.86% |

## 内訳（census device wall・GDN slice 部分。分母は device slice 時間で、round 時間ではない）

| dev | probe wall/round | base wall/round | 节约 (device-slice 分母) | 绝对削减 | round-span 分母換算 |
|---|---|---|---|---|---|
| B60 | 11.387 ms | 12.689 ms | 10.26% | 1.302 ms/round | 0.89% |
| A770 | 21.419 ms | 22.447 ms | 4.58% | 1.028 ms/round | 0.70% |
| 両 dev 合計 | — | — | — | 2.330 ms/round | 1.59% |

→ device 側の削減合計 2.33 ms/round は観測 span 削減 2.73 ms/round（平均）と整合
（tensor split のクリティカルパスは両 dev slice の逐次和）。

## 拒否する読み（開示）

- `predicted_ms / rounds`（server 生成時間÷ラウンド数）: probe 147.80 vs base 152.30 ms = **2.95%**。
  不正: 最終ラウンドの形状が非 matched（probe は受容崩壊で末尾 verify が小さく、最後の
  ラウンド実測長 110.9 vs 126.4 ms。head-to-head span はフルラウンドのみを測るため主指標から除外）。
- decode 窓 total/(n−1) は 3.22% だが同じ最終ラウンド汚染。
- 生 round 時間合計そのもの（probe 24・base 19 ラウンド）はラウンド数不一致で比較不能（開止のみ申告）。

## matched の妥当性

- baseline は S6-04 `short_verify_on` の**同一窓再走**（同日・同 bin build 12987＋libllama 062f6b6d、
  同 fixture sha・同 env8・同 flags）。acceptance 0.77193 (44/57)・mean len 3.32・content sha
  ae691a6e9137…（S6-04 と一致）・TSV 行数 5,717（一致）。
- 日跨ぎ差: census wall_sum B60 +0.27% / A770 +0.05%、span med 143.94 vs 144.06（0.08%）
  → ノイズフロア ≪ 観測効果 1.5–1.9%。

## 発火 signature（probe の中身の実測確認）

- decode 窓 verify 行 n_cpy: baseline 6 → probe **1**（全 1152 行）、n_get_rows 4 不変（gather 3+conv 1 は生存）。
- copy_bytes/round: B60 96.26 → 7.65 MB、A770 74.87 → 5.95 MB → **removable 5 cpy のバイトシェア 92.0%**
  （S6-05 (a′) の未確定事項を実測で確定。残り 1 cpy=conv-hist store）。
- probe 行数/ラウンド構造は baseline と同一（48 整除・gtm=4 主体・final のみ短命）。

## 判定

**total verify-round 節約（主指標）= 1.86% < 2.0%**（全 defensible 読み 1.5–1.9% で 2% 未満。
probe は融合機構オーバーヘッドゼロの楽観上界であり、実融合はこれを超えられない）
→ オーナー事前確定ラインにより **packet-006 は NO-GO 相当**（判断はオーナー/Row）。
