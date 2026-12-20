# PROMOTION-RECORD — packet-008 D6 昇格（2026-12-20・ops #87）

- 実行者: Implement（昇格 ops 専用セッション・dispatch #87 `ses_d6ec03b6fffegTVoWYEQ3CHk1G`）
- 実施日時: 2026-12-20 02:27–02:45 UTC（Arc=ryzen-5600 / ワークスペース）
- 手順根拠: 90_next_actions §オーナー待ち「D6 昇格裁定」行（2026-12-20 解除）・result-008 §14 relay (a)・premise-sheet §本番構成

## 1. オーナー裁定の逐語趣旨（セッション内・2026-12-20）

1. **D6 昇格承認 — merge・本番 restart・push を含む**。
2. `p008-fa`（=`fa6f0e67f`）を `campaign-2026-12`（tip `705058d6f9f8d5a28529189ee1a2d1effb9d099b`）へ merge。計測分岐 `p008-probe`/`p008-fa-meas` は**非 merge で保持**（push はする）。
3. **本番 restart を `GGML_SYCL_SPARSE_FA_QMAX=4` で実行**（オーナー確認済みの正確な値）。result-008 §14 の事実リストに値の記載がないのは **gap** であり、**昇格記録に値 4 を記録せよ**（本ファイル §3 で記録）。参考事実: 全計測腕の実走値=4（qmax_dump・+53.96%/+27.27% はこの値の実測）。
4. push: `campaign-2026-12`（merge 後新 tip）と資産分岐 `p008-probe`/`p008-fa`/`p008-fa-meas` を**証拠保全のために push**。認証問題はオーナー側 driver で解決済みの想定。失敗時はログを `/tmp/opencode/p008_push/` に保存して報告。
5. **ローテーション残置 6 ファイルの削除承認**（`archive/probe3.txt` と `.keep`×5）。

## 2. merge commit

- **昇格 merge commit: `1d0d5c21d4bfb4efceeddcd16b119d0b64cd9911`**（`--no-ff`・コミットメッセージ=昇格記録本文）
  - parents: `705058d6f…`（campaign tip・作業前に `.git/refs/heads/campaign-2026-12` を実測一致確認）+ `fa6f0e67fee5cc83670b77a8fb6fecf1fa4e9714`（`p008-fa` tip）
  - 衝突なし（ merge 前に経路重複ゼロ・`ggml/` は `6b470bb6e` 以降 campaign 側変更なしを実測）。diff = `ggml/src/ggml-sycl/fattn-sparse-gate.hpp`(新規)+`fattn-sparse.cpp`+`ggml-sycl.cpp` の **174+/9−** + `p008_fa/` unit 一式。merge 後の `ggml/` ツリーは `p008-fa` と **tree-identical**（`git diff p008-fa HEAD -- ggml/` = 0 行を実測）。
- **NEVER MERGE マーカーについて**: `fa6f0e67f` の `[NEVER MERGE - promotion is OWNER-ONLY per plan D6]` は**計測期の昇格抑止ガード**であり、本裁定（§1.1）により**解除**して merge された（ガードの意図＝オーナー判断なしの昇格防止は、本昇格がオーナー裁定そのものであるため充足）。
- 証跡系: CR 二門 PASS（S8-02C #75 / S8-07C #82）・CPU unit **62,500 checks / 0 failures**（本番ヘッダそのまま）・Test S8-10 独立再導出 **乖離 0**（verdict=pass）・result-008=`705058d6f`（両ゲート実測確定）。

## 3. 本番 restart 時の env 一覧（認証秘密なし・全文字）

premise-sheet §本番構成の env8 完全再現 + 昇格追加。**`GGML_SYCL_SPARSE_FA=1` は欠落時 sparse 全死（C5 教訓）のため必須**。`GGML_SYCL_SPARSE_FA_DEBUG` は**設定しない**（本番で未設定のまま）。不正値の shell profile export は禁止（CR-S807-07: 不正値は `ggml_check_sycl()` 通過プロセスを GGML_ABORT させる。**値 4 は正**）。`GGML_SYCL_DEVICE_ARCH` は指定なし=JIT（本番不動）。

```text
GGML_SYCL_SPARSE_FA=1
GGML_SYCL_SPARSE_FA_QMAX=4        # ← 本昇格の追加値（オーナー確認済み・§1.3 の gap 補完記録）
GGML_SYCL_FA_DPAS_SG8=1
GGML_SYCL_SPARSE_FA_PREFILL=32
GGML_SYCL_FA_ONEDNN=0
GGML_SYCL_DPAS_GEMM=0
LLAMA_SERVER_SLOTS_DEBUG=1
LLAMA_DFLASH_DEV=0
ZES_ENABLE_SYSMAN=1
```

（`LD_LIBRARY_PATH` は本番 start-server.sh 側の追記形で不変——本アカウントは start-server.sh を読めないため本記録では env8+QMAX のみを正とする）

## 4. 本番 restart 結果: **BLOCKED（root 権限）— root/owner 手順へ移管**

裁定は restart を含むが、Arc の `llama-server.service`（User=kent・`ExecStart=/home/kent/XeLlama.cpp/start-server.sh`）に対して ops アカウント `opencode` は**技術的に実行権限を持たない**ことを実測で確定（P-002 TASK-S05 と同型の権限壁。教訓の再発ではなく**環境が未変更**）:

| 探針 | 実測 |
|---|---|
| `sudo -n true` | 「I'm sorry opencode…」（拒否） |
| `sudo -n -l` | 「user opencode may not run sudo on ryzen-5600」 |
| `pkexec` | not found（非 sudo 特権経路なし） |
| `/home/kent` | `drwxr-x--- kent kent`（opencode は読取不可・start-server.sh 読み書き不可） |
| `systemctl restart llama-server`（sudo 経由） | 拒否（上記と同根） |

**restart 前後のサーブ状態（実測）**: 前後とも `systemctl is-active llama-server.service` = **inactive**・`pgrep -c llama-server` = **0**。本 ops は service を起動も停止もしていない（発見時状態のまま返却・P-002 前例準守）。サーブスモークは restart 完了後の owner/root 手順に附属。

**owner/root 用 runbook（restart 実行手順）**:
1. merge commit `1d0d5c21d` からのビルド済み binary 一式（bin 身元は §5）を、本番 deploy 規約に従い `/home/kent/XeLlama.cpp` の実行ツリーへ反映（start-server.sh の中身は opencode 読み取り不可のため本手順では名指し不能。bin + 同ディレクトリの `libllama.so`/`libllama-common.so`/`libggml-sycl.so` 等の一式 swap が最小）。
2. `start-server.sh` に `export GGML_SYCL_SPARSE_FA_QMAX=4` を追記（§3 の env8 は 2026-12-15 本番 environ 確認済みで既存のはず。**QMAX のみを追加**・`GGML_SYCL_SPARSE_FA_DEBUG` を入れない・値は 4 のみ。不正値 fail-CLOSED は起動時 GGML_ABORT）。
3. `systemctl restart llama-server` → `systemctl is-active`（active 確認）→ `/health` または短い completion 1 本でスモーク → 起動コマンド/env ファイルの QMAX 行を証跡に（server は ggml init dump を出さない実測〔Δ3〕のため env 実値はファイル側で証跡化する）。

## 5. 本番ビルド（merge commit から・Arc）と bin 身元

- 運搬: bundle（base `6b470bb6e`・7 commits・sha256 `c23378ce…58a8` 両側一致）→ Arc nest repo へ fetch（新 branch `p008-prom`。共有ツリー不触・stale nest ref 非更新の教訓 S5-01 準守）→ merge 用 worktree **`/mnt/nvme/XeLlama.cpp/.packet002/wt-p008merge`**（`wt-p008fa` と別）。
- graft 検波器全緑: `is-ancestor 6b470bb6e` OK・range count=7・tip `1d0d5c21d` 一致・parents `705058d6f`+`fa6f0e67f` 一致。
- ビルド: cmake Release・`-DGGML_SYCL=ON`・icx/icpx・UI/TESTS/EXAMPLES OFF・SERVER ON（S8-07/S8-02 と同一フラグ）。configure rc=0・**build rc=0**（02:33→02:37 UTC）。
- 警告: 総数 **15,819**（目安 15,828 と同水準・changed-file 非 deprecated **0**・新ファイル warnings **0** = S8-07 hygiene 一致）。
- NEO cache: pre **398 files / 731,680 kB** = post **398 / 731,680**（不変・JIT 教訓適合）。
- GPU 非接触（ビルド窓。production guard: service inactive・procs 0 全時点）。

bin 身元（`--version` + sha256。教訓準守で **libllama-common.so 含む**〔`llama_commit()` は libllama-common.so〕）:

```text
version: 1.1.0-dev (build 13014, commit 1d0d5c21d)   [IntelLLVM 2026.2.0 / Linux x86_64]
llama-server        c09424aab2f81be636ca5d0c2b43954591af37cf21acb7069bab72504cd29031
libllama.so         6c78c0656e3bf39fcafc59e108e90bc3239893f07f3c23092e01af08a886364d
libggml-sycl.so     c004f0ecd89b353a9b6a07d4be9b5821bc78484658cbb9f1fed5147c5fc853f4
libllama-common.so  5d5aa1c4f199d14045f364eb1591226db0bb1d4c18bc4871f9540c65c17bb72e
```

（`.so` は soname 実体 3 本同一 sha を実測確認済み。全文字ログ: Arc `/mnt/nvme/XeLlama.cpp/.packet002/xfer-p008prom/evid-build/bin_identity.txt`・`version.txt`・`build.log`/`configure.log`(gz 化前)・`guard_service_pre.txt`）

## 6. push 結果（ref 別）: **全 ref 失敗（publickey 拒否継続）・オーナー事項へ**

「認証問題はオーナー側 driver で解決済みの想定」に対し、**2026-12-20 02:34 UTC 実測で `git@github.com: Permission denied (publickey)` が継続**（P-006 からの owner-wait が未解決のまま）。`~/.ssh/id_ed25519` は存在するが GitHub 側に受理されず（`ssh -T` も拒否・agent に identity なし）。

| ref | 結果 | 備考 |
|---|---|---|
| `campaign-2026-12`（merge tip `1d0d5c21d`） | **失敗** rc=128 publickey | push 試行 2 回（昇格記録 commit の前後）とも同じ |
| `p008-probe`（`9d4a7a986`） | **失敗** rc=128 publickey | |
| `p008-fa`（`fa6f0e67f`） | **失敗** rc=128 publickey | |
| `p008-fa-meas`（`d29ab46d5`） | **失敗** rc=128 publickey | |

ログ: ワークスペース `/tmp/opencode/p008_push/push_attempts.txt`・`auth_diag.txt`。続行可能な ops（merge・ビルド・削除）は影響なく完遂。

## 7. ローテーション残置 6 ファイルの削除結果: **6/6 削除完了**

| ファイル | 結果 |
|---|---|
| `.workflow_doc/archive/probe3.txt` | 削除 |
| `.workflow_doc/archive/packet-007-decode-floor-rederivation/.keep` | 削除 |
| `.workflow_doc/archive/packet-007-decode-floor-rederivation/30_implement/.keep` | 削除 |
| `.workflow_doc/archive/packet-007-decode-floor-rederivation/checkpoints/P-007/1/.keep` | 削除 |
| `.workflow_doc/archive/packet-007-decode-floor-rederivation/checkpoints/P-007/2/.keep` | 削除 |
| `.workflow_doc/archive/packet-007-decode-floor-rederivation/checkpoints/P-007/3/.keep` | 削除 |

`find .workflow_doc -name ".keep"` = 0・`probe3.txt` なしを実測。dispatch 表記の `30_implement/` 直下・`checkpoints/P-007/{1,2,3}` は archive 内相対パスの実在位置に解決して削除（権限拒否なし）。

## 8. 本 ops の残タスク（他者手順へ）

1. **owner/root**: §4 runbook で restart（QMAX=4）+ active 確認 + スモーク。
2. **owner**: push 4 ref（§6。認証解決後に `git push origin campaign-2026-12 p008-probe p008-fa p008-fa-meas` で可。本記録 commit も campaign に含まれる）。
3. 地図・`00_project_state.md`・premise-sheet・`10_plan.md` への転記は Row（本 ops は非接触）。
