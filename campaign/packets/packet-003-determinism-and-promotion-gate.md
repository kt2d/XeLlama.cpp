# パケット003: 非決定性の切り分けと本番昇格ゲートの残件

前提シート v1。作業ブランチは `campaign-2026-12` @ `431b7ccf4`
（packet 002 merge 済み）から切る。

## 背景

- packet 002 で fused TOP_K_MASK（#33697）は採用ゲート3項目 PASS、
  `campaign-2026-12` へ merge 済み。
- F-01 は (b) 決着: ≥62k の greedy sha 割れは baseline 自体の
  run-to-run 非決定性で、kernel への反証ではない。
- 残件は2つ: ≤34k の一致が control-less（S-09）、
  ≥62k 非決定性の発生箇所が未特定。
- 本番 AOT/JIT（S-01）は owner 確認済みで JIT 確定（下記1）。
  XMX 論点 A/C の前提事実として使う。

## やること

1. **S-01 回収済み**: owner 確認 2026-12-16、本番に
   `GGML_SYCL_DEVICE_ARCH` の指定なし = **JIT 確定**。
   前提シートへその旨を反映すること。実測窓は開けたまま
   （本番停止中）でよい。owner 判断済み。
   本番起動構成も owner 確認済み（2026-12-16）: env に
   `ZES_ENABLE_SYSMAN=1` を含み、`-c` 指定なしでモデル既定
   ctx 262144（`n_ctx: 262144` 確認済み）、`-mg 0` 付き。
   前提シートとの差分として止めず、この事実で前提シート側を
   更新すること。
2. **≤34k repeat-control**: packet 002 の accuracy fixture
   （greedy 3 + needle 3腕）で、merge 前 baseline と merge 後を
   各2回走らせ、sha 一致が run-to-run で安定かを確認する。
3. **≥62k 非決定性の切り分け**: session fixture の step0
   （61,961 tok）で、同一バイナリ2回を最小単位として、
   次の腕を1つずつ変えて sha の安定/不安定を判定する。
   - DFlash off
   - tensor split → 単一デバイス（収まる範囲で）
   - sparse FA off（`GGML_SYCL_SPARSE_FA=0`）
   目的は原因の完全特定ではなく、どの層で入るかの粗い切り分け。

## ゲート

- 正確性: ≤34k の repeat-control で両腕とも安定し、腕間一致が保たれること。
- 切り分け: ≥62k の安定/不安定が腕ごとに判定できていること。
- 測定条件は前提シートの本番形状に一致させること（硬ゲート3）。
  acceptance / mean len は raw 記録。

## 停止条件

- ≤34k で run-to-run 不安定が出たら、その時点で止めて報告する
  （正確性ゲートの方法論自体が変わるため）。
- 前提ドリフトを見つけたら止めて報告する。

## 成果物

diff（あれば）+ 実測ログ + 10行判定。
本番昇格の可否はこのパケットの結果を受けて owner + Jolly が判断する。
XMX 3点（#32728/#32730/#31313）と #34190 はこのパケットに含めない。
