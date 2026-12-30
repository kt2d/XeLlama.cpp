# S6-02 報告 — census 一時計器 patch + `p006census` ビルド・microbench 同梱（GPU なし）

- 実施: 2026-12-18（workspace /workspaces/XeLlama.cpp ＋ Arc 機 ryzen-5600）/ Implement（Row dispatch・packet-006）
- 受理条件の正本: `10_plan.md` v1 分解表 S6-02 行（exit 0・env 未設定時ゼロ出力の静的確認・
  env OFF でコード経路不変の diff 申告・TSV スキーマ文書・microbench ツール同梱（D3）・bundle）
- 製品 patch: 作業ブランチ `p006-gdn-fuse` @ `bba7cbd4ea63ca58dda87f36d586e4733f41b3ce`
  （parent `79ab8b248`。push なし・merge なし）
- 生成物: 本ディレクトリ（本ファイルが地図・`EVIDENCE_SHA256.txt` は append-only）
- 常設実務: 本 bundle 自身の commit sha は書かない。bin 身元は `--version`＋libllama.so sha
  （`bin_identity.txt`）。**自分の成果 sha の受け渡しは dispatch 応答経由で Row へ**。

## ① census 一時計器 patch（D2）→ **実装済み（製品 commit 1 本）**

対象ツリー（両側同一 sha・`ffmerge.txt`/`workspace-static-checks.txt`）:
workspace `p006-gdn-fuse` == Arc nest clone HEAD == `bba7cbd4e`。

変更 4 ファイル（**すべて追加のみ・既存行の削除/変更ゼロ**・`census-patch.diff`・
diff numstat `241 0`）:

1. `ggml/src/ggml-sycl/ggml-sycl.cpp`（+241）— `[TAG_P006_CENSUS]` ブロック（namespace
   `p006_census`・`ggml_backend_sycl_graph_compute_impl` の直前）と impl 内の呼出し 6 箇所
   （begin / fire×4 / end）、`#include <chrono> <mutex>`。
   - **env `GGML_SYCL_GRAPH_CENSUS`（既定 OFF・未設定/空で無効。値=出力 TSV パス）**。
   - 1 行 = `ggml_backend_sycl_graph_compute_impl()` 1 呼出し。**デバイス別の直接解**:
     `ggml_backend_sched_compute_splits()`（`ggml-backend.cpp:2283-2332`）が split ごとにその
     バックエンドの `graph_compute`（`ggml-sycl.cpp:7131`→impl）を**同一スレッド直列**で呼ぶ
     （plan の経路確認の必須化に対応・`-sm tensor` でデバイス=split 1 行ずつ）。
   - カウント内容（列定義は `tsv-schema.md`）: op 種類別ノード数
     （GATED_DELTA_NET・**うち src[6]!=nullptr の replay 別**・SSM_CONV・CPY・GET_ROWS・CONT・
     CONCAT＋全 computed 合計/n_nodes_total）、copy bytes（computed CPY の `ggml_nbytes(dst)` 和）、
     ubatch proxy（max_ne1・gdn_tokens_max）、壁時間 `wall_us`（入口→split 終端のデバイス wait）、
     融合発火回数（行内の差分で同梱）、分類 `label`（生列での数え直しが正本）。
   - **層種別の内訳は生データで落ちる**: GDN 節点数・replay 節点数・CPY 内訳（bytes）が行単位で
     入るので、S6-04/S6-05 は `label`/`dev_id` で群集計して census 表を作る（教訓: 計上数は生で）。
   - 出力は TSV ファイル（初回書込み時にヘッダ 1 行・fflush 每行・stderr に有効化バナー 1 行）。
     **ログ経路に依存しない**（教訓: server ログは ggml-init INFO を構造的に出力しない）。
2. `p006_census/README.md`（+112）— スキーマ文書のツリー内正本（bundle の `tsv-schema.md` と同内容）。
3. `p006_census/microbench_sycl.cpp`（+198）— D3 microbench（下記③）。
4. `p006_census/build_microbench.sh`（+17）— JIT ビルドスクリプト（`set +u` guard・`$0` を cd 前に解決）。

### 融合 3 種の実発火カウンタの位置（設計判断・レビュー向け）

D2 は「各 matcher の成功経路にカウンタ」だが、**発火点（実行呼出し側）に置いた**:

- conv window: `ggml_sycl_ssm_conv_window()` 呼出し直後（`ggml-sycl.cpp` impl 内）。
  **理由**: matcher `ggml_sycl_match_conv_window()` は SYCL graph の互換性スキャン
  （`:7276` 付近の `check_graph_compatibility`）でも呼ばれ、**そこで数えると発火でないものを数える**
  （教訓「腕が機構を実際に試行した証拠」の鏡像=数え過ぎ防止）。
- alpha gate: ADD+UNARY+MUL 融合の `ggml_sycl_op_add_unary_mul_fused()` 実行後、
  **unary が SOFTPLUS のときだけ**カウント（delta-net alpha gate の定義に厳密）。
- GDN cache: `ggml_sycl_try_gdn_cache_fusion()` が >0 を返して
  `ggml_sycl_op_gated_delta_net_fused_cache()` を**実行した後**カウント。
- 参考の 4 番目 `fuse_unary_mul`: 汎用 UNARY+MUL 融合（1 トークン時に alpha gate の末尾が
  3 項分岐より先にこちらへ落ちうるので、区別のために追加・観測専用で製品動作に変更不要）。
- `fusion.cpp` / `ssm_conv.cpp` は**無変更**（patch を単一ファイルに寄せる判断・差分面最小）。
- splits は同一スレッド直列なので、行内の発火差分はデバイスをまたがない（README に記載）。
- 壁時間の wait は census ON のときだけ。**`GGML_SYCL_ENABLE_GRAPH` 非ゼロ時は wait を省略**
  （recording 中キューは wait 不可。その場合 wall は enqueue のみでバナーが `enqueue-only` と宣言）。
  本番 env は既定 0。census 自体の摂動は D9/R3 の比較腕で開示する前提（plan 承継）。

## ② env 未設定時ゼロ出力（静的確認）と env OFF 経路不変（diff 申告）→ **PASS**

方法（実測は `workspace-static-checks.txt` と Arc 側 `phaseA-run-log.txt` の静的ゲート）:

1. **diff が純粋加算**: `git diff --numstat 79ab8b248..bba7cbd4e -- ggml/src/ggml-sycl/ggml-sycl.cpp`
   = `241 0`（**削除 0 行**）。既存の制御フロー（compute ループ・融合呼出し・`i +=`/`continue`）は無変更。
2. **env 読取り箇所は 1 個**: `grep -c 'getenv("GGML_SYCL_GRAPH_CENSUS")'` = 1（census 状態の
   初回初期化のみ）。
3. **ファイル open は enabled 分岐の内側だけ**: census ブロック内の `std::fopen` は 1 個、
   その ctor 内での行順は「未設定ガード（`v == nullptr || v[0]=='\0'` で return）」→ `enabled = true`
   → `fopen`（ゲート `unset-guard=3 enabled=true@6 fopen@19`・`census-ctor.txt` 生保存）。
4. 未設定/空のときの初期化は `enabled=false` で即 return するため、
   `begin()` は `run.st=nullptr` のまま、`fire()` は no-op、`end()` も即 return:
   **時計・カウンタ・wait・ファイル・stderr のいずれも触らない**。
5. env OFF のときの実行時ゼロ出力の runtime 確認（server を env なしで起動してファイル非生成の確認）は
   GPU を要するので **S6-04 の guards で無料併取**する（census OFF 腕の存在そのもの。教訓 probe と整合）。

### env OFF のコード経路不変の構造申告（S6-03 レビュー向け）

- 追加は (a) `namespace p006_census` 定義、(b) impl 冒頭 `run p006c;`（既定で `st=nullptr` の
  POD 風ローカル）+ `begin/end` の対、(c) 融合発火経路の後ろの `fire()` 1 行ずつ（制御フロー不変）、
  (d) include 2 行。**env 未設定なら `begin()` の 1 回の `enabled` 判定と各 `fire()`/`end()` の
  `st==nullptr` 判定だけで離脱する**（環境変数に一切触れない状態ではファイル open も clock read も起きない）。

## ③ microbench ツール同梱（D3）→ **同梱・ビルド exit 0**（実行は GPU 窓 S6-04）

- `p006_census/microbench_sycl.cpp`: 単独 SYCL ツール（llama/ggml 非依存）。デバイス別に
  `launch_floor_q`（128 B D2D copy 20,000 回を queue して 1 wait の ns/op）、`launch_floor_sync`
  （op ごと wait の中央値 101）、`copy_pipe`（32 copy/wait バッチ中央値 5＝ステディ状態帯域）、
  `copy_sync`（copy+wait 中央値 15）を 4 KiB〜256 MiB まで sweep。TSV を stdout、進捗 stderr。
- 使い方 1 行: `bash p006_census/build_microbench.sh`（JIT・`-fsycl` のみ）→
  **GPU 窓でのみ** `./p006_census/microbench_sycl > microbench-<bin>.tsv`
  （D3 算術 = `copy_bytes ÷ copy_pipe 帯域 ＋ n_cpy × launch_floor_q ÷ wall_us(label=verify)`）。
- Arc でのビルド確認（本 step の受理範囲・GPU 非接触）: `microbench-build-log.txt`
  **exit 0**・`microbench-file.txt`（ELF x86-64）・sha256
  `cb29a828f68748f195eba4a2d8f01d91261b039621b02a2c3a364dafd478f458`（`tool-shas.txt`）。

## ④ `p006census` ビルド → **exit 0・241 s**（JIT・SERVER=ON・p006base と同一 cmake flags）

- 新規ビルド dir `p006census`（既存資産非接触。事前存在チェック付き）。configure exit 0（3 s）。
  **build exit 0・241 s・error 0・warning 15,814**（`phaseB-run-log.txt`・生ログ sha は
  `buildlog-shas.txt`）。
- warning 数の申告: 前世代ノイズ帯 [15,819–15,828] より **−5**（15,814）。census TU の追加による
  帯内揺れと推定（error 0。帯そのものは p005/p006base 実測の狭い揺れ幅。異常ではないが正直記録）。
- **bin 身元（正）**: `--version` = `1.1.0-dev (build 12987, commit bba7cbd4e)` ＋
  **libllama.so sha256 `062f6b6ddf9ab3163f0a33be60d400da61ebecf0cf12107a9597ed28090769d4`**。
  S6-11/S6-12 の受け渡し値は `bin_identity.txt`。
- **p006base（build 12986@`79ab8b248`・libllama `3335f32d…419916`）との差分説明**（patch 由来・
  forensics 3 点で実証 `libllama-forensics.txt`/`libllama-strdiff.txt`/`strings-check.txt`）:
  - `libggml-sycl.so` の変更 = **census コードそのもの**（env 名文字列 2 個を実測。patch がこの
    lib にコンパイルする唯一のソース）。
  - `libllama.so` の変更 = 埋り込み **RPATH 文字列のみ**（`…/p006base/bin:` ↔ `…/p006census/bin:`）。
    .text/.rodata サイズ同一・dynamic symbol 集合 diff 0・census/commit 文字列 0 個。
    +2 文字の RPATH が先頭 LOAD segment を 2 KiB シフトさせ、それが cmp の 53,338 バイト差分の正体
    （ファイルサイズは同一）。llama/ 配下のソースは patch で無変更（4 ファイルのうち src/ 配下ゼロ）。
  - `libllama-common.so` = 同 RPATH ＋ **build commit stamp `79ab8b248`→`bba7cbd4e`**（version 印の常設位置）。
  - `llama-server` は薄いドライバ（参考値）。

## ⑤ TSV スキーマ文書・生データで数え直せる証跡の形

- `tsv-schema.md`（列 23 個の定義・単位・**デバイス表記**（`dev_id`/`dev_name`/`dev_phys` の 3 層。
  物理名は SYCL `info::device::name` を行に直接書く。microbench とは `device_name == dev_phys` で
  結合。B60=dev 0 等の写像は S6-04 の sycl-ls/lspci で確定して条件ヘッダに載せる））。
- 生データ優先の設計: `label` は簡便列で、裁定は生列（`n_gdn_replay`・`max_ne1`・`gdn_tokens_max`・
  `copy_bytes`・`wall_us`）から数え直す（教訓: 計上数は生データで）。ヘッダは空ファイル時に 1 行。
- S6-04 で TSV 本体・実行条件ヘッダ・guards とともに本ツリーへ（`logs/packet-006/S6-04/`）。

## ⑥ コミット規律

- 製品 patch: `p006-gdn-fuse` 1 commit（path-scoped add 4・ステージ数ガード 4 実測・push なし）。
- 証跡 bundle: `campaign-2026-12` へ直接 commit（path-scoped add・**コミット直前に ref 再確認**・
  `git add -A` 不使用・push なし）。
- Arc への運搬: workspace bundle（sha256 `a055a46c481f896034e998dceceaa7db53c0293260c805630591d17c33745a09`・
  両側一致・`bundle.sha256`/`tool-shas.txt`）→ `fetch --no-tags` → ff-only merge
  （graft 検波器: 有界範囲 count **1==1**・`rev-list --count HEAD` 12986→12987）。
  nest 内 FETCH_HEAD は永続 ref でない（次回 fetch で更新。追跡は bundle sha と patch sha）。
- 本番 llama-server: `systemctl is-active` = **inactive**・pgrep 0 を**前後実測**（触れていない）。
- GPU 起動ゼロ: コンパイル/リンクと `llama-server --version` 1 回（cwd=/home/opencode）のみ
  （microbench は**ビルドのみで実行せず**）。
- 既存資産 sha: before/after 対称台帳で **drift diff 空**（`assets-before/after/drift.txt`。
  p006base の libllama を台帳に含む＝p006base 自体も非変更）。共有ツリー HEAD `79ab8b248` のまま
  （読み取りのみ）。nest clone tracked dirty 0（前後）。
- 認証情報: SSH は `sshpass -e`（環境変数・`/tmp/opencode/ssh/ap.sh` ヘルパー経由で中身を出さない）・
  ControlMaster は最後に `-O exit`。コミット前に認証情報 grep 0 件・コミット後 `git show -p | grep` 0 件
  （下記再抽出で再検証可）。

## 教訓・観察（次 step へ）

1. **instrument は発火点で数え、matcher で数えない**: `check_graph_compatibility` は matcher を
   実行だけせずに呼ぶ（`GGML_SYCL_ENABLE_GRAPH` 時）。matcher 本体にカウンタを置く設計は
   「発火していない数の発火」を生む。実行呼出しの直後が正しい。
2. **Arc のログインシェルは dash**: ssh に渡す複数行コマンドで bash 依存（`"${a:0:12}"`・ブレース
   グロブ）は `Bad substitution`/不一致。**スクリプトを scp して `bash script.sh`**（本 step の全
   遠隔処理はこの形に統一。`scp {a,b}` も不可→tar まとめ）。
3. **bin diff の弁明は cmp でなく文字列/セクション forensics**: RPATH 文字列 +2 文字が先頭 LOAD を
   2 KiB シフトし、バイト cmp では 5 万行の擬差になる。`strings diff` と `size -A`/dynamic symbol
   比較で「ソース無変更・メタデータのみ」を短時間で証明できる（recipe: `s602_forensics.sh`・
   `s602_strdiff.sh`）。**S6-11/S6-12 の bin 受け渡し時も同じ型を使う**（libllama.so の sha は
   ビルドディレクトリの RPATH で動く＝arm 間は `--version` と libllama-common の commit stamp を
   併記して照合するのが確実）。
4. 教訓再確認（実施済み）: 全 script `bash -n` 初回前・`set +u` guard・`$0` を cd 前に解決・
   自分 sha を成果文書に書かない・コミット直前 ref 再確認・path-scoped add・コミットファイル数ガード・
   `.gitignore` の `*.log` 対策でログは `.txt`。

## 既知の限界・注記

- `wall_us` は census ON のみの摂動（split 終端 wait）を含む。開示は D9 の census ON/OFF 比較腕（R3）。
- census は SYCL graph replay（`GGML_SYCL_ENABLE_GRAPH` 非ゼロ）では capture 時のみ行が出る
  （production env には入っていない。README に注記。S6-04 の条件ヘッダで env を実測して宣言する）。
- microbench の launch 下限はランタイム memcpy 経由の下限であり、ggml の 1-item カーネル launch の
  代替として保守的な包絡（D3 は「見越さない保守側」なので方向は正しい。S6-04 で算術に使う帯と併記）。
- 複数プロセスが同一 TSV を append すると行が混在しうる（破綻はない。S6-04 は直列 run が既定）。

## 再抽出コマンド（コミット済み bundle から）

```
# patch の同一性: 製品ブランチの先頭 commit を指す
git -C /workspaces/XeLlama.cpp rev-parse p006-gdn-fuse   # = bba7cbd4ea63ca58dda87f36d586e4733f41b3ce
git -C /workspaces/XeLlama.cpp show bba7cbd4e --stat
# 静的ゲート 4 点の再現
git -C /workspaces/XeLlama.cpp diff --numstat 79ab8b248 bba7cbd4e -- ggml/src/ggml-sycl/ggml-sycl.cpp
git -C /workspaces/XeLlama.cpp show bba7cbd4e:ggml/src/ggml-sycl/ggml-sycl.cpp | sed -n '/^namespace p006_census {/,/^} \/\/ namespace p006_census$/p' | grep -c std::fopen   # 1
git -C /workspaces/XeLlama.cpp show bba7cbd4e:ggml/src/ggml-sycl/ggml-sycl.cpp | grep -c 'getenv("GGML_SYCL_GRAPH_CENSUS")'   # 1
# bin 身元の再検証（Arc）: sha256sum .packet002/repo/p006census/bin/libllama.so.1.1.0  → bin_identity.txt と照合
# forensics の再実行: bash s602_forensics.sh; bash s602_strdiff.sh（Arc の repo で）
# 認証情報: 平文値は本 bundle のどこにも書いていない（セッション内で実地検証:
#   コミット前に bundle 全体・コミット後に git show -p へ、提供値そのものでの grep 0 件。
#   値は環境変数のみで、ファイル/ログ/証跡/コミット/TASK に平文を書いていないことをもって検証とする）。
```
