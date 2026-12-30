# S4-01 報告 — 作業ブランチ準備＋graph reserve 内訳ログのパッチとビルド（GPU なし）

- 実施: 2026-12-16（workspace /workspaces/XeLlama.cpp ＋ Arc 機 ryzen-5600）/ Implement（Implement2・Row dispatch #27）
- 受理条件の正本: `.workflow_doc/10_plan.md` v1 §Task Breakdown S4-01 行（Requirements/Constraints/D4/D6/R4 拘束力あり）
- 生成物: `campaign/packets/logs/packet-004/S4-01/`（本ファイルが地図）

## ① 作業ブランチ切断（D6）→ **完了**

- workspace で `campaign-2026-12`（tip = `5b9d26fc625d…d535`）から `p004-capacity` を切断。
- 製品パッチ commit `0adf435ae9795fbd725f1ae4fe9fb4d578f93cad` は **p004-capacity のみ**（merge していない）。
- 証跡 commit は `campaign-2026-12` 直接（前世代 D6 前例）。実行記録: `branch_cut.txt`。

## ② 既存ログ手段の調査 → **足りないので追加パッチ**

調査した既存手段（すべて読み取り実測・Arc 接触なし）:

| 手段 | 結果 |
|---|---|
| `sched_reserve` の既存 LLAMA_LOG（`llama-context.cpp`）| バックエンド別の合計のみ（`<buft> compute buffer size = X MiB`）、nodes/splits/input 数、`reserve took ms`。テンソル別内訳なし |
| LLAMA_LOG_DEBUG 系（`max_nodes`、`worst-case n_tokens=…`）| 同上。粒度なし |
| env 系のログトグル | ggml-sycl の getenv は `GGML_SYCL_NO_PINNED`/`ONEAPI_DEVICE_SELECTOR`/`GGML_OP_OFFLOAD_MIN_BATCH` のみ・無関係。ggml-alloc.c に getenv ゼロ |
| `ggml_graph_dump_dot`（ggml.c）| llama 側から誰も起動していない（コメントアウト 1 箇所）。有効化自体がコード変更 |
| `GGML_ALLOCATOR_DEBUG`（ggml-alloc.c:16）| **コメントアウト済みのコンパイル時オプション**。CMake 未公開。有効化はアロケータのデータ構造（allocated_tensors 等）を変えるもので「割当ロジック zero-diff・ログ追加のみ」の制約に反する |

→ **追加パッチ要**。`src/llama-context.cpp` にのみ +37 行（削除 0 行）:
env `LLAMA_RESERVE_TENSOR_LOG`（既定 OFF・未設定ならログ出力ゼロ）設定時、`sched_reserve()` の
最終 pp reserve 後にノード毎の `name/op/ne/nbytes` を key=value 1 行ずつ＋合計 MiB を出力。
呼び出しは割当完了**後**で、読み取りのみ（割当順序・サイズ・API 呼び出しの変更ゼロ＝R3 対応）。
`struct ggml_cgraph` は ggml 内部型（src/ から見て incomplete）のため public accessor
（`ggml_graph_n_nodes`/`ggml_graph_nodes`）のみ使用。leaf（入力・定数）テンソルは対象外
（compute buffer 占有の主役はノード中間テンソル。S4-04 で必要なら追加）。
diff 全文: `p004-reserve-log.patch`（git format-patch）。

## ③ p004log フルビルド（Arc nest clone・JIT・LLAMA_BUILD_SERVER=ON）→ **exit 0**

- 運搬: workspace `git bundle`（431b7ccf4 基点 delta、sha256 `92417226…b2290`）→ scp →
  nest clone が bundle から `p004-capacity` を fetch → `git checkout --detach p004-capacity`。
  共有ツリー `/mnt/nvme/XeLlama.cpp` の `.git` は読み取りのみ（HEAD/ref 不変を実測記録）。
- ツールチェーン: cmake 4.3.4 / IntelLLVM 2026.2.0（S3-01 と同一）。JIT（`GGML_SYCL_DEVICE_ARCH=[<unset>]` を前後記録）。
- configure exit **0**（3s）→ **クリーンフルビルド exit 0・240s**（`[100%] Built target llama-app`、
  error 0、warning 15,821＝既存ノイズ帯 15,819〜15,828 内）。
- **p004log bin sha256 `47e6b477117d02f193eb173937ae66b8adb5874c2b049c8df40f4d8739b8c554`**、
  `--version` = `build 12963, commit 0adf435ae`（= ツリー由来の直接証拠）。
  数値の全容・受け渡し値は `bin_identity.txt`。生ログ所在: `.packet002/repo/p004log-configure.log` /
  `p004log-build.log`、サマリ複写: `p004-summary.txt`。実行スクリプト: `build_p004log.sh`。
- GPU 不使用: コンパイル/リンクと `--version`（1 回）のみ。llama-server プロセス起動ゼロ
  （実行前後で `systemctl is-active llama-server = inactive`・pgrep 0 を実測）。
- 中間経過（正直記録）: 同一セッション内で (a) 初版 `59d16c022` がビルドエラー 6 件
  （`ggml_cgraph` incomplete 型メンバアクセス）→ public accessor 使用に**amend** して `0adf435ae`。
  59d16c022 は一度もビルド成功していない。(b) 0adf435ae の増分ビルド exit 0（sha `ea1bed9f…`）を
  受けて、「フルビルド exit 0」に厳密に揃えるため `rm -rf p004log` から再構成→240s exit 0。
  採用 sha はクリーンビルドの `47e6b477…` のみ。

## ④ nest clone HEAD・bbase/bafter sha の所在記録（R4）→ **一致・PASS（前後 2 回実測）**

| 項目 | 実測 | 期待（前世代記録） | 判定 |
|---|---|---|---|
| nest clone HEAD（着手時）| `431b7ccf4…` detached | 431b7ccf4 detached | ✓（前世代終了時状態どおり）|
| bbase bin | `3047c467a399…ea04ed` | 同 | ✓ ドリフトなし |
| bafter-p003 bin（after 腕）| `3321b51ee10c…3122f` | 3321b51e… | ✓ 再確認 PASS |
| bafter bin（packet-002 参照）| `d9874b05…ba368` | 同 | ✓ |
| ハーネス v3.1 | `b1fea582…f51359` | 正本 b1fea582… | ✓ |

- 全 sha のビルド前後再実測で不変（ビルドが触ったのは新規 `p004log/` のみ）。
- 本 step 後の nest clone 正規状態: **HEAD = `0adf435ae` detached**・local ref `p004-capacity` 新設・
  `p004log/`（251M）新規。`bbase`/`bafter`/`bafter-p003`/`p003-run`/`s05-window`/`s09-control` 非変更。

## ⑤ `git diff --name-only 431b7ccf4 5b9d26fc6` 製品範囲 = 空（D4・情報）→ **確認**

- `-- ggml llama common tools examples server CMakeLists.txt` → **空**（`diff-product-431b7ccf4-5b9d26fc6.txt` が 0 バイトの実証拠）。
- 全差分 125 files は top-level で **125/125 が `campaign/` 配下**（`diff-topdir-431b7ccf4-5b9d26fc6.txt`）。
- 観察: `--version` の build number は 12949(bafter-p003) → 12963(p004log) と +14 だが、これは
  `cmake/build-info.cmake` の `git rev-list --count HEAD`（コミット数。431b7ccf4..0adf435ae = 13 campaign commit + 1 patch commit）で、
  製品コード変更ではない。VERSION ファイルは変更なし（本 range の diff に含まれない）。
  → D4（作業2 は bafter `3321b51e…` 再利用可）は成立したまま。

## 制約順守

- 共有ツリーへの git 書き込みゼロ（fetch は bundle 一方向。Arc 側の git 書き込みは nest clone 内のみ）。
- merge・push・tag・前提シート/地図/state への書き込みなし。本番 service 非接触（inactive 実測のみ）。
- 前世代証跡（packet-002/・packet-003/）読み取りのみ。
- SSH 資格情報はセッション内でオーナー提供。ファイル・ログ・証跡に書き出し済みゼロ
  （ControlPath ソケットと環境変数のみ。`/tmp/opencode/ssh/ap.sh` の旧値は不通だった）。

## 逸脱・教訓（Design Arbitration）

1. **教訓（前世代「setvars でシェルが止まる」の真因）**: `set -u` 下で `source setvars.sh` が
   unset 変数参照で bash を静かに終了させる（stderr が `>/dev/null` に飲み込まれ無音・exit 0 化）。
   放置位置（先頭/末尾）は関係ない。対処は `set +u; source setvars.sh; set -u`（build_p004log.sh に実装・コメント済み）。
   前世代教訓「先頭に置け」は真因への当たりではなかった（今回先頭に置いても同じ現象で再現→切り分け実測）。
2. **教訓**: ssh 1 コマンド内で `cd X && nohup … &` すると `cd` がバックグラウンドサブシェル側で効き、
   後続の `cat` が別 cwd で失敗する（`(&)` 明示＋ログ所在の絶対パス参照で解消）。ビルド本体は無傷。
3. 初回ビルドのコンパイルエラー（①の amend 経緯）は workspace に C++ コンパイラがなく
   syntax check を Arc に委ねた結果、1 巡 4 分で検出・修正した。パッチ単体 amend であらためてレビュー（S4-02）に出す。
4. `p004log` は新規ビルドディレクトリだが、初回失敗時は別コミット（59d16c022）で configure したものを
   引き継いでいる。採用ビルドは `rm -rf` 後のクリーン configure+build（GLOB 注意＝前世代 bin_identity の教訓に配慮）。

## 再抽出コマンド

```sh
# workspace（/workspaces/XeLlama.cpp）
git rev-parse campaign-2026-12            # 5b9d26fc625d…（証跡 commit 前は tip）
git rev-parse p004-capacity               # 0adf435ae9795fbd725f1ae4fe9fb4d578f93cad
git diff --name-only 431b7ccf4 5b9d26fc6 -- ggml llama common tools examples server CMakeLists.txt   # 空
git diff --name-only 431b7ccf4 5b9d26fc6 | cut -d/ -f1 | sort | uniq -c                              # 125 campaign
git diff --stat 5b9d26fc6 p004-capacity   #  src/llama-context.cpp | 37 +
# Arc 機
sha256sum /mnt/nvme/XeLlama.cpp/.packet002/repo/bbase/bin/llama-server        # 3047c467…ea04ed
sha256sum /mnt/nvme/XeLlama.cpp/.packet002/repo/bafter-p003/bin/llama-server  # 3321b51e…3122f
sha256sum /mnt/nvme/XeLlama.cpp/.packet002/repo/p004log/bin/llama-server      # 47e6b477…b8c554
cd /mnt/nvme/XeLlama.cpp/.packet002/repo && git rev-parse HEAD               # 0adf435ae…(detached)
# ビルドサマリ（Arc 機生ログ所在）
# .packet002/s401/p004-summary.txt / repo/p004log-configure.log / repo/p004log-build.log
```

## 成果物一覧（このディレクトリ）

`report.md`（本ファイル）・`branch_cut.txt`（①⑤ workspace 記録）・`p004-reserve-log.patch`（製品パッチ全文）・
`build_p004log.sh`（Arc で実行したビルドスクリプト）・`p004-summary.txt`（ビルドサマリ生ログ複写）・
`bin_identity.txt`（R4 再確認＋p004log sha・S4-03 受け渡し値）・
`diff-product-431b7ccf4-5b9d26fc6.txt`（⑤の空証拠）・`diff-topdir-431b7ccf4-5b9d26fc6.txt`（125 campaign）・
`arc-diff-product.txt`（Arc 側 431b7ccf4..p004-capacity 製品範囲 = src/llama-context.cpp 1 件）・
`diff-full-431b7ccf4-p004-capacity.txt`（同 126 files 全一覧）・`EVIDENCE_SHA256.txt`（manifest）
