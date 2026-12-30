# ablation_selection — QMAX=4 ablation 候補選定（S9-08・正本）

plan D4/S9-08 に基づく**ablation 候補表**（band 上端 ≥5% の成分のみ）と
W4/W5 発火宣言。分解表本体は `decomposition_qmax4.md`（同一スクリプト・diff=0 再現:
`determinism_evidence.txt`（同 dir）。機械生出力は `analysis-out.txt` §9。

## 1. 選定ハシゴ（実装決定・文書化対象）

D4 の「band 上端 ≥5% のみ ablation」を機械適用する前に、**確定済みの解決を再走させない**
ための優先順（result-007 裁定第 3・D4-3・F-09 の適用順。新規の発明ではない）:

- **(a) probe 解決が desk band に優先（F-09・D4-3）**: K3（idx_topk）/K5（copy）は
  ablation ではなく W1 probe で判別する計画。**desk share をゲート通過とみなさない**
  （result-007 裁定第 3）。→ 両クラスは候補空間から出る（§3）。
- **(b) close reading の移転**: result-007 の measured ceiling（S7-06/S7-07）は
  **production PATH が QMAX=4 で不変な場所でのみ現行読みとして移転**。
  生 census からの PATH 証明（decomposition_qmax4 §5）:
  short の FA slice wall/R は 13.96 ms == 13.96 ms（不変・span x1.000）、
  acceptance も生再計数で完全一致 → **short の close reading は現行**。
  40k/108k verify は候補グラフ幅 49→4 で device 作業そのものが変わった
  （FA slice wall/R 92.19→34.23 / 213.81→36.68 ms）→ **40k/108k の close reading は
  HISTORICAL（path-tagged）**。gate 判定に使わず、射程表示のみ表に残す。
- **(c) desk band 上端 U_prod（QMAX=4 分母・QMAX=4 probe の r）**: ≥5% → 候補。
  <5% → **上界レベルで閉じる**（U は slice-sum 楽観上界=KEEP screen。閉じる側への
  使用は上界が 5% に届かない場合のみ有効で、これは D4-2 の射程どおり）。

## 2. 候補表（band 値と 5% 判定つき。full 数値 = analysis-out.txt §6/§9）

| 成分 @ctx | L max | U_prod max（QMAX=4・生位置） | 解決 | W4/5 |
|---|---|---|---|---|
| lm_head @全ctx | 0.01% | **2.8%**（W2_n_short dev0・全ctx 最大は short） | desk 上界 <5% → **close（上界レベル）**。result-007 §5 の close(desk) が現行（分母 short 不変） | no |
| fa @short | 0.23% | 14.0%（W2_n_short dev1） | **keep（measured 5.15 med・MARGINAL 縁）が移転**（path+acceptance 不変）。再 ablation は result-007 複製で窓節約 | no |
| **fa @40k** | 2.18% | **23.4%**（W2_d_k40 dev1） | close reading HISTORICAL。desk 上端 23.4% ≥5% → **ゲート OPEN** | **YES（W4）** |
| **fa @108k** | 2.04% | **24.7%**（W3_d_k108 dev1） | 同上（HISTORICAL）。desk 上端 24.7% ≥5% → **ゲート OPEN** | **YES（W5 条件発火）** |
| idx_topk @全ctx | 0.22% | 24.7%（co-slice で fa と同一 U） | **(a) probe 解決**: K3 bracket [0.49%, 6.21%]・held-declared-low 維持（§3） | no |
| gdn_conv @全ctx | 0.51% | 18.9%（W2_d_short dev1・全ctx 最大は short） | **close（measured 3.71 med・裁定）が移転**（short path 不変）。band 跨ぎ値（mean 9.66）は result-009 relay に保持（裁定第 3）。long-ctx は絶対 wall ほぼ一定・分母増で share 減（実測も short 以下） | no |
| copy @全ctx | 1.45% | 73.6%（screen 水増し） | **(a) probe 解決**: C8 unnamed=0.00%（両 ctx）→ 部材分離成立。gdn_state は 1.86% 束縛（F-11 注記つき）。クラス ablation 不能（R3）→ 残部材は S9-10 机上順位付け（§3） | no |
| small @全ctx | 2.60% | 76.5%（screen 水増し） | **close（measured 4.90 med・裁定）が移転**。band 跨ぎ値（mean 10.78）は relay 保持 | no |

注: 「全ctx 最大は short」の類（lm_head/gdn_conv/copy/small）は QMAX=4 実測でも成立
（wall ほぼ ctx 不変・分母増）。fa は verify 分母が縮む側なので 40k/108k を個別に評価した。

## 3. K3/K5 の扱い（候補ゼロへの寄与・暫定読み確定）

- **K3 idx_topk**: bracket 再計算 [0.49%, 6.21%]（宣言値と一致・S9-05 生から再現）。
  40k の q=49-full-slice 端点は物理排除（u49 > busy/R）。**5% と交差しうる唯一の端は
  short_decode q=49 上端（6.21%）**。判定: **held-declared-low 維持**。
  desk band（14.0–24.7%）は F-09 でゲートに不使用。K3-B（in-situ op-bracket）は
  p009-probe 未実装で、これ以上の判別は本 packet の窓では不能（R3 再現歴）。
  → **W4/W5 候補にしない**（D4-3）・S9-10 の順位付けに入れたまま。
- **K5 copy**: C8 再計算で named 93.26–99.49%・gdn_state 0.51–6.74%・**unnamed 0.00%**
  （chk/spill/orphan=0・4 本全整合）。result-007 の「先に census split が必要」は**充足**。
  gdn_state は packet-006 の 1.86% 束縛が現行（F-11: pre-QMAX 分母の値。decode 路の分母は
  QMAX=4 で不変なので decode 分母でのみ引用。verify 分母では re-base 要）。
  → **W4/W5 候補にしない**（ablation 不能クラス）。判別結果は S9-10 へ。

## 4. 発火宣言

- **CANDIDATES = fa@40k, fa@108k**（候補ゼロではない）。
- **W4（S9-09・short/40k ablation）: 発火**。選定成分 = **fa**（40k の desk 上端 23.4% ≥5%、
  旧 measured 37.71% の QMAX=4 読み替えが必要 — 40k の verify 路 device 作業は
  x1.374 縮小しており旧 ceiling は現行でない）。short の fa は移転読み（5.15 keep）が
  現行なので、W4 は 40k の matched 再実測に集中できる（short 腕を窓に含めるかは S9-09 の
  窓設計判断。トレンド short→40k→108k の新点として参考价值あり）。
- **W5（108k ablation）: 条件発火の「条件」は机上帝義では成立**。S9-09 の条件
  （「W4 の band 残留または 108k で share が 5% を跨ぐ／増える兆候」）に対し、
  **108k FA 残存 share が QMAX=4 実測で med-span 20.46%（dev1・census-ON）と 5% を明確に跨っている**
  — 兆候は W3 生データで既に成立。発火の実決定は W4 結果後（S9-09）。
  非発火の場合の「不発火理由の数値」には本表の対応行を転用できる。
- **band 跨ぎ（±0.5pp）時の手順**（S9-09 受理条件・R4 前例）: 該当腕停止→セッション内報告→
  オーナー待ち。本表で MARGINAL 縁にある既存行は fa@short（5.15・measured・縁注記）のみで、
  これは ablation 再走対象外（§2）。

## 5. 射程・誤差向き

- 候補表の U_prod は**上界 screen レベル**（co-slice/fusion 頭・D4 誤差向き・result-007 の
  乖離先例 K4 3.71 vs 18.9）。keep 側は「上界_screen を通した」までの宣言で、
  実装節約の保証ではない（result-007 §6）。close 側（lm_head 2.8%）のみ上界レベルの閉文。
- 108k verify の share 分母（mean 210.1 ms）は med（179.3）比 ~13% の deflate。
  med-span share では fa@108k の desk U はさらに高い（§2 は conservative 側）。
- acceptance 路交絡（result-007 §4-3）は W4 で継承（ablation 腕の受容崩壊・instrument 読み）。
- 候補は FA 経路内部の作業に対する screen であって「FA 本体を消す」提案ではない。
