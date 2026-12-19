# S5-08 — #31313 lightning indexer VEC/XMX の cherry-pick (stage3 / packet-005)

- 実施: 2026-12-17 (Implement Agent session)
- 手順根拠: plan §S5-08 行 (v1 L234) / design-memo ④⑥⑦⑧ / review §S5-07 ④ 持ち越し 6 項目
- 対象: 上流 `d6affb538d63b02a8d7166b8a0ff3a1add18d522` (= #31313, "sycl: lightning indexer VEC and XMX optimization")
- 適用先: Arc nest clone `p005-xmx` stage2 tip `e2a32859139e80a43042838fe6f9cc8f7fdb6062`
- **成果コミット: `341a3e925489ee4b873edfcb99bf9adcd74bda04`** (`-x` トレーラー確認済み、親 = stage2 tip、ビルド番号 12980)
- GPU 起動なし (ステップ定義どおり)。本番 llama-server は実行前後で inactive / pgrep 0。共有ツリー `/mnt/nvme/XeLlama.cpp` HEAD `431b7ccf4` 前後不変 (読み取り専用遵守)。

## 1. 実施内容

1. **ワークスペース・ドライラン** (git 2.34.1 には `merge-tree --write-tree` がないので scratch worktree): stage2 tip 上で `cherry-pick -x --no-commit` → コンフリクト形状を予測し、 union 解決後の適用 diff sha256 まで確定 (`dryrun_crosscheck.txt`)。
2. **Arc Phase A**: ガード → by-sha fetch `--depth=2 --no-tags` (7s) → **グrafted 検出** (`rev-list --count HEAD` = 12979 / HEAD 連鎖 boundary 0 = CUT なし、repair 不要) → cherry-pick 試行 → 生コンフリクト記録 → abort。
3. **Phase A2**: 再 pick → python で 4 ブロック全て **UNION 解決** (ブロック数 common.hpp=1 / ggml-sycl.cpp=3 を予測値と照合、違えば停止するアサーション) → パルスコープ add → `--continue` → コミット (8 ファイル = #31313 の全ファイルelist、rev-list 12980)。
4. **Phase A4**: postpick チェック総当たり + numstat/適用 diff 抽出 (A2 のチェック群がバッシュ引用符バグで実行されなかったことの回収。コミット自体は設計どおり生成済み。`recovery_log.txt`)。
5. **Phase A3**: opt-in デフォルト不変式の機械検証 (ソース突合のみ。`opt_in_invariance.txt`)。
6. **Phase B**: 新規ビルド dir `p005s3` (JIT、setvars は `set +u` ガード) → **build exit 0 (249s)** → bin 同一性 → nm 継続カウンタ → アセットガード → research ref 削除。
7. ワークスペース `p005-xmx` を git-over-ssh で ff 同期 (`e2a328591..341a3e925`、push なし、タグ転送なし)。`workspace_sync.txt`。

## 2. コンフリクト解決 (4 ブロック全て UNION)

| ファイル | ブロック | ours (LOCAL-ONLY) | theirs (#31313) | 解決 |
|---|---|---|---|---|
| `common.hpp` | 1 (extern 群) | 5 LOCAL-ONLY extern (fa_dpas_sg8 / dpas_gemm / xmx_sg8 / xmx_sg8_grf / fa_sg8_probe) | indexer entry extern + enum + TYPES_DEFAULT + 2 extern | 両方保持 (結果 169-173 + 174-182 併存) |
| `ggml-sycl.cpp` | 3 (定義 / env 読取 / INFO ダンプ) | LOCAL-ONLY 5 グローバル群 | indexer 3 グローバル / `GGML_SYCL_LIGHTNING_INDEXER*` env 読取 / INFO 3 行 | 全て両方保持 |

- result-001 §2 の「削除側優先」は削除を伴う op ケース追加への指示で、この pick では削除軸が一切関与しない (追加同士の隣接) ため UNON のみ。F-08 の「stage2 tip 形状で再測定」もドライランで一致 (コンフリクト生 57 行、両側同一)。
- `fused-gemm.{cpp,hpp}` は auto-merge で丸ごと着地 = design-memo ④ の予測どおり (combo 機構は新 `xmx.hpp` へ移設: `XMX_N_COMBOS` / `xmx_visit_combo` / `xmx_pick_combo` / `xmx_built` がシンボルに存在、`FG_AOT_SG` = `XMX_AOT_SG` エイリアス維持)。レビュー ④-1 の罠 (フォーク基底ではなく stage2 tip 形状で予測) をドライランで確認。
- **適用 diff sha256 `2ae98e1b…c033` = ドライラン予測とバイト一致**。numstat も上流 `d6affb538` と 1 行単位で一致 (8 files +864/−361)。テストファイルは今回の pick では変更される (indexer pad/BF16-nmse テスト拡張) が、削除型トークンの追加は 0。

## 3. 受け入れ基準 (plan L234) の測定

| # | 基準 | 結果 |
|---|---|---|
| ① | cherry-pick `-x`、common.hpp union (LOCAL-ONLY 5 extern 保持)、fused-gemm.* は design-memo ④ 準拠 | ✅ `postpick_checks.txt` §1 (5 extern 169-173 + 上流ブロック 174-182 併存)、§6 (combo 移設確認)。`-x` トレーラー = `cherry_pick_commit_msg.txt` |
| ② | ビルド exit 0 + bin 同一性 | ✅ `p005s3` exit 0 / error 0 (249s)。`bin_identity.txt`: build 12980 commit 341a3e925。**stage3 引き渡し値: libllama.so `520106fb49155346771b640a4dee75e3a0f17c991f139d372051c31dc1dfff30` / libggml-sycl.so `910a43174dc43cf033f386b51a7e3da74291a8fed042276dca5434d26dbf276e` / llama-server `218cd5b2e4406199eb233b97eff14de2bf50ebb5d3e38e22af664cc00a151f44`** |
| ③ | opt-in デフォルト OFF 不変 (機械検証) | ✅ `opt_in_invariance.txt`: entry env 既定 0 (ggml-sycl.cpp:473) / TYPES 既定 7 / SHAPES 既定 0xff、入口ゲート単一 (`lightning-indexer.cpp:559`)、XMX/fast 呼び出しは全てゲート内 (563-577)、フォールバック (唯一の非ゲート接触部) はチャンク化のみで launch 同一 (算証つき)、本番 env 8 変数に indexer なし、INFO ダンプ 3 行は S5-10 で読む。runtime 版は S5-10 A4↔A1 (F-01 準拠: 本番 `-ctk q8_0` では indexer XMX は原理的に発火しない) |
| ④ | xmx.hpp→xmx-compat.hpp / layout.hpp include 連鎖生存 | ✅ `postpick_checks.txt` §5: xmx.hpp:4→xmx-compat.hpp、fused-gemm.hpp:5→layout.hpp、xmx.hpp  includer 3 (fused-gemm.cpp:4 / fused-gemm.hpp:6 / lightning-indexer.cpp:3)。xmx.hpp は上流バイト同一 (`3914bab2…604a`) |
| ⑤ | D9 grep: `_ESIMD_NW` 0 / xe2 split TU 不在 / W8 0 | ✅ ツリー全体 0 / 不在 / 0 (`postpick_checks.txt` §7、nm_stage3.txt 末尾でも再確認)。stage3 の include 追加でも D9 の 1-TU 2 幅構造は不変 |

## 4. レビュー §S5-07 ④ 持ち越し 6 項目の遵守

1. **競合予測を stage2-tip 形状で**: ドライラン worktree を stage2 tip で実施、Arc 実測と一致 (§2)。
2. **削除軸 5 grep 不変 + 1 行進行度**:  revival grep 全 0 (`postpick_checks.txt` §2)。`fg_visit_type` ステージ 2→3 で case 数 18 同・**body 完全同一**、`xmx_gather_type_enabled` のビット定義/inline fn は不変 (コメント 1 行が "see fused-gemm.cpp"→"see xmx.hpp") → **進行なしかつ 1 行の根拠つき** (§3)。
3. **D9 機械チェック**: §3⑤。
4. **nm 継続カウンタ**: `mul_mat_vec_q_xmx` 6 / sg8 launcher 0 / fattn sg8 48 / grouped_gemm **6127 = stage2 同一** / compile_commands XMX-TU **65 = stage2 同一** (xmx.hpp はヘッダのみ追加で TU 増なし = 予測どおり、triage 不要) / reorder_q 982 継続。#31313 の存在感 (fast/vec シンボル 0→3) も記録 (`nm_stage3.txt`)。
5. **ステージ 2 bin 引き渡し不変**: `assets-after.txt` で p005s2 libllama.so = `7d2b269f…4aef` (p005base `2e06be6a…daa13` / p005s1 `398088a0…cb037` も不変)。
6. **タグ/ノイズ**: fetch は `--no-tags` で Arc タグ 8843 前後不変 (S5-06 の便乗タグ再発なし)。ワークスペース側タグ `b13093` は既存ノイズとして untouched (CR-06-04)。

## 5. 逸脱・イベント・教訓

- **逸脱なし** (解決方針・成果形状とも plan/design-memo 予測どおり。適用 sha がドライラン予測と一致 = 逸脱の機械的否定)。
- イベント 2 件 (いずれもスクリプト級、成果物への影響なし): ①A2 のチェック群で bash 引用符バグ → コミット生成後に発覚、A4 として回収実行。②`xargs say` no-op。詳細と教訓 (実行前に全スクリプト `bash -n`) は `recovery_log.txt`。以後のステップの全スクリプトに `bash -n` ゲート適用済み。
- 警告混合: 総数 15770→15764、esimd.hpp 710→714 は xmx.hpp の include 連鎖参加による deprecated 警告の再帰属 (xmx.hpp 0 / lightning-indexer.cpp 0 / fused-gemm.cpp 0 / layout.hpp 0)。error 0。`warning_mix.txt`。

## 6. 後工程への引き渡し

- **S5-10**: 窓対比に使う stage3 bin は §2② の sha。A4 (p005s3 / env 未設定) の INFO ダンプ 3 行 (既定 0/7/255) をログで確認する (`opt_in_invariance.txt` §6)。
- **S5-11**: D7 環境のエスカレータ有効化検証は S5-11 スコープ (本ステップは構造検証のみ実施)。
- アセット: `p005s3` ビルド一式は Arc `…/.packet002/repo/p005s3`。エビデンス原本 (ビルドログ含む) は Arc `…/.packet002/s508/`。

## 7. 証跡 index

`EVIDENCE_SHA256.txt` が本 directory 全ファイルの sha256 を列挙。主要ファイル:
`cherry_pick_attempt.txt` / `conflict_raw.txt` / `conflict_status.txt` (Phase A) →
`cherry_pick_apply.txt` / `cherry_pick_commit_msg.txt` / `cherry_pick_apply_numstat.txt` / `applied_*.diff` (Phase A2/A4) →
`postpick_checks.txt` (チェック総当たり) / `opt_in_invariance.txt` (A3) →
`graft_check.txt` / `fetch.txt` / `warning_mix.txt` / `build_log_shas.txt` / `bin_identity.txt` / `nm_stage3.txt` / `assets-after.txt` (Phase B) →
`dryrun_crosscheck.txt` / `workspace_sync.txt` / `recovery_log.txt` / `phase_console_logs.md` + 実行スクリプト 5 本。
