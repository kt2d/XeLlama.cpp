# S5-04 報告 — stage1: #32728 cherry-pick + sg8 退役 + ビルド（GPU なし）

- 実施: 2026-12-17（workspace /workspaces/XeLlama.cpp ＋ Arc 機 ryzen-5600）/ Implement（Row dispatch）
- 受理条件の正本: `.workflow_doc/10_plan.md` v1 §Task Breakdown S5-04 行（L230）
- 拘束: design-memo 改訂版（commit `ecf240a0c`）①（単一結論・esimd.hpp 全取り・sg8 退役）・⑧（cherry-pick 手順・削除側優先・F-10 pre-grep）・20_challenge.md §S5-03 運搬指定（F-10・F-11(a) 自己申告・F-08 注記）
- 生成物: 本ディレクトリ（`report.md` が地図）

## ① cherry-pick `-x` と衝突解決 — **完了**

作業場: Arc nest clone `/mnt/nvme/XeLlama.cpp/.packet002/repo` の `p005-xmx`（`d957b22e2` から）。

- 入力入手: **主経路**（design-memo ⑧）= Arc 側コミット指定 fetch。`git fetch --depth=2 https://github.com/ggml-org/llama.cpp e07f2c6cb…:refs/research/p005-32728` exit 0（`fetch.txt`）。bundle 予備経路は不要だった（Arc→GitHub 到達実測済）。
- **cherry-pick commit: `e09ad5d126d4aa7d55e4cf37da6569107e32bc28`**（author=cwriter 維持、トレーラ `(cherry picked from commit e07f2c6cb5a89f7a6439f39656fc24d2ad80455e)` 実在を workspace 側で再実測。`cherry_pick_commit_msg.txt`）
- 衝突は **2 ファイルのみ**（F-08 再実測: 予測形状どおり）: `esimd.hpp`（5 hunk 領域）・`ggml-sycl.cpp` **1 hunk（include のみ）**。`ggml-sycl.cpp` の残り 4 hunk と `fused-gemm.{cpp,hpp}`・`fused-gemm-esimd.cpp`・`common.hpp`・CMake ×2・`docs/backend/SYCL.md` は自動マージ（`conflict_status.txt`）。衝突は観測後 abort し、生ログ（`conflict_raw.txt`）に対して解決スクリプト（`s504_phaseA2.sh`）で再適用した。

### 衝突解決の実 Applied（削除側優先・design-memo ①/⑧）

| ファイル | 方針 | 実 Applied と証拠 |
|---|---|---|
| `esimd.hpp` | upstream 全取り（`checkout --theirs`） | 解決後ファイル sha256 `bef391d96f6457527ef6e788da7de0c205936a52b71bee1d0cdfe1bf44e9b972` = upstream オブジェクトと一致（A2 ログ）。hunk 単位の混合作業は作らない（①(a)） |
| `ggml-sycl.cpp` include hunk | 削除側優先。`pool.hpp`/`cross_entropy_loss.hpp` は復活させず、追加行 `xmx-compat.hpp`（32728 が新設する実ファイル）だけ生存 include の隣へ | Applied 後: `gated_delta_net.hpp` → `xmx-compat.hpp` → `top-k-mask.hpp`（`applied_ggml-sycl.cpp.diff`） |
| `xmx-compat.hpp`（新設） | そのまま | upstream と**バイト同一**（`git diff refs/research/p005-32728..HEAD -- …` 空・sha256 両側 `3a8342f731d6dd103d44d48df5870b9518fffc827224b2edfb0f3a6d807211c9`、`postpick_checks.txt`）。32728 の新設ファイルはこの 1 本のみ |

- 削除 op 復活機械検査（追加行 grep: `TIMESTEP_EMBEDDING|RWKV_WKV|GATED_LINEAR_ATTN|POOL_2D|POOL_1D|CROSS_ENTROPY|pool\.hpp|cross_entropy_loss\.hpp`）→ **0 hits**、`pool.hpp` 等不落維持 ✓。競合マーカー残留 0 ✓。
- LOCAL-ONLY 5 extern（`g_ggml_sycl_fa_dpas_sg8`/`dpas_gemm`/`xmx_sg8`/`xmx_sg8_grf`/`fa_sg8_probe`）= common.hpp:159–163 生存（stage3 和集合基準の維持確認）。

### F-10 自己申告（ビルド前 pre-grep・`pregrep_f10.txt`）

- esimd.hpp include 元は **2 箇所実測**: `mmvq.cpp:10`（`#` 後空格行）と `dmmv.cpp:12` — ⑧ 名指しどおり。
- dmmv 消費シンボルの upstream 生存: `GGML_SYCL_DMMV_ESIMD_WG_SIZE` **1**・`esimd_reorder_q_traits` **7**（期待 1/7 と一致）。併せて mmvq 非 sg8 経路の `xmx_supported` 1・`xmx_mul_mat_ncols` 1、`xmx_traits_q4_k_sg8` は upstream **0**（= 退役コミットまでのビルド不可は設計どおり）。
- 結果: 全取りで dmmv は切れなかった（dmmv TU ビルド成功＋nm の reorder_q 系 680 シンボル生存、`nm_stage1.txt`/`nm_supplement.txt`）。

## ② sg8 ハック退役コミット（追加行ゼロ）— **完了**

- **退役 commit: `d54627ec77cd28559501e154f2e8a97f0add906c`**（stage1 tip。cherry-pick とは**別コミット**で `-x` 出典の純度を分離）
- 削除内容（design-memo ①(b) の 3 箇所）: `ggml_sycl_mul_mat_vec_q_sg8` 定義（mmvq.cpp:2183–2232）・呼び出し（mmvq.cpp:2250–2254 の 5 行）・宣言+コメント（mmvq.hpp:117–132）。
- **追加行ゼロ実測: `git diff --cached --numstat` = mmvq.cpp `0 55` / mmvq.hpp `0 16`（挿入 0・計 71 削除）**（`sg8_retirement_checks.txt`・実 Applied 全文 `applied_sg8_removal.diff`）。`ggml_sycl_mul_mat_vec_q_sg8` 参照はビルドツリーから 0 化。
- ①(c) どおり `common.hpp` の sg8 系 extern と ggml-sycl.cpp の env 読出し・INFO（F-12 の no-op ダンプ行含む）は**保持**（dead knob・⑨-a。knob 自体の正式退役は S5-14 以降のオーナー判断）。
- stage 全体 diff（`d957b22e2..d54627ec7`）: 12 files, **+577 / −300**（内訳: cherry-pick 10 files +577/−229、退役 2 files +0/−71）。

## ③ フルビルド — **exit 0・error 0**（ビルド dir `p005s1`）

条件: JIT（`GGML_SYCL_DEVICE_ARCH=[<unset>]` を configure 前記録・`GGML_SYCL_TARGET=INTEL`・ビルドログ `GGML_SYCL_XMX_AOT_SG` grep **0**）、`LLAMA_BUILD_SERVER=ON`（UI/TESTS/EXAMPLES=OFF）、`set +u`/`set -u` guard、icx/icpx IntelLLVM 2026.2.0、cmake 4.3.4、`-j 8`。

- **最終ビルド（`s504_phaseB2.sh`）: configure exit 0（3 s）→ build exit 0・242 s・error 0・warning 15,755**（内訳 `warning_mix.txt`: esimd.hpp 710 に対し baseline p005base では 771・xmx-compat.hpp **0**・新種の警告なし）。
- **ビルド事故と回復（正直記録・`graft_repair.txt`）**: 初回ビルド（`s504_phaseB.sh`・09:41、exit 0・240 s）の `--version` が **build 115** を返した。原因は ① の `fetch --depth=2` が nest clone 全体に graft を作り（git 2.55 実測: `.git/shallow` 2222 行・mainline 上の 4 祖先で切断・`rev-list --count d957b22e2` が 12976→113・深いオブジェクトは prune 済み）、llama の build 番号が `git rev-list --count HEAD` 由来（scripts/build-info.sh）だったため。**`git fetch --unshallow origin`（共有ツリー=完全履歴・7 秒）で修復**し、`rev-list HEAD=12978`（12976+2）・HEAD 鎖の boundary 0・fsck clean を実測後に再ビルドした。拒否ビルドのログ sha256 は `0f91a0d3a6f0199f2d9cb5814f05af9487e66f1afe808c4680db6397ba501a55`（同一ファイル名に上書き済のため sha のみ記録。拒否 build dir は削除。コード sha 3 点は最終ビルドと一致しており、失われた実体はない）。**S5-06/S5-08 は by-sha fetch 直後に `rev-list --count HEAD` を確認し、必要なら同じ unshallow 手順を使うこと**。

## ④ bin 身元 — **完了**（詳細 `bin_identity.txt`）

- `--version` = `version: 1.1.0-dev (build 12978, commit d54627ec7)` / IntelLLVM 2026.2.0
- **libllama.so sha256 `398088a0682fe6677d3e8a01586e752af58e5d0e6763e9f7e8364f03caecb037`**（= .so.1 = .so.1.1.0。S5-10 A2 腕の受け渡し値）
- 参考（薄いドライバ規則）: llama-server `98e6b9f4…81ad80` / libggml-sycl `6bced2de…daeb2a`

## ⑤ シンボル生存の nm 記録 — **完了**（`nm_stage1.txt`・`nm_supplement.txt`）

| 検査 | 実測 | 期待 |
|---|---|---|
| `mul_mat_vec_q_sg8`（退役対象） | **0** | 0 |
| `ggml_sycl_op_mul_mat_vec_q(` | 1 | ≥1 |
| `mul_mat_vec_q_xmx`（mmvq XMX run 系） | 6 | ≥1 |
| `grouped_gemm`（demangle・NW8/NW16 併存） | **4409**（baseline p005base と**同数**。サンプルに `<block_q2_K, …, 8>` と `<…, 16>` 両方） | A770 実体化消滅なし |
| F-11(b) fattn sg8 系（`fattn`∧`sg8`） | **48** | ≥1（S5-05 の検査行へ先取り提供） |
| dmmv esimd reorder 系 | 680 | ≥1 |
| `nm -C \| grep -ci xmx` stage1 vs baseline | 4220 vs 1980（upstream xmx-compat 実体化の増加） | 参考 |
| `compile_commands.json` の `-DGGML_SYCL_SUPPORT_XMX` | 65 TU | >0（XMX 経路がビルドされていることの決定的証拠） |

射程注記（F-02）: stage1 diff に A770 XMX の実働経路が現れないのは正しい。「A770 8-wide 経路を消していない」の解釈は grouped GEMM 実体化＋FA sg8 の生存（上の 2 行）であり、XMX mmvq の復活要求と誤読しないこと（S5-05 への運搬）。

## F-11(a) 自己申告

- stage1 diff（`d957b22e2..d54627ec7`・両コミット含む）の**追加行のうち `fattn` を含むものは 0 hits**（`postpick_checks.txt`）。
- 32728 stat（10 ファイル）に `fattn-*` なしの再確認済（`--stat` 出力を収集）。nm 側（F-11(b)）も 48 シンボル生存を先取り記録した。

## 同期状況（workspace ↔ Arc）

- Arc `p005-xmx` = `d54627ec7`（製品 commit の本体。merge しない・push しない）。
- workspace `p005-xmx` = **同一 sha `d54627ec7` へ fast-forward 同期済**（git-over-ssh・ControlMaster 再利用・`d957b22e2..d54627ec7`）。Arc 側は fetch により読み取りのみ（書き込みなし）。
- Arc の nest clone には repo-local の committer identity（`tgym <…>`＝キャンペーンリポジトリ既存コミットと同一アイデンティティ）を初設定（`git config user.name/user.email`・この step の産物として記録）。
- scratch: `refs/research/p005-32728` は役目完了後削除（残 0）。graft 修復後の `.git/shallow` の残余境界は削除済み research 鎖専用で HEAD 鎖は完全（`graft_repair.txt`）。

## 制約順守

- GPU 起動なし（`--version` 1 回のみ・cwd=git ツリー外）。本番 llama-server は inactive/pgrep 0 を前後実測、非接触。
- 共有ツリー `/mnt/nvme/XeLlama.cpp` は git 読み取りのみ（HEAD `431b7ccf4` 前後不変）。既存資産 bbase/bafter/bafter-p003/p004log/p005base の sha 前後一致（`assets-after.txt`）。
- merge・push・tag なし。地図・`00_project_state.md`・`campaign/premise-sheet.md` へ書き込みなし。
- SSH 資格情報は `SSHPASS` 環境変数のみ（`sshpass -e`）。ファイル・ログ・証跡・コミットメッセージへの混入ゼロを実測（証跡収集後 grep ヒット 0）。ControlMaster は `ssh -O exit` で終了。

## 逸脱・教訓（Design Arbitration）

1. **逸脱（回復済）**: 初回ビルドの build 番号 115（上記 ③ の graft 事故）。`fetch --depth=2` が nest clone 全体を shallow 化し深い履歴が prune される挙動（git 2.55 実測）が原因。unshallow 修復＋同一ツリーの再ビルドで最終ビルドは条件充足（build 12978）。実測ログ・sha・修復検証をすべて残した。
2. **教訓（S5-06/S5-08 へ運搬）**: **by-sha `--depth=2` fetch の直後に `git rev-list --count HEAD`（期待: 直近 tip の実測値+追加分）を確認**する。切断していたら `git fetch --unshallow origin`（共有ツリーが完全履歴・秒単位）で修復してからビルドする。build 番号は `rev-list --count HEAD` 由来なので、これが history 健全性の無料検波器になる。
3. 教訓（軽量）: Arc の nest clone は今回の cherry-pick が初コミットで identity 未設定だった（repo-local で解決）。衝突解決スクリプトの細部（`xargs` に shell 関数は渡せない、インデント付き `}` の assert）は 2 回のスクリプト分割で修正（A2→A2b→A2c。いずれも HEAD/作業ツリーの無傷を実測してから再実行しており副作用なし）。

## 再抽出コマンド

```sh
# workspace（/workspaces/XeLlama.cpp）
git rev-parse p005-xmx                       # d54627ec77cd28559501e154f2e8a97f0add906c
git log -1 --format=%b e09ad5d12 | grep cherry   # (cherry picked from commit e07f2c6cb…)
git diff --numstat d957b22e2 e09ad5d12       # cherry-pick 10 files
git diff --numstat e09ad5d12 d54627ec7       # 0 55 mmvq.cpp / 0 16 mmvq.hpp（追加行ゼロ）
git diff d957b22e2..d54627ec7 | grep -E '^\+.*(pool\.hpp|CROSS_ENTROPY|TIMESTEP_EMBEDDING)' || echo 0-hits
git diff d957b22e2..d54627ec7 | grep -c '^\+.*fattn' || echo 0-hits   # F-11(a)
# Arc 機（opencode@192.168.0.31）
cd /mnt/nvme/XeLlama.cpp/.packet002/repo
git rev-parse p005-xmx; git rev-list --count HEAD     # d54627ec7… / 12978
(sha256sum p005s1/bin/libllama.so)                    # 398088a0…ecb037
(cd /home/opencode && /mnt/nvme/XeLlama.cpp/.packet002/repo/p005s1/bin/llama-server --version)
nm -C p005s1/bin/libggml-sycl.so | grep -c mul_mat_vec_q_sg8       # 0
nm -C p005s1/bin/libggml-sycl.so | grep -c grouped_gemm            # 4409 (= p005base)
```

## 成果物一覧（このディレクトリ）

`report.md`（本ファイル）・`bin_identity.txt`（条件ヘッダ＋身元＋S5-10 受け渡し）・
`fetch.txt`・`pregrep_f10.txt`（F-10）・`cherry_pick_attempt.txt`/`conflict_status.txt`/`conflict_raw.txt`/`unmerged_files*.txt`（衝突の生記録）・`cherry_pick_apply.txt`/`cherry_pick_commit_msg.txt`（適用と `-x` トレーラ）・`postpick_checks.txt`（復活 0・バイト同一・extern 生存）・`sg8_retirement_checks.txt`/`applied_sg8_removal.diff`（追加行ゼロ実測）・`applied_full.diff`/`applied_ggml-sycl.cpp.diff`（実 Applied 全文）・`version.txt`/`bin_identity_build.txt`/`build_log_shas.txt`/`warning_mix.txt`・`nm_stage1.txt`/`nm_supplement.txt`（⑤・F-11(b)）・`graft_repair.txt`（事故と修復の実測）・`assets-after.txt`・スクリプト `s504_phaseA.sh`/`s504_phaseA2.sh`/`s504_phaseA2b.sh`/`s504_phaseA2c.sh`/`s504_phaseB.sh`/`s504_phaseB2.sh`・`EVIDENCE_SHA256.txt`（manifest）
