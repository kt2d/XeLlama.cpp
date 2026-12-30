# S5-01 報告 — nest clone 更新・作業ブランチ切断・baseline ビルド（GPU なし）

- 実施: 2026-12-17（workspace /workspaces/XeLlama.cpp ＋ Arc 機 ryzen-5600）/ Implement（Implement2・Row dispatch #42）
- 受理条件の正本: `.workflow_doc/10_plan.md` v1 §Task Breakdown S5-01 行（L227。D2・D6 拘束力あり）
- 生成物: `campaign/packets/logs/packet-005/S5-01/`（本ファイルが地図）

## ① nest clone 更新: bundle 受入 → `d957b22e2` checkout → **完了**

- workspace `git bundle`（tip `refs/heads/campaign-2026-12`=`d957b22e294f6140149890eea6c86565682c41bb`、
  prereq `431b7ccf4`、1,033,125 B、sha256 `da96b627…51ca86`）→ scp → Arc `.packet002/s501/`。
  Arc 側 sha256 一致・`git bundle verify` exit 0・`git fetch` exit 0（`bundle-verify.txt`/`fetch.txt`）。
- nest clone HEAD 前 = `eb42a7239…` **detached**（= p004-capacity の S4-12 修正後 tip。地図 Notes の
  「HEAD=`0adf435ae`」は S4-12 前の状態で陈旧。`eb42a7239` が `d957b22e2` の祖先であることは
  workspace で `merge-base --is-ancestor` 実測済み＝矛盾ではない）。
- `git checkout --detach d957b22e2` exit 0・tracked dirty 0 行（`checkout.txt`）。実行時刻 06:24:09Z。

## ② 作業ブランチ `p005-xmx` 切断（D6）→ **完了**

- nest clone: `git checkout -b p005-xmx` exit 0 → `p005-xmx @ d957b22e2`（`phaseA-log.txt` 末尾）。
- workspace にも同名 ref を切断（`branch_cut.txt`）。push なし・この step での製品 commit なし（指示どおり）。
- nest clone の他 ref 非変更（`nest-refs-before.txt`。fetch は FETCH_HEAD のみへの一方向で
  `campaign-2026-12`(=`8099914ec`) の旧局所 ref に触れていない）。

## ③ baseline フルビルド exit 0 → **完了（242 s）**

- 新規ビルドディレクトリ `p005base`（既存 `p004log` 等は再利用せず。事前存在チェック付き）。
- configure exit 0（3 s）→ フルビルド **exit 0・242 s**（前例 240 s と同帯。`[100%] Built target llama-app`）。
  error 0・warning 15,826（既存ノイズ帯 15,819〜15,828 内）。
- JIT（`GGML_SYCL_DEVICE_ARCH=[<unset>]` を configure 前に実測記録）・`LLAMA_BUILD_SERVER=ON`・
  `set +u`/`set -u` guard 込みのビルドスクリプト（`s501_phaseB.sh`）。
- 生ログ所在（Arc）: `.packet002/repo/p005base-configure.log`（sha `4621489f…45a4b6`）/
  `p005base-build.log`（sha `5f6d59c5…26a996`）。サマリ: `phaseB-log.txt`。

## ④ bin 身元記録（常設実務）→ **完了**

- `--version` = `version: 1.1.0-dev (build 12976, commit d957b22e2)` / IntelLLVM 2026.2.0
  → ツリー由来の直接証拠。**libllama.so sha256 `2e06be6a7410b12e43f1ae8440ab5f0b223bfe41f1a3a36dd1d2df69fe8daa13`**。
- llama-server 単独 sha（`0971fd38…a8c65`）と libggml-sycl（`80bfea22…a1879a`）は参考値（薄いドライバ規則）。
- 全容と S5-10 受け渡し値は `bin_identity.txt`（条件ヘッダ＋参考 sha 区別明記）。

## ⑤ GPU エヌメレーション再実測（読み取りのみ・GPU 起動なし）→ **A770+B60 2 モジュール確認 PASS**

- `sycl-ls` exit 0（`sycl-ls.txt`）: level_zero:0 = **Arc Pro B60** / level_zero:1 = **Arc A770**
  （opencl 側にも同 2 モジュール。opencl CPU 1 は別枠）。
- `lspci -nn` モジュール監査（`lspci-gpu.txt`）: `06:00.0 DG2 [Arc A770]` + `10:00.0 Battlemage G21 [Arc Pro B60]`
  → result-001 §4 の実認と一致。**A770 不在ではないので停止条件は非発火**。
- 正直記録: gate 初版は「`:gpu` 行 2 本」を期待して誤発火した（OPENCL と LEVEL_ZERO の 2 ランタイムが
   each 2 GPU を列挙するため実際は 4 行）。実測出力の实质は PASS と判定し、gate を
  「level_zero `:gpu` 2 本＋A770/B60 名指し＋lspci BDF」に修正して再実行。
  誤発火ログ = `phaseA-v1-gate-false-fire-log.txt`（この時点で fetch/ビルド未実施＝無副作用）。

## ⑥ 既存資産非変更・共有ツリー git 読み取りのみ → **PASS（前後 2 回実測）**

| 項目 | before | after | 期待（記録） | 判定 |
|---|---|---|---|---|
| bbase llama-server | `3047c467…ea04ed` | 同 | 地図 Notes | ✓ |
| bafter-p003 llama-server | `3321b51e…3122f` | 同 | 同 | ✓ |
| bafter llama-server | `d9874b05…ba368` | 同 | S4-01 | ✓ |
| p004log llama-server | `47e6b477…8c554` | 同 | S4-01 | ✓ |
| p004log libllama.so.1/.1.1.0 | `0242b965…1579b` | 同 | S4-12 | ✓ |
| harness v3.1 | `b1fea582…f51359` | 同（`harness-recheck-after.txt` でビルド後再実測） | 正本 | ✓ |
| p003-run / p004-run | 所在確認（`run-dirs.txt`） | 非接触 | — | ✓ |
| 共有ツリー `/mnt/nvme/XeLlama.cpp` HEAD | `431b7ccf4` (branch campaign-2026-12) | `431b7ccf4` | 前世代から不変 | ✓ |

- 読み取りは `git --no-optional-locks` を使用。git 書き込みは nest clone 自 repo のみ
  （FETCH_HEAD・detach checkout・`p005-xmx` 新設＝正規の作業産物）。
- `assets-drift.txt` の 7d6 は「before 側だけ harness 行を含む」台帳アシンメトリで、
  harness はビルド後に再実測して正本 sha と一致（上表）。資産の実ドリフトはゼロ。
- 本番 llama-server: `systemctl is-active` = **inactive**・pgrep 0 を前後で実測。触れていない。

## 制約順守

- GPU を起動していない: 列挙は `sycl-ls`/`lspci` の読み取りクエリのみ。ビルドはコンパイル/リンクと
  `--version` 1 回（cwd=/home/opencode・git ツリー外）。llama-server の推論起動ゼロ。
- 共有ツリーへの git 書き込みゼロ・merge/push/tag なし・前提シート/地図/state への書き込みなし。
- 前世代資産（bbase/bafter/p004log/ハーネス/run ハーネス dir）は読み取りと sha 実測のみ。
- SSH 資格情報は環境変数のみで使用（`sshpass -e`）。ファイル・ログ・証跡・コミットメッセージへの
  混入ゼロを実測（証跡収集後 `grep -r` ヒット 0 件を確認）。ControlMaster は `ssh -O exit` で終了。

## 逸脱・教訓（Design Arbitration）

1. **教訓（gate 設計）**: 「GPU 2 モジュール」を sycl-ls の行数で判定するのは誤り（ランタイム
   OPENCL/LEVEL_ZERO が each 全 GPU を列挙して 4 行）。モジュール数は level_zero `:gpu` 本数＋
   lspci の物理 BDF で判定するのが正しい。誤発火は停止条件の誤訳別であり、実機異常ではなかった。
2. **教訓（fetch と ref）**: bundle fetch は FETCH_HEAD への一方向で行い、nest clone 内の同名旧局所 ref
   （`campaign-2026-12`=`8099914ec`）には触れない。ref 更新と HEAD 移動を分離して記録できる。
3. **教訓（`$(cat file)` 陷阱）**: 資格情報をファイルから読む際 `cat` だと shebang 等を取り込んで
   不正値になる（`source`/実行 stdout を取れ）。初回接続失敗はこれで、実機の認証異常ではなかった
   （ap.sh 現値は有効）。
4. 地図 Notes の nest clone HEAD（`0adf435ae`）は陈旧で実測は `eb42a7239`（detached）。
   S4-12 の「追記のみ新コミット」系列と整合しており矛盾ではないが、次 step 運搬時は実測値を優先すること。
5. 自分の commit sha は本リポジトリ側に書かない（常設実務）。

## 再抽出コマンド

```sh
# workspace（/workspaces/XeLlama.cpp）
git rev-parse campaign-2026-12   # d957b22e2…（本 step の証跡 commit 前の tip）
git rev-parse p005-xmx           # d957b22e2…
# Arc 機（opencode@192.168.0.31）
cd /mnt/nvme/XeLlama.cpp/.packet002/repo
git branch --show-current; git rev-parse HEAD     # p005-xmx / d957b22e2…
sha256sum p005base/bin/libllama.so                # 2e06be6a…daa13
(cd /home/opencode && /mnt/nvme/XeLlama.cpp/.packet002/repo/p005base/bin/llama-server --version)
sycl-ls | grep level_zero                          # B60(:0) + A770(:1)
sha256sum bbase/bin/llama-server                   # 3047c467…ea04ed
git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD   # 431b7ccf4（共有ツリー不変）
```

## 成果物一覧（このディレクトリ）

`report.md`（本ファイル）・`bin_identity.txt`（条件ヘッダ＋身元＋S5-10 受け渡し）・
`branch_cut.txt`（workspace/Arc の ref 操作）・`phaseA-log.txt`（guards→エヌメレーション→fetch→checkout→切断）・
`phaseA-v1-gate-false-fire-log.txt`（gate 誤発火の正直記録）・`phaseB-log.txt`（ビルド→身元→post-state）・
`sycl-ls.txt`・`lspci-gpu.txt`・`assets-before.txt`・`assets-after.txt`・`assets-drift.txt`（台帳アシンメトリ説明は⑥）・
`harness-recheck-after.txt`・`bin_identity_build.txt`・`version.txt`・`bundle-verify.txt`・`fetch.txt`・
`checkout.txt`・`nest-refs-before.txt`・`run-dirs.txt`・`s501_phaseA.sh`（v2・修正版）・
`s501_phaseB.sh`・`EVIDENCE_SHA256.txt`（manifest）
