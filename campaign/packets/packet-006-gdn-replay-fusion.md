# パケット006: GDN replay 経路のコピー削減（inferzero #223 の机上確認から）

前提シート v1（2026-12-18 記録補完済み、`campaign-2026-12 @ 79ab8b248`）。
作業ブランチはその先端から切る。

## 背景と机上確認の結果

- inferzero #223（lact-lab、`ARC_GDN_SPEC_FUSE`）は、投機 verify 中に
  DeltaNet 層ごとに残っていた gates の別カーネルと rollback コピー群を
  消し、外部実測（Windows、2×A770、MTP）で大きな改善を報告した。
  ただし DFlash verify、Linux、Battlemage は未検証で、数値は参考のみ。
- XeLlama 本番は DFlash n-max 3 のため `n_rs_seq = 3`、Qwen3.8 は
  `rs_replay` 経路（committed state 1面 + pending 入力の replay）。
- 机上確認では、inferzero 側で消したものの一部は既に融合済み:
  - alpha gate の `ADD + SOFTPLUS + MUL` は SYCL fusion 済み。
  - conv history の concat / cont / cpy は `ssm_conv_window`
    融合カーネルがある（本番形状で発火するかは未確認）。
  - GDN state snapshot の cpy 融合
    （`ggml_sycl_try_gdn_cache_fusion`）もある。
- 一方、`rs_replay` の GDN op は `src[6]`（pending 入力）が付くため、
  上記 cpy 融合の冒頭で早期 return し、後段にある replay 用
  pending 入力 store 融合コードへ到達しない。つまり本番の
  DFlash verify 形状では、この融合は発火していない疑いが強い。
- `build_recurrent_attn_replay` は GDN 層ごとに、pending 入力の
  gather 3本（k / v / gate+beta）、new_state の cpy 1本、
  pending 入力 store の cpy 4本をグラフに積む。
  48層では verify 1 round あたり copy 系ノードが数百本規模になる。
  バイト量より launch 数と list cut の有無が論点。

## 作業1: 本番形状のノード census（実装前に必ず）

- 本番形状（tensor split 6,4、B60+A770、DFlash n-max 3、
  q8_0/q4_0、JIT）で、短文脈と長文脈（40k 級）の verify round と
  通常 decode round について、層種別ごとに数える:
  `GATED_DELTA_NET` / `SSM_CONV` / `CPY` / `GET_ROWS` / `CONT` /
  `CONCAT` の本数、デバイス別内訳、copy バイト量。
- 既存融合（alpha gate、conv window、GDN cache）の発火回数を
  実測で確定する。ログ追加は一時計器でよいが、数えた生データを残す。
- verify round 時間に占める copy 系の上限を見積もる。
  上限が round の 2% 未満なら、ここで NO-GO として閉じてよい。

## 作業2: replay 融合の設計メモ

- `ggml_sycl_try_gdn_cache_fusion` を replay op（`src[6]` 付き）へ
  広げ、committed state と pending 入力 store を GDN カーネルから
  直接書いて cpy 5本を消す形を設計する。
- 次を明示すること:
  - keep 有効時（verify の短い ubatch）と keep 無効時（prefill の
    長い ubatch）の両方で正しいこと。reserve 時のグラフ形状を
    変えないこと。
  - pending 入力を読む gather と store 先の重なり。gather を
    消せるか、残すなら理由。
  - tensor split 下で B60 / A770 両デバイスの slice 形状と
    stride 条件。matcher が片側だけ発火する形でも正しいこと。
  - 既存の到達不能コードを活かすか書き直すか。

## 作業3: opt-in 実装と実測

- env ゲート（例 `GGML_SYCL_GDN_REPLAY_FUSE`、既定 OFF）で
  段階導入する。OFF 時は従来と同一グラフ・同一出力。
- 正確性ゲート:
  - greedy 一致（短文脈、needle 3 arms 異常帯含む）。
  - DFlash acceptance / mean len を併記し、acceptance の
    変動で tok/s を語らない。verify round 時間を主指標にする。
  - rollback が実際に起きる条件（部分 accept）を含むこと。
- 速度ゲート:
  - verify round 時間（短文脈 / 40k 級）で改善が見えること。
  - session replay 総時間が悪化しないこと。
  - 通常 decode（投機なし）が悪化しないこと。
- A770 8-wide / B60 16-wide 両方の正しさ確認 arm を含める。

## 停止条件

- census で上限が小さい（round の 2% 未満）と分かれば NO-GO で閉じる。
- 出力がずれたら止めて報告する。速くても不採用。
- 前提ドリフトを見つけたら止めて報告する。
- #34190（案B）、W8 展開（案D）、indexer XMX 再開は含めない。
- merge と本番 restart は owner のみ。

## 成果物

census 表 + 設計メモ + diff + 実測ログ + 10行判定。
予想所要時間と最長無音区間を各 GPU 窓に明記すること。
