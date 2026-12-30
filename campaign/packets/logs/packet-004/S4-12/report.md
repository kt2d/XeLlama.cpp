# S4-12 報告 — patch のコメント/実装ズレ修正（オーナー指摘 2026-12-16・merge 前）

- 実施: 2026-12-17 / Implement（Implement2・Row dispatch #38）/ workspace /workspaces/XeLlama.cpp ＋ Arc 機 ryzen-5600
- 対象: 作業ブランチ `p004-capacity`（`0adf435ae` の上に**追記のみ**の新コミットで対応。amend なし・merge なし）
- 生成物: 本ディレクトリ（本ファイルが地図）＋ result-004 §2 索引 1 行追記（同一 commit）

## 0. オーナー指摘（書き写し・出典）

「patch のコメントは『env に空でない値を設定』と書いていますが、実装は getenv(...) != nullptr なので、
空文字列でも有効になります。実害はありませんが、コメントと実装がずれています。merge 前に直すか、
コメント側を合わせるか、どちらかで十分」（2026-12-16。S4-02 Code Review advisory F-01 と同一事象）

## 1. 方針選択 → **(b) 実装をコメントに合わせる（空文字列を無効化）**

理由:
1. コメントが意図の記述であり、実装をそれに一致させるのが F-01 の運用回避（「運転時は非空文字列で
   設定すること」）を不要にする根本修正。S4-12 の位置づけ（運用回避してきた事項の根本修正）と一致。
2. 挙動変化は「env が設定されているが空文字」のエッジケースのみ。このケースはどの実測でも使用外
   （S4-03/07/11 はすべて非空値で設定）。よって実測系列のセマンティクスは不変。
3. (a) は「`export LLAMA_RESERVE_TENSOR_LOG=` でも消せない（設定後は無効化不能）」トラップを残す。
   オケストレーション環境での env リーク耐性として (b) が安全。
4. 参考: dispatch が (a) の「挙動不変」証拠として期待した llama-server sha ビット一致は、実はビルド
   情報の組み込み位置に依存して脆い（new commit の build-info は `libllama-common.so.1` に入る。
   実測でその構造を確認済み — §4）。(b) は新 sha を素直に記録でき、証跡が明快。

## 2. 修正 diff（`src/llama-context.cpp`・パッチ自身の追加行内のみ・製品ベースへの削除 0）

```diff
-    static const bool enable = getenv("LLAMA_RESERVE_TENSOR_LOG") != nullptr;
+    static const bool enable = []() {
+        const char * LLAMA_RESERVE_TENSOR_LOG = getenv("LLAMA_RESERVE_TENSOR_LOG");
+        return LLAMA_RESERVE_TENSOR_LOG != nullptr && LLAMA_RESERVE_TENSOR_LOG[0] != '\0';
+    }();
```
（併せてコメント 2 箇所を「非空値」契約に明示追随: 関数ヘッダ "an empty string keeps the log
disabled" / 呼び出し側 "no-op unless LLAMA_RESERVE_TENSOR_LOG is set to a non-empty value"）

- 実 diff 全文: `diff-0adf435ae-fixcommit.txt`（git diff）／`s412-env-nonempty.patch`（git format-patch）
- 修正コミット: `p004-capacity` の `0adf435ae` の上の新コミット（sha は実装報告・Row 回収記録側。
  再抽出: workspace で `git rev-parse p004-capacity`）
- 修正込みの製品差分は依然 `src/llama-context.cpp` のみ **+42/−0**（`git diff --stat 5b9d26fc6 p004-capacity`。
  observability-only・割当ロジック zero-diff は不変 = R3 順守継続）

## 3. 挙動検証（ predicate ロジックテスト・llama-server 起動なし・GPU なし）

修正された述部を `src/llama-context.cpp`（修正コミットのツリー）から**逐語抽出**し、standalone な
C++ バイナリにコンパイルして 3 ケース実行（`predtest/`）:

```
env unset  -> enable=0
env empty  -> enable=0     ← オーナー指摘のケース: 修正により OFF
env "1"    -> enable=1
```

正直記録: 初回生成（`s412_rebuild.sh` 組み込み生成）は引用符処理のバグで閉じ `}` が落ちた
（失敗ログは `s412-build-output.txt` にそのまま残存）。別実行で生成し直した `predtest/predtest.cpp`
（スニペットは Arc ツリー抽出と diff 一致 = `SNIPPET_IDENTICAL`）で成功。ビルド本体への影響なし。

## 4. p004log クリーン再ビルドと bin sha 実測（前後）

方針 (b) なので「再ビルドして sha を再記録」を実施。前例どおりクリーンフルビルド
（rm -rf p004log → configure 3s exit 0 → build −j8 **241s exit 0**・errors 0・JIT・SERVER=ON）。
運搬は workspace bundle（sha256 `3826ed84…194e`・両側一致）→ nest clone が ref fetch（sha 一致で内容同一を証明）。

| 実測 | before | after |
|---|---|---|
| p004log `llama-server` | `47e6b477…b8c554`（= S4-01 記録） | `47e6b477…b8c554`（**ビット一致**） |
| p004log `libllama.so.1.1.0` | （S4-01 で未記録） | `0242b965…1579b`（**新 arm sha**） |
| p004log `libggml-sycl.so.1.1.1` | `16cba0b0…c74d3` | 同（一致） |
| `--version`（git ツリー外 cwd） | build 12963 @ `0adf435ae`（S4-01 記録） | **build 12964 @ 修正コミット** |

読み方（誤読防止・重要）: `llama-server` は薄いドライバで、修正 TU は `libllama.so.1.1.0` に
コンパイルされ、ビルド情報のコミット文字列は `libllama-common.so.1` に入ると実測で確認
（`linkage_provenance.txt`: commit 文字列 count=1 in libllama-common / 0 elsewhere）。
したがって (a) の話術だった「llama-server sha 一致=挙動不変」はこのビルド構成では成立の論理が
なく、今回の一致は単にドライバ側の入力が無変化という事実だけ。**以後の run は arm 同一性を
`--version`（build+commit）と `libllama.so.1.1.0` sha で記録すること**（`47e6b477` 単独では
`0adf435ae` ビルドと修正後ビルドを区別できない）。
全 sha・guards・制約の生実測: `bin_identity_s412.txt`（地図）＋ `s412-build-output.txt`（生ログ）。

## 5. 制約順守

- 共有ツリー `/mnt/nvme/XeLlama.cpp`: git 読み取りのみ（HEAD `431b7ccf4…` 前後一致を実測）。
  製品変更を共有ツリー・`campaign-2026-12` の製品範囲に入れず（追加は本証跡と result-004 索引 1 行のみ）。
- `0adf435ae` を amend せず追記のみ。merge なし（merge はオーナーのみ）。push なし
  （`origin/p004-capacity` は `0adf435ae` のまま = オーナーの同期判断に委ねる）。
- llama-server 起動ゼロ（`--version` 1 回のみ=S4-01 前例同一様式）。service inactive・pgrep 0 を
  前後実測。GPU 実測窓非使用。bbase/bafter-p003 非変更（sha 前後一致）。
- 実測済み系列（S4-03/S4-07/S4-11）の書き換えなし。「以後のビルドは修正後コミット」の所在のみ追記。
- SSH 資格情報はセッション内で有効なものを使用。ファイル・証跡・コミットに書き出しゼロ
  （ControlPath ソケットと環境変数のみ）。

## 再抽出コマンド

```sh
# workspace（/workspaces/XeLlama.cpp）
git rev-parse p004-capacity            # 修正コミット（0adf435ae の上の子）
git log --oneline -2 p004-capacity     # 修正コミット -> 0adf435ae（追記のみ）
git diff 0adf435ae p004-capacity       # §2 の diff（8 insertions / 3 deletions・1 file）
git diff --stat 5b9d26fc6 p004-capacity   # src/llama-context.cpp | 42 +（+42/−0）
# 述部の再抽出（predtest とバイト一致すべき 4 行）
git show p004-capacity:src/llama-context.cpp | sed -n '/static const bool enable/,/}();/p'
# Arc 機（修正後 arm）
cd /mnt/nvme/XeLlama.cpp/.packet002/repo && git rev-parse HEAD   # 修正コミット (detached)
sha256sum p004log/bin/llama-server      # 47e6b477…（不変・薄いドライバ）
sha256sum p004log/bin/libllama.so.1.1.0 # 0242b965…（修正込みの新 arm sha）
(cd /home/opencode && /mnt/nvme/XeLlama.cpp/.packet002/repo/p004log/bin/llama-server --version)
#   -> build 12964, commit = 修正コミット short sha（git ツリー外 cwd で実行）
# 生ログ所在: .packet002/s412/s412-build-output.txt / repo/p004log-{configure,build}-s412.log
```

## 成果物一覧（このディレクトリ）

`report.md`（本ファイル）・`bin_identity_s412.txt`（sha 前後・guards・arm 同一性の手引き）・
`diff-0adf435ae-fixcommit.txt`（修正の実 diff）・`s412-env-nonempty.patch`（format-patch）・
`s412_rebuild.sh`（実行スクリプト。初回 predtest 生成失敗を含む完全な履歴）・
`s412-build-output.txt`（ビルド生サマリ）・`linkage_provenance.txt`（リンケージとコミット文字列の
所在実測）・`predtest/`（スニペット・テストソース・3 ケース結果）・`EVIDENCE_SHA256.txt`（manifest）
