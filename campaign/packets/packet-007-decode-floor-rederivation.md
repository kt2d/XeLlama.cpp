# パケット007: decode 床の再導出（現行 QSA + DFlash verify 形状）

前提シート v1（2026-12-18 記録補完済み）。作業ブランチは
packet-006 result 反映後の `campaign-2026-12` 先端から切る。
開始前に世代 5→6 ローテーションを済ませること。

## 背景

- packet-002 の TOP_K_MASK 以外、キャンペーンの速度成果はまだ無い。
- packet-006 は GDN replay コピーの楽観上界が 1.86% で、
  事前確定した 2.0% ゲート未満のため NO-GO で閉じた。
- 小さいコピー削減を積む前に、現行構成の decode / verify round が
  何に支配されているかを測り直し、上界の大きい候補だけを残す。
  旧キャンペーンの分解は前提が違うため継承しない。

## 作業1: round 分解の実測

本番形状（B60+A770 tensor split 6,4、UD-Q4_K_M、QSA、
KV q8_0/q4_0、DFlash n-max 3、JIT）で、短文脈 / 40k / 108k 級の
verify round と、投機なし decode round を分解する。

最低限、次の成分を分けること。

- target の重み matvec / GEMM（量子化型別、lm head 含む）
- full-attention 層: QSA indexer、top-k / mask、FA 本体
- linear-attention 層: GDN 本体、conv、gate、state / pending コピー
- norm / elementwise / 小さい融合カーネル群
- DFlash drafter の round 内時間
- tensor split の同期・デバイス間転送・片側待ち
- host 側 launch、sampling、server 処理、同期待ち

デバイス別（B60 / A770）に分けること。round 総時間は遅い側と
同期で決まるため、デバイス別シェアを単純加算しない。

## 作業2: 上界表と候補の選別

- 成分ごとに「その成分を丸ごと消せた場合」の楽観上界を
  verify round 比で出す。推定には根拠と誤差の向きを付ける。
- 候補は上界 5% 以上のものだけを次 packet 候補として残す。
  2〜5% は、実装が小さく正確性リスクが低い場合のみ例外として
  理由を明記する。2% 未満は packet-006 と同じ扱いで閉じる。
- W8 展開（案D）、indexer f16 デカップリング、#34190 は
  この分解の結果を見てから判断する。本パケットでは実装しない。

## ゲート

- 測定条件タグを全数値に付ける。acceptance / mean len を併記し、
  tok/s だけで成分シェアを語らない。
- 数えた行数・ノード数は生ファイルで再計数照合する
  （packet-006 の教訓）。
- 独立再導出を 1 回入れる。算術乖離があれば止めて報告する。

## 停止条件

- 計器追加が本番形状を変える場合は止めて報告する。
  計器は opt-in / 計測専用ブランチに閉じる。
- 前提ドリフトを見つけたら止めて報告する。
- merge と本番 restart は owner のみ。

## 成果物

分解表（文脈長 × デバイス）+ 上界表 + 候補順位 + 10行判定。
各 GPU 窓の予想所要時間と最長無音区間を明記すること。
