# S-03 コードレビュー: `714a139ec..top-k-mask`（#33697 cherry-pick）

- 実施: 2026-12-15 / S-03（`.workflow_doc/10_plan.md` §Task Breakdown）
- 実行: CodeReview Agent（CodeReview2 `ses_d86d499a0ffe7NpOnvCg4InRuY`。
  1 回目 CodeReview1 は `ECONNREFUSED` で応答なし、同一宛先・同一参照の再起動）
- レビュー対象: diff `714a139ec..top-k-mask`（`9b26302a8570023403c1d3b02c1ae82ff4026c6f`、
  `(cherry picked from commit fd214da4eeec199b9455377676d2c378d71235d9)` トレラ確認済み）
- 姿勢: レビューのみ。ブランチ・ビルド・Arc 機・GPU には一切触れていない
  （全検査は workspace リポジトリの読み取りのみで実施。再現コマンドを各証拠に付す）

## 判定: **PASS**

受理条件 4 項目（①削除済み op の復活なし ②include 除去がマップどおり
③TOP_K_MASK 経路以外に挙動変更なし ④両型 instantiate 生存）すべて合格。
fail 相当の所見なし。branch の追加行は upstream `fd214da4e` の追加行と
バイト単位で一致し、配置だけ削除済み近傍の除去という差分はゼロ（下記 F-00）。

---

## 受理条件ごとの評価（10_plan.md S-03 行の ①〜④）

### ① 削除済み op の復活なし — **PASS**

- diff 全体（3 ファイル・+201/−0）の追加行から削除 op 名・削除 include を
  検索して該当ゼロ:

  ```
  $ git diff 714a139ec..top-k-mask | grep -E '^\+' | grep -E \
      'TIMESTEP_EMBEDDING|RWKV_WKV|GATED_LINEAR_ATTN|POOL_2D|POOL_1D|CROSS_ENTROPY|pool\.hpp|cross_entropy_loss\.hpp|xmx-compat'
  （該当なし / grep exit 1）
  ```

- `ggml-sycl.cpp` 全体で削除 op の `case` ラベル実数をベースラインとブランチで比較、
  とも **0**（=削除状態が不変。upstream が文脈として再追加しようとした
  `TIMESTEP_EMBEDDING` ほか 5 op も復活 0）:

  ```
  $ for ref in 714a139ec top-k-mask; do git show $ref:ggml/src/ggml-sycl/ggml-sycl.cpp \
      | grep -cE 'case GGML_OP_(TIMESTEP_EMBEDDING|RWKV_WKV6|RWKV_WKV7|GATED_LINEAR_ATTN|POOL_2D|POOL_1D|CROSS_ENTROPY_LOSS):'; done
  0
  0
  ```

- 前提シートの削除 wins 規則（`campaign/premise-sheet.md` §ブランチ構成
  「削除済み領域と競合したら原則として削除側を勝たせる」）に適合。
  10_plan.md §Constraints「削除済み領域を復活しない」も充足。

### ② include 除去がマップどおり — **PASS**

- upstream `fd214da4e` は include を `pool.hpp`→`xmx-compat.hpp`→`cross_entropy_loss.hpp`
  のうしろ（上流 94 行付近）に追加するが、これら 3 つは自ツリーに実ファイルすら無い
  （`git ls-tree top-k-mask -- ggml/src/ggml-sycl/ | grep -E 'pool|cross_entropy|xmx'` → ゼロ件）。
  ブランチは追加行 `#include "ggml-sycl/top-k-mask.hpp"` だけを生存 include
  `gated_delta_net.hpp` の隣（`ggml-sycl.cpp` 90 行）へ移設しており、result-001 §2 #33697 表の
  「追加行だけ生存 op の隣に移設する」と packet-001 §4 の実測解決（`pool.hpp` /
  `cross_entropy_loss.hpp` の include を落とす）と一致。
- include 追加はこの 1 行のみ。`pool.hpp` / `xmx-compat.hpp` / `cross_entropy_loss.hpp` の
  どの include も復活していない（①の grep と同検査で保証）。
- 新設 2 ファイルが引く `common.hpp` は既存生存ファイル（`scope_op_debug_print` は
  branch の `common.hpp` に定義あり、grep 7 hit）。

### ③ TOP_K_MASK 経路以外に挙動変更なし — **PASS**

- **差分は純粋な追加のみ**（`git diff --stat 714a139ec..top-k-mask` =
  `201 insertions(+)`、削除 0 行）。既存行が 1 行も変更・削除されていないため、
  追加された 3 hunk（+1 include / +3 case / +2 return）以外の経路の挙動は
  ソースレベルで変化しようがない。
- 触れたファイルは 3 つだけ（`git diff --name-only 714a139ec..top-k-mask` =
  `ggml-sycl.cpp` / `top-k-mask.cpp` / `top-k-mask.hpp`）。upstream 本家 #33697 の
  変更ファイルセット（`git show --stat fd214da4e`）と同一で、CMakeLists を含め余剰なし。
- `ggml-sycl.cpp` の追加 6 行は upstream の追加 6 行と**バイト単位一致**
  （両 diff の `^+` 行をソートして `diff` → 差分ゼロ。配置文脈だけが削除済み
  hunk の除去由来）。すなわち挙動差分のうち自前解釈が入った箇所はゼロで、
  10_plan.md D2（競合マップの機械的方針どおり・逸脱なし）に適合。
- 新しい case の受け皿確認:
  - `ggml_sycl_compute_forward` の switch 内で `GGML_OP_TOP_K` の直後・
    生存 `GGML_OP_GATED_DELTA_NET` の前に配置（upstream と同じ相対位置）。
    他の case の break/flow に影響なし。
  - `do_ggml_backend_sycl_device_supports_op`（7400 行、引数 `const ggml_tensor * op`）
    内で `GGML_OP_TOP_K` ブロック直後・`GGML_OP_ACC` の前。追加行の `op` は
    関数パラメータとしてスコープ内（隣接 case も `op->` を使用）。`return` で終わり
    fallthrough なし。
- 新 TU `top-k-mask.cpp` は自己完結: 関数はすべて `static` / `constexpr`、
  グローバル状態の定義・変更なし（`ggml_sycl_set_device` / `ctx.stream` は
  既存 op と同じ定型呼び出し）。ビルド設定の変更も不要で、
  `ggml/src/ggml-sycl/CMakeLists.txt:27` の `file(GLOB "*.cpp")` が拾う（branch で実ファイル確認）。
- D1（両腕 = 同一ツリー ± 単一 cherry-pick）: ベースライン `714a139ec` から
  この 1 コミットのみ（`git log --oneline -2 top-k-mask` で確認）。混入変更なし。

### ④ 両型 instantiate 生存 — **PASS**

- ソースレベル: `ggml_sycl_op_top_k_mask` が `dst->type` で
  `GGML_TYPE_F16 → top_k_mask_sycl<sycl::half>` / `GGML_TYPE_F32 → top_k_mask_sycl<float>`
  の両分岐を同一 TU 内で参照（`top-k-mask.cpp` 末尾 switch）。
  supports_op の許可型（F16/F32）と dispatch の型分岐が一対一で対応し、
  `GGML_ABORT("unsupported type")` は supports ゲート通過 op では到達不能。
- ビルド証跡（S-02 `S-02-build-evidence.md` §2、Arc 機 `nm` 実測）と整合:
  baseline `libggml-sycl.so` は top_k_mask シンボル 0 件（`nm-grep-exit=1`）、
  after は op シンボル `T ggml_sycl_op_top_k_mask(ggml_backend_sycl_context&, ggml_tensor*)`
  + `top_k_mask_sycl<float>` 15 行 + `top_k_mask_sycl<half>` 15 行（計 31、`nm-grep-exit=0`）。
  result-001 §4 の packet-001 単体ビルド（f32/f16 2 instantiate）と同型。
  ※本レビューはビルド禁止のため nm を再実行せず、S-02 の一次ログを証跡として採用。

---

## 所見

すべて情報共有レベル。却下・修正要求はゼロ。

### F-00（Informational・設計準拠の確認）追加行は upstream と完全一致、差分は配置のみ

- **Description**: cherry-pick の解決は「upstream 追加行を一字一句そのまま、
  削除済み近傍の文脈だけを落とす」形で完結。include の挿入位置
  （`gated_delta_net.hpp` の隣）と case の隣接先（`GATED_DELTA_NET` / `ACC`）が
  upstream と異なるが、これは競合マップの機械的方針そのもの。
- **Evidence**: `git show fd214da4e -- ggml/src/ggml-sycl/ggml-sycl.cpp` と
  `git diff 714a139ec..top-k-mask -- ggml/src/ggml-sycl/ggml-sycl.cpp` の
  追加行をソート比較して差分ゼロ。`git diff fd214da4e:top-k-mask.{cpp,hpp}
  top-k-mask:...`（同パス比較）も両ファイル差分ゼロ（バイト同一）。
- **Impact**: 挙動の帰属が 100% upstream #33697 に置かれる。D1 の 1 変数比較が
  実測窓（S-05）で有効であることの担保。

### F-01（Low・上流踏襲の注記。修正不要）supports_op の許可条件は型のみ

- **Description**: `case GGML_OP_TOP_K_MASK: return op->type == GGML_TYPE_F16 ||
  op->type == GGML_TYPE_F32;` は src の連続性・shape を検証しない。
  隣接する `TOP_K` 側が `src0` の連続性まで見ているのと比べると緩い。
- **Evidence**: upstream `fd214da4e` の追加行とバイト一致（③の検査）。
  カーネル側は nb を除算で使い、`GGML_ASSERT(dst->nb[0] == sizeof(T) &&
  mask->nb[0] == sizeof(T))` と nb[1] のみ assert（`top-k-mask.cpp` host 側）。
- **Impact**: 逸脱ではなく上流仕様。QSA 呼び出し側（`llama-graph.cpp` の
  TOP_K_MASK 生成形状）が F16/F32 かつ現に CPU フォールバックで実行できていた
  形状なので、実測ゲート（greedy + needle 3 腕一致）が事実上の保証になる。
  S-07 の交絡検討時は「型のみゲート」であることを前提事実として参照すること。
  本ステップでの変更は推奨しない（upstream 同一性がゲートの根拠になるため）。

### F-02（Informational・受け渡し）S-02 受理条件の「push 済み」は origin 除き達成

- **Description**: S-03 の判定対象（diff の中身）には無関係だが、レビューが
  参照した ref の所在を記録する。正典リポジトリ（workspace）と Arc
  `.packet002/repo` に `9b26302a8` の branch ref を確認済み（workspace は
  `git branch -a` で実測）。GitHub origin への push は S-02 申告どおり認証なく
  未実施（owner 手順。`campaign-2026-12` の未 push 3 コミットと一括が自然）。
- **Evidence**: 本レビュー冒頭の `git log --oneline -3 top-k-mask`、
  S-02 証跡 §1「push 状況」。
- **Impact**: G-A/S-05 の実測は Arc 機在手の ref で進み、push は G-B 前後の
  owner 判断に併走させればよい。ブランチ自体の評価には影響なし。

### F-03（Informational・制約順守）レビュー工程の非触証

- 全検査は `git show / diff / ls-tree / grep` の読み取りのみ。
  ワークツリーは `campaign-2026-12 @ 714a139ec` に据え置き（`git worktree list`
  で HEAD 実測）、S-02 の scratch worktree は already removed（worktree list に
  main のみ）。ブランチ sha はレビュー前後で `9b26302a8` 不変。

---

## 論点 D・E との整合（result-001 §3、dispatch 参照指定）

- **論点 D**（削除 IQ 系の欠落が本番形状を傷めない筋）と同じ構造:
  TOP_K_MASK 腕でも削除側を維持したまま追加行だけを生存 op の隣へ移設する解で
  完結し、削除 op の復活要求は一度も発生しなかった（①）。
  result-001 §6 の停止条件判定「削除済み領域の復活が必要=いいえ」と一致。
- **論点 E**（`ggml-sycl.cpp` は統合ホットスポット）: 本腕は同ファイルへ
  +6 行のみ。後続 XMX 腕（32728/32730/31313）を同じファイルに重ねる際、
  今回の like-for-like 追加が 1 hunk として残る形になっており、
  適用順の固定（32728→32730→33697→…）時の再現性には影響しない。
  本レビューの合意として「本ブランチの `ggml-sycl.cpp` は TOP_K_MASK 語のみ」と
  記録する。

## リスクへの影響（10_plan.md §Risks）

- R1〜R5 のいずれも本 diff は悪化させない（ソース追加が 1 演算子の dispatch と
  カーネルのみで、タイミング・容量パスの既存コードに触れていない）。
- R3（JIT/AOT）: 本レビューはビルドモードに依存しない（ソースレビュー）。
  S-02 証跡 §0 の JIT 既定注記と、S-01 回収時に AOT なら両腕再 configure の
  受け渡し条件是そのまま有効。

## S-05 / S-06 への受け渡し

- **S-05 はこの diff を after 腕としてそのまま実測してよい**（pass）。
  正確性ゲート（greedy token 一致 + needle 3 腕一致）が、①〜④ のソースレベル
  保証に対する最終の実機検証になる。選択が変わる腕が出たら packet-002 停止条件
  「正確性がずれる」で停止し、本レビュー F-01 の「型のみゲート」を証拠添付として参照。
- フォールバック消滅の機序（`GGML_OP_TOP_K_MASK` が supports_op で true を返し
  `ggml_sycl_compute_forward` の新 case に落ちる）は ③ の 2 hunk がそのまま機序。
  before（`714a139ec` では同 op が SYCL 未対応 → CPU フォールバック）との対比は
  baseline 0 シンボル / after 31 シンボル（S-02 §2）と整合。

## 再現コマンド（レビュー検査一覧）

```sh
git diff --stat 714a139ec..top-k-mask                      # 3 files, +201/−0
git diff 714a139ec..top-k-mask                              # 全文（追加のみ）
git show fd214da4e -- ggml/src/ggml-sycl/ggml-sycl.cpp      # upstream 原 hunk
# 追加行の一致（差分ゼロ）:
diff <(git diff 714a139ec..top-k-mask -- ggml/src/ggml-sycl/ggml-sycl.cpp | grep -E '^\+[^+]' | sort) \
     <(git show fd214da4e -- ggml/src/ggml-sycl/ggml-sycl.cpp | grep -E '^\+[^+]' | sort)
# 新設ファイルのバイト同一:
git diff fd214da4e:ggml/src/ggml-sycl/top-k-mask.cpp top-k-mask:ggml/src/ggml-sycl/top-k-mask.cpp
git diff fd214da4e:ggml/src/ggml-sycl/top-k-mask.hpp top-k-mask:ggml/src/ggml-sycl/top-k-mask.hpp
# 復活なし・削除状態不変:
git diff 714a139ec..top-k-mask | grep -E '^\+' | grep -E 'TIMESTEP_EMBEDDING|RWKV_WKV|GATED_LINEAR_ATTN|POOL_2D|POOL_1D|CROSS_ENTROPY|pool\.hpp|cross_entropy_loss\.hpp|xmx-compat'; echo exit=$?
# TOP_K_MASK 参照数 0→2（dispatch+supports）:
for ref in 714a139ec top-k-mask; do git show $ref:ggml/src/ggml-sycl/ggml-sycl.cpp | grep -c TOP_K_MASK; done
```
