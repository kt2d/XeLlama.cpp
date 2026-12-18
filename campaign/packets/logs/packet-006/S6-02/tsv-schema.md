# p006_census — packet-006 S6-02 一時計器（census TSV + microbench）

一時的な観測専用パッチ（`p006-gdn-fuse` ブランチのみ。merge 対象外・arm 終了時に削除）。
製品動作は env が未設定のあいだ一切変わらない（S6-02 受理条件「env OFF で経路不変」は
diff 構造でレビューする。以下「既定 OFF の構造」）。

## 1. graph census（`ggml/src/ggml-sycl/ggml-sycl.cpp` の `[TAG_P006_CENSUS]` ブロック）

### 有効化

- 環境変数 `GGML_SYCL_GRAPH_CENSUS` を**未設定でなければ空でもない**値に設定すると有効。
  値は TSV の**出力ファイルパス**（相対可。append モードで開く）。
- 設定時、最初の graph compute で 1 回だけ stderr にバナーを出す:
  `[P006_CENSUS] on: path=... wall=entry+wait`（開けなければ `census off`）。
  サーバーログ経路には依存しない（教訓: server ログは ggml-init INFO を構造的に出力しない）。
  生データは TSV ファイル本体。

### 行の意味

`ggml_backend_sycl_graph_compute_impl()` 1 呼出し = 1 行。
`-sm tensor` では `ggml_backend_sched_compute_splits()`（`ggml/src/ggml-backend.cpp`）が
split ごとにそのバックエンドの `graph_compute` を**同一スレッドで直列**に呼ぶため、
1回の llama eval でデバイス（split）1 つにつき 1 行出る。デバイス別内訳はこれで直接取れる。

- ラベル `verify` を持つ行 = DFlash verify round の graph（`rs_replay` 経路の
  `GATED_DELTA_NET`（`src[6] != nullptr`。本番 `--spec-draft-n-max 3` → n_rs_seq=3）を
  その split が含む）。
- 融合カウンタは**その行の compute 中に発生した発火回数**（run 開始時のスナップショット差分）。
  splits が直列なのでデバイスをまたぐ混入は起きない。
- `wall_us` = 入口 →（census ON のときだけ）split 終了時点のデバイス wait までのマイクロ秒。
  `GGML_SYCL_ENABLE_GRAPH` が非ゼロのとき wait を省略する（recording 中キューは wait 不可）。
  その場合 wall は enqueue 時間だけで、バナーが `enqueue-only` と宣言する。本番は既定 0。
  wait 追加による摂動は D9 の比較腕（census ON/OFF）で開示する（R3）。

### TSV スキーマ（ヘッダはファイルが空のとき初回書込み時に 1 行。区切りは TAB）

| # | 列 | 単位/型 | 定義 |
|---|---|---|---|
| 1 | `seq` | 整数 | プロセス単調の行キー（0 から。eval ごとに複数行＝デバイス分＋ubatch 分） |
| 2 | `epoch_ns` | ns（CLOCK_REALTIME エポック） | split 入口の壁時計。デバイス間の行対応付け（同 eval の行は近い）に使う |
| 3 | `dev_id` | 整数 | ggml SYCL デバイス index（`sycl_ctx->device`。本番 B60=0/A770=1 は S6-04 の sycl-ls/lspci で写像する） |
| 4 | `dev_name` | 文字列 | ggml バックエンド名（`SYCL#0` など） |
| 5 | `dev_phys` | 文字列 | 物理デバイス名（SYCL `info::device::name`。取得失敗時 `unknown`）。microbench の `device_name` と結合可能 |
| 6 | `n_nodes_total` | 本 | split graph の `n_nodes`（view/noop・非 COMPUTE を含む生のグラフサイズ） |
| 7 | `n_computed` | 本 | compute ループが実際に処理する節点数（view/noop でなく `GGML_TENSOR_FLAG_COMPUTE`） |
| 8 | `n_gdn` | 本 | `GGML_OP_GATED_DELTA_NET`（computed。層種別 GDN の本数 = 層数のダウンスキャン不要の生データ） |
| 9 | `n_gdn_replay` | 本 |うち `src[6] != nullptr`（`rs_replay` 経路。verify round の識別マーカー） |
| 10 | `n_ssm_conv` | 本 | `GGML_OP_SSM_CONV` |
| 11 | `n_cpy` | 本 | `GGML_OP_CPY` |
| 12 | `n_get_rows` | 本 | `GGML_OP_GET_ROWS` |
| 13 | `n_cont` | 本 | `GGML_OP_CONT` |
| 14 | `n_concat` | 本 | `GGML_OP_CONCAT` |
| 15 | `copy_bytes` | byte | computed CPY の `ggml_nbytes(dst)` の和（コピー先フットプリント。部分コピーも dst 側のサイズで数える） |
| 16 | `max_ne1` | 本 | computed 節点の `ne[1]` の最大（ubatch トークン数の-proxy） |
| 17 | `gdn_tokens_max` | 本 | GDN `src[2]->ne[2]`（n_tokens）の最大。GDN なし split は 0 |
| 18 | `wall_us` | µs | 入口→wait（上記）。census ON のみの摂動を含む |
| 19 | `fuse_alpha` | 回 | ADD+UNARY(SOFTPLUS)+MUL（delta-net alpha gate）融合の発火回数 |
| 20 | `fuse_convwin` | 回 | conv window 融合（`ggml_sycl_ssm_conv_window`）の発火回数 |
| 21 | `fuse_gdn_cache` | 回 | `ggml_sycl_try_gdn_cache_fusion` > 0（GDN state→cache 融合）の発火回数 |
| 22 | `fuse_unary_mul` | 回 | 参考: 汎用 UNARY+MUL 融合の発火回数（1 トークン時に alpha gate の末尾がこちらへ落ちることがある区別用） |
| 23 | `label` | ラベル | 簡便用の自動分類（下）。**裁定は生列（9, 16, 17）で数え直す**のが正本 |

`label` の規則（この順で最初の一致）:

1. `empty` — `n_computed == 0`
2. `verify` — `n_gdn_replay > 0`（rs_replay GDN を含む split = DFlash verify round）
3. `decode` — `max_ne1 <= 8`（<= 8 トークンの ubatch: 単一トークン decode・draft 経路など）
4. `prefill` — それ以外（`max_ne1 > 8`）

### 用途（S6-04/S6-05）

- census 表 = 生 TSV を `label`/`dev_id` で群集計して作る（**計上数は必ず生データで数え直す**）。
- D3 の 2% 上限算術: `copy_bytes` と `n_cpy`（列 11, 15）÷ microbench の
  `copy_pipe` 帯域・`launch_floor_q` 下限 ÷ `wall_us`（`label=verify` 行）。

### 制約・注記

- 観測専用。書込みは census ON のときだけ。例外（wait 失敗・書込み失敗）は握りつぶす
  （サーバーを落とさない）。
- 複数プロセスが同じファイルを append する場合、行単位の混在はあり得るが破綻はない
  （1 行 = 1 書込み。オーケストレータは直列実行が既定）。
- `GGML_SYCL_ENABLE_GRAPH` 有効時の SYCL graph replay では compute 本体がスキップされ、
  census 行は capture/warmup 時しか出ない（行数の激減で判別できる。S6-04 は本番 env のままなので該当しない）。

## 2. microbench（D3: 実測帯域・launch 下限）

- `microbench_sycl.cpp` — 単独 SYCL ツール（llama/ggml 非依存）。デバイス別に
  `launch_floor_q`（128 B D2D copy を 20,000 回 queue して 1 回 wait の ns/op）,
  `launch_floor_sync`（op ごと wait の中央値）, `copy_pipe`（32 copy/wait バッチの中央値。
  ステディ状態帯域）, `copy_sync`（copy+wait の中央値）を 4 KiB〜256 MiB 直到達する。
  TSV 出力は stdout（ヘッダ 1 行）、進捗は stderr。
- `build_microbench.sh [出力パス]` — JIT ビルド（`-fsycl` のみ・`-fsycl-targets` なし。
  本番 JIT と揃える）。**コンパイルは GPU を触らない**。実行は GPU 窓（S6-04）のみ:

  ```
  bash p006_census/build_microbench.sh            # -> p006_census/microbench_sycl
  ./p006_census/microbench_sycl > microbench-<bin>.tsv   # GPU 窓でのみ
  ```

- 列: `gpu_local_idx`（名順 index。実行ごとに安定）, `device_name`（census の `dev_phys` と結合）,
  `test`, `size_bytes`, `iters`, `median_ns_per_iter`, `gb_per_s`（= bytes/ns。launch_floor では参考値）。

## 3. 既定 OFF の構造（レビュー向け・env OFF で経路不変の申告）

- 追加コードはすべて (a) `namespace p006_census` の定義と (b) `graph_compute_impl` 内の
  6 箇所の呼出し（begin / fire×4 / end）と (c) `#include <chrono> <mutex>` のみ。
- `p006_census::get()` の最初の呼出しで env を読む。未設定/空なら `enabled=false` で、
  `begin()` は `run st=nullptr` のまま即 return、`fire()` は `st==nullptr` で no-op、
  `end()` も即 return。**ファイル open・時計・カウンタ・wait・stderr のいずれも実行されない**
  （open は enabled=true の分岐の内側だけ。`grep -n fopen` で箇所が 1 件であることを確認できる）。
- 既存文（compute ループ本体・融合呼出し）は無変更。fire 呼出しは fusion 発火経路の
  後ろに 1 行増えるだけで、制御フロー（`i +=` / `continue`）を変えない。
