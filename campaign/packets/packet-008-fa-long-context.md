# パケット008: FA long-context 経路の削減

前提シート v1。packet-007 result-007（tip 805bb1dd4）を受けた次 packet。
開始前に世代 6→7 ローテーションと、Arc SSH 再利用の再承認
（packet-008 限定）を済ませること。

## 背景

- packet-007 の分解で、5% ゲートに残ったのは FA の
  long-context 経路だけだった。
- FA slice wall: short 8.8% → 40k 35.8% → 108k 54.0%。
- ablation 実測 ceiling: short 5.15%（縁）→ 40k 37.71% →
  108k 60.19%。楽観上界だが、長文脈では支配項である。
- QSA は mask 型で、FA 自体は dense 形状のまま全 KV を読む
  可能性がある。top-k で選ばれていない行まで読んでいるなら、
  そこが削減余地である。

## 作業1: 発火と読み量の確定

本番形状（B60+A770 tensor split 6,4、UD-Q4_K_M、QSA、
KV q8_0/q4_0、DFlash n-max 3、JIT）で short / 40k / 108k の
decode / verify について次を確定する。

- 実際に発火している FA カーネル（sparse / MKL / DPAS sg8 /
  VEC / TILE 等）と、その選択条件
- top-k 選択行数・mask 密度・実際に読んでいる KV バイト数
- 選択行だけ読む場合との比（無駄読み倍率）
- デバイス別（B60 / A770）の FA 時間と片側待ち

## 作業2: 設計メモ

作業1の結果で次を比較し、1案に絞る。

- row-list / gather 型 FA（top-k 行だけ読む）
- block-sparse 型（mask で全滅するタイルを飛ばす）
- 既存 sparse FA 経路の decode 側発火条件の修正
- split-K / デバイス分割の見直し

各案に、期待削減（108k / 40k の round 比）、正確性リスク、
実装量を付けること。

## 作業3: 実装と測定

- opt-in env ゲート、default off。本番形状を変えない。
- 正確性: greedy 一致、needle（異常帯含む）、top-k 選択の不変。
  数値差が出る場合は許容範囲を事前に宣言する。
- 速度ゲート: 108k verify round で 10% 以上、40k で 5% 以上の
  削減を目標とする。届かなければ理由と実測上界を記録して閉じる。
- acceptance / mean len を併記し、round 時間で判定する。

## 停止条件

- 前提ドリフト、正確性の崩れ、計器が本番形状を変える場合は
  止めて報告する。
- merge と本番 restart は owner のみ。計測資産は保持・非 merge。
- 数えた行数・ノード数は生ファイルで再計数照合する。

## 成果物

発火・読み量表 + 設計メモ + diff + 測定ログ + 10行判定。
各 GPU 窓の予想所要時間と最長無音区間を明記すること。
