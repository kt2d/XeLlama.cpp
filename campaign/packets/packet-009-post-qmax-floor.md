# packet-009: QMAX=4 本番化後の床の再導出と次候補選定

前提: packet-008 昇格完了（merge `1d0d5c21d`・campaign tip `2badfc287`・本番 start-server.sh に
`GGML_SYCL_SPARSE_FA_QMAX=4`・health スモーク PASS をオーナー実施、2026-12-20 確認）。
**push は 4 ref 未達のまま（`Permission denied (publickey)`・オーナー事項・分離）**。
開始承認: オーナーが packet-009 開始と packet-009 限定の Arc SSH 資格情報再利用を承認済み（2026-12-20）。
分解・境界規則の正本は `.workflow_doc/10_plan.md` 第 8 世代 v1（S9-01〜S9-12・D1〜D8）。

## なぜ今か
- 108k verify round が 389.48→179.32 ms（+53.96%）、40k 232.27→168.92（+27.27%）、short 不変（+0.22%）。
  分母が縮んだため、packet-007 で close/held だった成分の相対シェアが上がる（108k で約 2.17 倍、40k で約 1.37 倍）。
  gdn_conv / small / K3 idx_topk / K5 copy / FA 残存（K2′）の再評価が要る。
  **ゲート ON 状態の床の分解表は未作成**（result-008 §14 relay (b)）。
- short は分母不変だが、オーナー射程が short/40k/108k 分解を指示するため再確認対象に含める
  （band 残留 gdn_conv 3.71/9.66・small 4.90/10.78 の再判定を含む）。

## 作業（条項・順守順）
1. **本番観測を最初に置く**: QMAX=4 本番の稼働実測を**読み取り系のみ**で実施（health・起動状態・
   env 証拠〔権限壁なら読めなさ自体を証跡化し PROMOTION-RECORD §3 を env 正本として引用〕・
   軽量 completion 1 本を計測値に算入せず確認）。異常があれば即停止して報告（rollback の QMAX=1 判断はオーナーのみ）。
2. **base 系譜 canon を早期に設計する**: S7 系譜 greedy sha（short `ae691a6e…`／40k `d17ff43c…`／108k
   `a2433232…`）は QMAX 未設定（gate 前）世代の正典。QMAX=4 形状は「同値継承」宣言＋最初の GPU 窓頭の
   base 再現走で鎖を締める（新 sha を発明しない・不一致は即停止 → plan D2 の対応表）。
3. **K3/K5 判別 probe を最初に**（分解より前の GPU 窓 W1）: packet-007 で held の ceiling 計測。
   p007 の K 記号系を継承（K3 idx_topk / K5 copy）。ablation-safe な識別 probe または部材分離
   （K3=FA co-slice なしで切り出す計器、K5=copy クラスの census split・GDN replay copy 除外済み）。
   失敗時の出口（NOT MEASURABLE＋宣言済み上界）を設計に必須同梱（R3 2/2 前例）。
4. **short/40k/108k 分解は p007 資産を再利用**: census 系譜（`p007-census2`=`54dfcb425` →
   `p008-fa-meas`=`d29ab46d5` をベースに純加算の `p009-probe`・新規 kernel ゼロ）、S7 の分解手順
   （round 定義・matched span・median-primary・感度 line）・108k fixture（sha `a2324a90…ebcd02`）・
   greedy sha 系譜。本番前提 env8+QMAX=4 が packet-007 前提との唯一の系統差。
5. **ablation は desk-band ≥5% の構成要素のみ**（QMAX=4 の新しい分母で再計算した band。
   届かない成分は close 読みで確定・窓を使わない）。band 跨ぎ（±0.5pp）は止めてオーナー待ち。
6. **次候補の机上順位付け**（実装しない）: ①案 D W8 展開（prefill 本命・工数大・decode 退行と 262k 居住がゲート）
   ②容量削減（reserve ctx slice・packet-004 残件）③indexer f16 分離（packet-005 再開条件）
   ④commu_fast 無効化診断（b13491・needle/≥62k 切り分け用・速度主張なし）⑤#34190（配置連動・現配置では後回し）
   ＋ K3/K5 判別結果の候補昇り/held 維持。
7. **結末**: 「次の packet を 1 つ決める」か「本番観測のため pause」のいずれか。
   result-009 closing relay が判断に必要な事実を揃え、裁定はオーナー。

## 計器・境界
- 計器は `p009-probe`（`p008-fa-meas` 系譜の host 側純加算・env 既定 OFF・**MEASUREMENT ONLY — NEVER MERGE**）。
- **CR ゲート（S9-04C）PASS まで GPU 窓開放なし**（前世代前例）。Challenge は probe 設計後に 1 回 advisory。
  Test 独立再導出（乖離 0）は測定後の正式 step で、**dispatch は Row のみ**（Implement の自己検証を 35_test に書かせない）。
- ゲート読み正典は Δ1（dual-mode gate・合法ペア表 `{q1:{1,2},q2:{1,8},q3:{1,9},q4:{1,9}}`）と R1 読み（anom は FA 行）。

## GPU 窓（予想 wall time・最長無音の申告必須 — 総量は §オーナー待ち）
- W1 K3/K5 probe＋base 系譜確認（short+40k）: 30–50 分・無音 ~6 分（ハング再来時 cap 12 分/試行・最大 +24 分）
- W2 分解 short/40k: 15–30 分・無音 ~6 分
- W3 分解 108k: 45–70 分・無音 **~17 分**（108k prefill ~1,010 s 実績）
- W4 ablation 選定成分（short/40k）: 25–50 分・無音 ~6 分 ／ W5 108k ablation（条件発火）: 35–55 分・無音 ~17 分
- 本番 QMAX=4 が常時稼働のため、各窓はオーナーによる本番停止→実施→restart の調整を要する。

## 停止条件
- 前提ドリフト、正確さ崩壊（base sha 系譜不一致を含む）、本番形状を変える計測、
  guards が本番稼働を検出（=窓保留）。merge/restart/push はオーナーのみ。計測資産は保持・非 merge。
- 数えた行数・件数は raw から再抽出して照合する。GPU 窓ごとに予想 wall time と最長無音区間を明記する（実績も併記）。

## 成果物
本番観測記録、分解表（QMAX=4・pre-gate 系譜との対応表付き）、ceiling 表（ablation 実施分＋K3/K5 判別）、
次候補順位と根拠、Test 独立再導出 verdict、10 行判定、closing relay（結末判断が単独で可能）。
