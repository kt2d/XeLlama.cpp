# S6-01 報告 — packet 追跡・nest clone tip 更新・p006-gdn-fuse 切断・p006base ビルド（GPU なし）

- 実施: 2026-12-18（workspace /workspaces/XeLlama.cpp ＋ Arc 機 ryzen-5600）/ Implement（Row dispatch・packet-006 / D1）
- 受理条件の正本: `campaign-2026-12` 上の `.workflow_doc/10_plan.md` v1 分解表 S6-01 行
  （build exit 0・bin 身元（`--version`＋libllama.so sha）・両側 branch sha 一致・既存資産 sha 非変更・本 bundle＋EVIDENCE。GPU なし）
- 生成物: `campaign/packets/logs/packet-006/S6-01/`（本ファイルが地図）
- 常設実務: **本 bundle 自身の commit sha は文書内に書かない**（自己参照は不可能。sha の受け渡しは dispatch 応答経由で Row へ）。本 step が作成した他コミット（packet 追跡）の sha は生実測と再抽出コマンドにのみ実測値として現れる（identity としての引用は避ける）。

## ① packet-006 現文の追跡コミット → **完了**

- 実測: `campaign/packets/packet-006-gdn-replay-fusion.md` は dispatch 時点で **untracked**（地図の前提どおり）。
- 前例 `4cce478a7`（packet-005 追跡）と同形式 `campaign: track packet-006-gdn-replay-fusion.md` を
  `campaign-2026-12` へ直接 commit（**path-scoped add・ステージ 1 ファイルのガード実行**・push なし）。sha は dispatch 応答で Row へ。
  作成後の tip が本 bundle の基点。

## ② 作業ブランチ `p006-gdn-fuse` を `79ab8b248` から切断 → **両側一致 PASS**

| 側 | ref 実測 | 値 |
|---|---|---|
| workspace | `git rev-parse p006-gdn-fuse` | `79ab8b248104ee353ba9d19885c6c218e90b613f` ✓ |
| Arc nest clone | checkout 後の HEAD を兼ねる（`phaseA2-log.txt`） | 同 sha ✓（`checkout.txt`） |

- workspace: 切断後も HEAD は `campaign-2026-12` のまま（tracked dirty 0・`workspace_git-raw.txt`）。
- Arc: `checkout exit 0`・Switched to a new branch 'p006-gdn-fuse'・tracked dirty 0・他 ref 非変更
  （`nest-refs-before.txt`/`nest-refs-after.txt`。製品ブランチ `p005-xmx`=`341a3e925` 保持のまま）。

## ③ Arc nest clone を tip へ更新（bundle・`--no-tags`） → **完了**

- 運搬: workspace `git bundle`（tip=`refs/heads/campaign-2026-12`、prereq `d957b22e2`、420,816 B、
  sha256 `75a06100…b18cb4`）→ scp → Arc `.packet002/s601/`。**両側 sha256 一致**・
  `git bundle verify` exit 0・**`git fetch --no-tags <bundle> campaign-2026-12` exit 0**・
  FETCH_HEAD == tip（`fetch.txt`）。S5-01 前例どおり FETCH_HEAD への一方向で、nest 内の旧局所 ref
  `campaign-2026-12`(=`8099914ec`) には触れない（ref 更新と HEAD 移動の分離）。
- **更新前の実 HEAD（正直記録）**: nest clone = `341a3e925`（branch `p005-xmx`）。
  地図 Notes の「HEAD 最終実測 `431b7ccf4`」は**共有ツリー**側の陈旧値で、nest clone とは別対象。実測を正とする。
- **共有ツリー `/mnt/nvme/XeLlama.cpp` HEAD 実測 = `79ab8b248`（branch campaign-2026-12）**:
  地図 Notes の `431b7ccf4` は陈旧と実測確認（本 step で更新したのではない。**読み取りのみ**・
  `--no-optional-locks`・前後一致）。nest clone の origin はこの共有ツリー。

### graft 検波器（教訓 4）— v1 誤発火 → 修正 v2 で PASS

- v1 ゲートは `rev-list --count` 期待値 355/356（workspace 実測由来）で **exit 47・発火**。
  **原因は定数誤り**: workspace 側リポジトリ自体が shallow で、355 は workspace の浅い境界の切断痕。
  発火時点で **checkout 前＝無副作用**（正直記録: `phaseA-v1-gate-false-fire-log.txt` は冪等再実行の生ログ。
  全工程が読み取り＋同一 bundle の再 fetch で、初回実行と同出力・初回も exit 47）。
- 実態実測（Arc・読み取り）: `shallow=true` は**更新前から既存**の旗。境界コミット 3 件
  （`196ccf48`/`4e79b861`/`92158bf8`）はいずれも FETCH_HEAD/tip の系譜に**非所属**の別系統の遺物。
- 修正検波器 v2（`phaseA2-log.txt`）の判定内容:
  - 境界範囲カウント `rev-list --count d957b22e2..FETCH_HEAD` = **11** == workspace 側同一範囲実測 **11**（shallow に影響されない有界範囲）
  - `rev-list --count FETCH_HEAD` = **12987** == S5-01 の `--version` build 12976 ＋ 11（build 番号は commit 数。独立裏取り）
  - `merge-base --is-ancestor 79ab8b248 FETCH_HEAD` exit 0・BASE object 存在
  - → **campaign 射程の履歴は完全**。切断なし。`--unshallow` 不要（旗だけ既存取り決め。前世代 4 つが同状態で運用実証）

## ④ p006base フルビルド（JIT・SERVER=ON） → **exit 0・242 s PASS**

- 新規ビルド dir `p006base`（既存 `p005*` 系は非依存・非接触。事前存在チェック付き）。
- configure exit 0（3 s）・**build exit 0・242 s**（前例帯 ~240–250 s 内）。error 0・warning 15,825（既存ノイズ帯内）。
- JIT 実測: `GGML_SYCL_DEVICE_ARCH=[<unset>]`（configure 前）・`LLAMA_BUILD_SERVER=ON`。
  `set +u`/`set -u` guard 込み（教訓）。
- **bin 身元（常設実務）**: `--version` = `1.1.0-dev (build 12986, commit 79ab8b248)` ／
  **libllama.so sha256 `3335f32d…419916`**（正）。llama-server `bee0637e…`・libggml-sycl `0ae3bb5a…` は参考値
  （薄いドライバ規則）。全容・S6-11/S6-12 受け渡し値は `bin_identity.txt`。

## ⑤ 既存資産 sha 非変更・共有ツリー git 読み取りのみ・本番非接触 → **PASS（前後 2 回）**

| 項目 | before | after | 期待（記録） | 判定 |
|---|---|---|---|---|
| bbase llama-server | `3047c467…ea04ed` | 同 | 地図 Notes / S4-01 | ✓ |
| bafter-p003 llama-server | `3321b51e…3122f` | 同 | 同 | ✓ |
| bafter llama-server | `d9874b05…ba368` | 同 | S4-01 | ✓ |
| p004log llama-server | `47e6b477…8c554` | 同 | S4-01 | ✓ |
| p004log libllama.so.1/.1.1.0 | `0242b965…1579b` | 同 | S4-12 | ✓ |
| p004-run/run-p004-replay.sh | `e7640305…aec37` | 同 | S4-03 | ✓ |
| s09-control/run-topk-mask-v3.sh | `b1fea582…f51359` | 同 | 正本 | ✓ |
| p004-run / p003-run dir | 所在確認（`run-dirs.txt`） | 非接触 | — | ✓ |

- drift diff **空**（`assets-drift.txt` 0 B・`phaseB-log.txt`）。台帳は before/after 対称（8 項目）。
- 本番 llama-server: `systemctl is-active`=**inactive**・pgrep 0 を**前後実測**。触れていない。
- GPU 起動ゼロ: ビルド（コンパイル/リンク）と `llama-server --version` 1 回（cwd=/home/opencode）のみ。

## 制約順守

- 共有ツリーへの git 書き込みゼロ・nest clone 以外への git 書き込みゼロ（FETCH_HEAD・branch 切断のみ）。
- merge・push・tag なし。前提シート・地図・`00_project_state.md` 非接触。
- Arc SSH は環境変数経由 `sshpass -e`（ControlMaster 使用・`-O exit` でクローズ）。
  認証情報のファイル/ログ/証跡/コミットメッセージ混入ゼロをコミット前に `grep -rF` で実測。
- スクリプトは初回実行前に `bash -n`（`s601_phaseA.sh`/`s601_phaseA2.sh`/`s601_phaseB.sh`）。
  自己参照 `$0` なし・絶対パス。`set +u` guard 実装。

## 逸脱・教訓（Design Arbitration）

1. **教訓（graft 検波器の期待値は受入側で測る）**: `rev-list --count` の期待値を workspace 実測から取ったが、
   workspace も shallow（境界 355）で誤りを招いた。正しい検波器は「受入側の絶対カウント」ではなく
   **両側で一致する有界範囲カウント**（`d957b22e2..tip`=11）＋`--is-ancestor`＋shallow 境界の系譜帰属検査。
   誤発火は checkout 前停止＝無副作用。`--unshallow` は campaign 射程外の既存旗への過剰修復になるため不実施と裁定。
2. **事実実況（地図 Notes の陈旧 2 点）**: 共有ツリー HEAD は `79ab8b248`（Notes の `431b7ccf4` は陈旧）。
   nest clone の更新前 HEAD は `341a3e925`（`p005-xmx`）。次 step 運搬は実測値を正とする。
3. **裁定（「tip へ更新」の射程）**: 一方向 bundle fetch（FETCH_HEAD==tip）＋作業ブランチ切断で充足と裁定。
   nest 内旧 ref `campaign-2026-12`(`8099914ec`) は意図的非更新（S5-01 教訓 2 の続行）。
4. 教訓（再確認・継続）: `.gitignore` の `*.log` 対策で生ログは `.txt` にリネーム（`phaseB-log.txt`）。
   ビルド生ログ本体は Arc 側に所在・sha を `buildlog-shas.txt` に記録。

## 再抽出コマンド

```sh
# workspace（/workspaces/XeLlama.cpp）
git rev-parse p006-gdn-fuse        # 79ab8b248104ee353ba9d19885c6c218e90b613f
git rev-list --count d957b22e2..campaign-2026-12   # 本 bundle commit 直後で 12（追跡まで 11 ＋ 証跡 1。証跡 commit 前は 11）
# Arc 機（opencode@192.168.0.31）
cd /mnt/nvme/XeLlama.cpp/.packet002/repo
git branch --show-current; git rev-parse HEAD      # p006-gdn-fuse / 79ab8b248…
git rev-list --count HEAD                          # 12986
git rev-list --count d957b22e2..FETCH_HEAD         # 11（tip が FETCH_HEAD に残っている間に限る。その後は再 fetch か bundle commit sha で行う）
sha256sum p006base/bin/libllama.so                 # 3335f32d…419916
(cd /home/opencode && /mnt/nvme/XeLlama.cpp/.packet002/repo/p006base/bin/llama-server --version)
sha256sum bbase/bin/llama-server                   # 3047c467…ea04ed
sha256sum ../p004-run/run-p004-replay.sh           # e7640305…aec37
git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD   # 79ab8b248…（共有ツリー。読み取りのみ）
```

## 成果物一覧（このディレクトリ）

`report.md`（本ファイル）・`bin_identity.txt`（条件ヘッダ＋身元＋S6-11/S6-12 受け渡し）・
`workspace_git-raw.txt`（workspace 側の生 git 実測：追跡コミット・切断・範囲カウント）・
`phaseA-v1-gate-false-fire-log.txt`（検波器 v1 誤発火の正直記録・冪等再実行）・
`phaseA2-log.txt`（検波器 v2 PASS→branch 切断）・`phaseB-log.txt`（ビルド→身元→post-state）・
`version.txt`・`bin_identity_build.txt`・`buildlog-shas.txt`・
`assets-before.txt`・`assets-after.txt`・`assets-drift.txt`（空＝非変更）・`run-dirs.txt`・
`nest-refs-before.txt`・`nest-refs-after.txt`・`nest-gitlog1.txt`・
`bundle-verify.txt`・`fetch.txt`・`checkout.txt`・
`s601_phaseA.sh`（v1・検波器期待値誤り）・`s601_phaseA2.sh`（修正）・`s601_phaseB.sh`・
`EVIDENCE_SHA256.txt`（manifest）
