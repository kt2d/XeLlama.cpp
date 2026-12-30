# S3-01 報告 — 腕バイナリと同一性の準備（GPU 使わない）

- 実施: 2026-12-15T23:53Z〜2026-12-16（接続 Arc 機 ryzen-5600）/ Implement（Implement2・Row dispatch）
- 受理条件の正本: `.workflow_doc/10_plan.md` v2 §Task Breakdown S3-01 行（Requirements/Constraints/Risks 拘束力あり）
- 追加指示: S3-01 1 回目起動（cancelled）の `.packet002/` 棚卸し → **§0**
- 生成物: `campaign/packets/logs/packet-003/S3-01/`（本ファイルが地図）

## 0. 棚卸し（cancelled セッションの後始末）→ 結果「中途分なし・処置不要」

- `find .packet002 -newermt "2026-12-16 00:30"`（S-09 bundle 作成以降）は `s09-control/` 内部を
  除き **0 件**。ビルド系プロセス（cmake/ninja/icx/llama-server）も 0。
  → 1 回目起動は中途の clone/ビルドディレクトリを**残していない**。削除も使い回しも不要。
- `.packet002/` 上位の全項目 mtime が packet-002 の活動時刻と一致（詳細・生出力: `inventory.txt`）。
- `repo/.git` は HEAD=`9b26302a8` detached（S-02 のビルド後のまま）、追跡外は `bbase/` `bafter/` のみ。
- 本作業で消したものはゼロ。`s05-window/`・`s09-control/`・`repo/bbase`・`repo/bafter` は
  非変更（bbase/bafter の bin は sha256 で非変更を確認、`bin_identity.txt`）。

## 1. bbase 同一性（R4）= **一致・PASS**

- `sha256sum repo/bbase/bin/llama-server` = `3047c467a3999275d4bc00292253338497c40595a9417aa2b235cc94e2ea04ed`
  = S-05 baseline・S-09 ctrl1/ctrl2 conditions の bin_sha と完全一致。ドリフトなし。
- `--version` = `1.1.0-dev (build 12943, commit 714a139ec)`（`S-09-control/bbase_version.txt` と一致）。
  実行は `--version` のみ（GPU 接触なし。libiomp5.so のため oneAPI setvars 環境が必要だった）。
- mtime は S-02 ビルド時刻（Dec 15 09:35Z）のまま = 再ビルド・改変なし。

## 2. after 腕 = `campaign-2026-12 @431b7ccf4` 新規フルビルド（D1・S-02 同一方針）

- 場所: nest clone `.packet002/repo` を共有ツリー（読み取り元）から fetch →
  `campaign-2026-12-p003` ref（`431b7ccf488da084f5689ec07ee78adc39789754`）→
  `git checkout --detach 431b7ccf4…`（HEAD 実測記録）→ 新ビルドディレクトリ `bafter-p003`。
  **bafter（9b26302a8 腕）は流用も上書きもしていない**（D1 どおり。sha 非変更もスポット確認）。
- ツールチェーン: cmake 4.3.4 / Intel oneAPI DPC++/C++ 2026.2.0（S-02 と同一）。
- **JIT (owner-confirmed 2026-12-16)**: `GGML_SYCL_DEVICE_ARCH` 未設定（unset 前後 `[<unset>]` を
  summary に記録。configure 出力 `GGML_SYCL_TARGET=INTEL` = spir64_gen AOT 指定なし）。
  前世代の「UNCONFIRMED - assumption」注記は使用しない。
- configure: exit 0（2 秒）。ビルドフラグは S-02 と同一（Release・GGML_SYCL=ON・icx/icpx・
  UI/TESTS/EXAMPLES=OFF・**LLAMA_BUILD_SERVER=ON**・`-j 8`）。スクリプト: `build_arm_p003.sh`。
- **ビルド: exit 0・241 秒・`error:` 0 件・警告 15,821 件**（既存 SYCL ノイズ帯 15,819〜15,828 の中）。
- 実在性: 最終 `[100%] Built target llama-app`、ビルドディレクトリ 252M、
  `nm -C bafter-p003/bin/libggml-sycl.so | grep -c top_k_mask` = **31**（S-02 after と同型:
  op 1 + f32 15 + f16 15）。
- **bin sha256: `3321b51ee10c9da74afd7e726f46028e7828d05a59d45465f61f0d21b823122f`**、
  `--version` = `build 12949, commit 431b7ccf4`（= バイナリが該当ツリー由来の直接証拠）。
  libggml-sycl.so.1.1.1 sha `23613cd299c9…31e902`。全数値は `bin_identity.txt`。

## 3. `git diff --stat 9b26302a8 431b7ccf4`（情報・受理条件の確認項目）

- **`-- ggml/ llama/` レンジは空**（workspace と nest clone の両実測で 0 行 → 証拠 `diff-stat-9b26302a8-431b7ccf4.txt`、
  clone 側の実ファイルが `p003-diff-ggml-llama.txt`・0 バイト）。
- 全差分は 134 files +30,493/−0 で、**全ファイルが `campaign/` 配下**
  （packet-002 の証跡・result-002・ハーネス v3.1・build-arms スクリプト追記）。
  → D1 の预期どおり「9b26302a8 と 431b7ccf4 の ggml/llama ソースは同一」。
  数値の再再現: §7 のコマンド。

## 4. 見積の実測更新（10_plan.md S3-01 行に対する）

| 段階 | 見積 | 実測 |
|---|---|---|
| after フルビルド | ~240s | **241s**（configure 2s 別枠、exit 0） |
| Arc 側全工程（棚卸し＋fetch/checkout＋ビルド＋確認） | 10–15 分 | **~12 分**（23:53:11Z 接続 → 00:04Z 収集完了） |
| 最長無音 | <4 分 | ~4 分（ビルド 241s の間ビルドログ継続・外部イベントなし） |

## 5. 制約順守と nest clone の git 変化（監査用）

- **GPU 不使用**: コンパイル/リンクと `--version`（2 本）のみ。推論起動ゼロ。
  実行前後に llama-server プロセス 0・`llama-server.service = inactive`（read-only 確認・非接触）。
- **共有 git ツリー `/mnt/nvme/XeLlama.cpp` への git 書き込みゼロ**: 読み取りは
  `cat .git/refs/…`、`git fetch /mnt/nvme/XeLlama.cpp campaign-2026-12:refs/heads/campaign-2026-12-p003`
  （fetch は共有ツリー側から一方向の読み、書き込みは nest clone 側のみ）。
- **nest clone `.packet002/repo` の git 状態の変化（本作業の正当な所産・S3-02 以下はこの状態を前提にする）**:
  - HEAD: `9b26302a8` detached → **`431b7ccf488da…` detached**（after 腕のビルドに必要）
  - 新 ref: `campaign-2026-12-p003` = 431b7ccf4（clone ローカル）
  - 新規 untracked: `bafter-p003/`（ビルドディレクトリ 252M）
  - `bbase/`・`bafter/`・`s05-window/`・`s09-control/`・`s09-control/run-topk-mask-v3.sh`: 非変更
  - 共有ツリーの HEAD・ref は不変（`campaign-2026-12 = 431b7ccf4…` は**着手時点から**workspace と一致していた）
- `.packet001/` 存在確認のみ・非変更。本番 service 起動/停止なし。`solid-backends`/`main` 非触。merge なし。
- ハーネス正本 v3.1 sha 再確認: workspace と Arc の 2 箇所とも `b1fea5823ac42571857f7ba26f7f140f16d021953ec98d195890944967f51359` ✓。

## 6. 逸脱・注意（Design Arbitration）

1. **接続資格**: 当セッションに Arc 機認証なし（鍵不通）。オーナーがセッション内でパスワードを
   提供（2026-12-16）。`sshpass -e`＋SSH ControlMaster 経由でのみ使用し、認証情報は
   ファイル・ログ・証跡に一切書き出していない。前セッションの `/tmp/opencode/ssh/ap.sh` は
   sshpass ではなく別プロジェクト由来（誤読注意。閲覧による漏出なし）。
2. **p003-summary.txt の末尾欠落（見た目のみ）**: スクリプト終端の `source setvars.sh` が
   パイプラインのシェルを停止させ、`--version`/`du`/完了マーカーが summary に残らなかった。
   該当行は同一セッションで個別に再収集し `version_checks.txt` に保存（ビルド本体の
   exit=0/241s/警告・nm・sha256 は切れる前で truncate されずに記録済み）。
3. remote の `ls --time-style=+%FT%TZ` の `Z` はリテラル（実体 JST）。時刻の解釈誤りは report 内で補正済み。
4. GitHub origin push は不能のまま（前世代からの環境事実。D6 は `campaign-2026-12` ローカル commit で足り、push は不要と指示済み）。

## 7. 再抽出コマンド

```sh
# bbase / after bin sha（Arc 機）
sha256sum /mnt/nvme/XeLlama.cpp/.packet002/repo/bbase/bin/llama-server        # 3047c467a399…ea04ed
sha256sum /mnt/nvme/XeLlama.cpp/.packet002/repo/bafter-p003/bin/llama-server  # 3321b51ee10c…3122f
# ハーネス正本 sha（workspace と Arc）
sha256sum campaign/run-topk-mask-v3.sh .packet002/s09-control/run-topk-mask-v3.sh
# diff レンジ証拠（workspace の git ツリーで）
git diff --stat 9b26302a8 431b7ccf4 -- ggml/ llama/          # 空
git diff --name-only 9b26302a8 431b7ccf4 | cut -d/ -f1 | sort | uniq -c   # 134 campaign
# ビルドサマリ（Arc 機生ログ所在）
# .packet002/p003-summary.txt / repo/bafter-p003-configure.log / repo/bafter-p003-build.log
```

## 8. 成果物一覧（このディレクトリ）

`report.md`（本ファイル）・`inventory.txt`（棚卸し生記録）・`bin_identity.txt`（両腕＋ハーネス sha 一覧
＋S3-02/04 受け渡し値）・`p003-summary.txt`（ビルドサマリ生ログ・Arc 複写）・
`version_checks.txt`（truncate 分の再収集）・`build_arm_p003.sh`（実行スクリプト）・
`diff-stat-9b26302a8-431b7ccf4.txt`（workspace diff 証拠）・`p003-diff-ggml-llama.txt`
（clone 側の空 diff 実ファイル・0 バイト）・`EVIDENCE_SHA256.txt`（manifest）
