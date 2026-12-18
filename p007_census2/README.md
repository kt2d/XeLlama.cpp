# p007_census2 — census v2（packet-007 一時計器・純加算拡張）

作成: 2026-12-18 / TASK-S7-01 Implement。正本の設計判断: `10_plan.md` v1 §D3（census v2 =
p006 census の純加算拡張・23 列スキーマ不変・末尾追加・env 据え置き既定 OFF）。
p006 計器の正本: `p006_census/README.md`（23 列・build 12987@`bba7cbd4e` で実測済）。

## 系譜と規律

- ブランチ `p007-census2` = `p006-gdn-fuse`@`bba7cbd4e` から切断（census 本体がそこにしか無い）。
- **計測専用**。merge 対象外・削除はオーナーのみ（packet-006 と同格の扱い）。
- env は既存 `GGML_SYCL_GRAPH_CENSUS` のまま（値 = 出力 TSV パス）。**未設定/空で完全無効**:
  ファイルを開かず、クロックを読まず、カウンタに触れず、TSV 出力ゼロ（静的 gate 両側、report.md）。
- ggml-sycl.cpp への diff は **+100/−3**。削除 3 行は TSV ヘッダ文字列・fprintf 書式・引数末尾の
  3 行のみで、すべて「末尾に列を追加」する書き換え（既存 23 列の順序・語義・生成バイトは不変 —
  v1 ヘッダ行は v2 ヘッダ行の語-prefix）。純加算の意図（既存経路不変・既存列不変）からの
  正直申告として report.md に記載。

## TSV スキーマ（v2 = 23 列 + 30 列 = 53 列）

1〜23 列は p006 のまま（意味・単位・順序すべて不変。`p006_census/README.md` が正本）。以下 24 列目以降:

| # | 列 | 単位 | 意味 |
|---|---|---|---|
| 24 | `n_mv_q4k` | 個 | MUL_MAT 重み Q4_0/Q4_1/Q4_K（target matvec q4_k 系）|
| 25 | `n_mv_q6k` | 個 | MUL_MAT 重み Q6_K（本 fork の ggml.h に Q6_0 型は存在しない — Arc ビルド実測で判明。plan §D3 の「Q6_0」は Q6_K 群として解釈）|
| 26 | `n_mv_f16` | 個 | MUL_MAT 重み F16/BF16/F32 |
| 27 | `n_mv_other` | 個 | MUL_MAT 上記以外の重み型（Q5_K/Q8_0/IQ* 等・null 含む）|
| 28 | `n_lm_head` | 個 | 出力射影 MUL_MAT（`ne[0] >= 65536`。型分割より先に判定）|
| 29 | `n_fa` | 個 | FLASH_ATTN_EXT（sparse FA 本番経路は同一 op なので自動包含）|
| 30 | `n_idx_topk` | 個 | LIGHTNING_INDEXER + TOP_K + TOP_K_MASK |
| 31 | `n_gdn_conv` | 個 | GATED_DELTA_NET + SSM_CONV（= p006 列 `n_gdn`+`n_ssm_conv` と照合可）|
| 32 | `n_copy` | 個 | CPY + GET_ROWS + CONT + CONCAT（= p006 4 列の和と照合可）|
| 33 | `n_small` | 個 | norm/elementwise 小オペ群（明示リストは分類子参照。SOFT_MAX・UNARY(SOFTPLUS 等)・L2_NORM・CUMSUM 含む）|
| 34 | `n_other` | 個 | 残バケツ（**開示必須**。ROPE・ARGSORT・MUL_MAT_ID・REPEAT・SET_ROWS 等の受け皿。内訳の開示は `n_rope` と offline 被覆表で）|
| 35–39 | `wb_mv_q4k` … `wb_lm_head` | bytes | 各行の matmul 5 クラスの重みバイト和 `ggml_nbytes(src[1])`（bandwidth model 用。device 転送量そのものではない — 1 行=1 split のノード和）|
| 40–50 | `host_us_mv_q4k` … `host_us_other` | µs | dispatch ループ 1 反復の **host 実時間**を head ノードのクラスに帰属した和（下記「host_us の意味と偏り」）|
| 51 | `cov_gap` | 個 | `n_computed − Σclass`。**常に 0 が正**（被覆自己検査。S7-02 で全 arm 生 TSV 再計数）|
| 52 | `n_rope` | 個 | ROPE 数（`n_other` の部分集合・情報列。残バケツ開示の補助）|
| 53 | `row_kind` | ラベル | 下記「row_kind 暫定指紋」|

## クラス不変条件（受理条件 ③）

- 分類子 `class_of()`（`ggml/src/ggml-sycl/p007_census2_classify.hpp`）は
  **全 GGML_OP_* を 11 クラスのちょうど 1 つへ**写像する（明示 case + 残バケツ `other`。
  全 op 列挙 × 合成 tensor のオフライン検査 = `test_classify.cpp`、生成物がクラス被覆表。
  再現コマンド: `bash p007_census2/build_test.sh <build-dir> <out.txt>`〔libggml-base のみリンク・GPU 不要〕）。
- 実行時に 1 ノード = 1 クラス（begin 前パスで `n_computed` を増やしたノードのみを分類）なので
  `Σ n_cls = n_computed` が構成上成立し、`cov_gap` 列がそれを毎行自己検査する。
  実グラフ上の数え直し（生 TSV 再計数）は S7-02 受理条件 ④。

## host_us の意味と偏り（開示）

- async launch の **host 側呼び出し時間**（device 時間ではない。plan §D3 item 2 の目的:
  host launch share と同期待ちの分離）。
- 計測領域は dispatch 反復まるごと = 該当クラスの launch + **その反復の融合 matcher プローブ**。
- 融合で消費された後続ノード（`i += skip`）はループで再訪問されないため、host 時間は
  head ノードのクラスに入る（融合カーネル 1 launch に折られた host コスト = head 帰属）。
  したがって `host_us_*` の総和がカバーするのは訪問された反復のみで、クラス横断の厳密な
  launch コスト配分ではない（band 解釈の補助として使う。誤差向き: matcher プローブ分だけ過大・
  融合された tail クラスへは 0 の帰属）。

## row_kind 暫定指紋（S7-02 で確定させる — 流用しない）

- `empty`: `n_computed == 0`
- `target`: GDN / FA / indexer / lm_head のいずれかを含む split（モデル本体グラフ）
- `other`: 上記いずれも含まない（**drafter 候補**を含む。S6-04 実測では `comp=7 gdn=0` の
  高頻度行と、dev0 専用 `comp=4`/`comp=9` 行が未説明 — DFlash drafter のグラフ指紋は
  W1 データで確定する）
- 確定手順（S7-02）: requests.jsonl の acceptance/token 数との突合・ラベル周期・
  `row_kind=other` 行の存在デバイス偏り（drafter は SYCL0 専用 = B60 のみ・`-mg` 配置で dev_id 0）で
  4 検査（p006 の round 定義検証に倣う）。指紋の最終定義は成果物（S7-02 bundle）に書く。

## 使い方

- ビルド: p006census と同一 cmake flags の新規 dir（`p007census2`）。bin 身元は常設実務どおり
  `--version` + libllama.so sha256。
- ON: `GGML_SYCL_GRAPH_CENSUS=/path/out.tsv` で起動（p006 と同一。列だけ増える）。
- OFF probe（既定 OFF 確認・C-4 形式）: env 未設定の run で TSV ファイル 0・バナー 0 行
  （実測は GPU 窓 S7-02。静的確認は report.md §静的ゲート両側）。
- 分類子のオフライン検査: 上記 build_test.sh（CPU のみ）。

## Side finding（S7-01 中に実測、census の動作ではない）

- 本 fork の ggml では `GGML_TYPE_Q4_2`/`Q4_3` 等の enum が残った **REMOVED 型**（`ggml_type_name()`
  が `"REMOVED"` を返す）に対し、`ggml_new_tensor_2d()` が block size 0 で **SIGFPE**（実測 core）。
  census 生成物ではなく fork 既存挙動。分類子検査は型タグの実 tensor 生成を避け、REMOVED 型を
  SKIPPED として可視化する設計に変えた（`test_classify.cpp`）。production 経路で REMOVED 型の
  tensor が現れることはない（生成側で使われない）ため、census の分類は null 重みと同様
  `mv_other` で受け皿化している。

## 教訓遵守（地図 Notes 事実 4 のうち本 patch 関連）

- awk 引用符含むスクリプトは初回 `bash -n` → 全添付スクリプトに適用（workspace 静的ゲート）。
- Arc ログインシェル dash → 実行は scp + `bash script.sh` 統一・ブレースグロブ scp 不可。
- bin 身元は `--version`+libllama.so sha。fetch は `--no-tags`。by-sha/bundle fetch 直後に
  `rev-list --count` 検波器。期待値は受入側（Arc）で測る。
- 計数系は成果物に書いた数を生ファイルで再計数（cov_gap 列がそのための足場）。
