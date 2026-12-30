# パケット001 結果: forward-sync 競合マップと試行ビルド

- 実行: 2026-12-15 / 前提シート v1（版一致を確認。gate 1 通過）
- 対象ツリー: `campaign-2026-12` @ `8099914ec`
- フォーク基点: `e89795bf7` = **b12887**（`merge-base HEAD upstream/master` で実測。
  前提シートの「本番 b12887 系」と一致）
- 方法: upstream `ggml-org/llama.cpp` を浅く fetch し、各 PR の**マージ済みコミット**を
  分離 scratch worktree へ `git cherry-pick -x --no-commit` して競合を実測。
  #33697 は Arc 機で実際にビルドまで通した（§4）。
  本体ツリー・`solid-backends`・`main`・本番サービス・**owner と共有の
  `/mnt/nvme/XeLlama.cpp` 作業ツリー**には一切触れていない
  （workspace 側は `git status` clean、host 側は読み取りのみ・ネスト clone で構築）。
  merge はしていない（packet 指示どおり）。

---

## 1. 取り込み単位と依存（実測）

premise の tags 主張はすべて検証して正しい。

| 単位 | PR | マージ済みコミット | 初収録 tag | premise の主張 | 依存 |
|---|---|---|---|---|---|
| fused TOP_K_MASK | #33697 | `fd214da4e` | **b13051** | b13051 ✓ | なし |
| XMX 互換層 | #32728 | `e07f2c6cb` | b13039 | （31313 の前提）✓ | — |
| XMX 型サポート完成 | #32730 | `6e782a1e6` | b13093 | （31313 の前提）✓ | 32728 の後 |
| lightning indexer VEC+XMX | #31313 | `d6affb538` | b13250 | opt-in ✓ | **32728 + 32730 が必須** |
| ESIMD grouped GEMM 分割 | #34190 | `399702005` | **b13257** | b13257 ✓ | 32730 の後 |

- 31313 の `xmx.hpp` は `#include "xmx-compat.hpp"`（=32728 の新設ファイル）、
  `fused-gemm.hpp` は `#include "layout.hpp"`（=32730 の新設ファイル）を持つ。
  → **premise の「XMX 互換層 #32728/#32730 に依存」は事実**。31313 は単独では入らない。
- 統合する際の適用順: **32728 → 32730 → 33697（独立）→ 31313 → 34190**。
- 31313 が新設する env ゲートを実 upstream で確認:
  `GGML_SYCL_LIGHTNING_INDEXER`、`..._XMX_TYPES`（F32=1/F16=2/BF16=4, 既定 7=全部）、
  `..._XMX_SHAPES`。→ 精度系の腕を切れるので gate 2 の検証は可能。
- TOP_K_MASK は **演算子そのものは既に自ブランチにある**（`ggml.h:417` / `ggml.c` / CPU 実装、
  約 b12634 導入で b12887 より前）。足りないのは **SYCL カーネルだけ**。
  現状 SYCL 側は `TOP_K_MASK` を 0 参照 → **毎回の使用で CPU へフォールバック**している。
  呼び出し側は `src/llama-graph.cpp`・`qwen35.cpp`・`qwen4exp.cpp`（=QSA 経路）。

---

## 2. 競合マップ（cherry-pick 実測 / 全 14 ファイル×PR・28 hunk）

`削除側優先` = premise の「削除済み領域と競合したら原則として削除側を勝たせる」が
そのまま適用できるもの。`生存コード` = 判断が必要（削除では解けない）。

### #32728 XMX 互換層（b13039）

| ファイル | hunk | 種類 | 解決方針 | cherry-pick 可否 |
|---|---|---|---|---|
| `ggml/src/ggml-sycl/esimd.hpp` | 5 | **生存コード（最重要）** | 下記「論点 A」 | 不可（熟練者の手で） |
| `ggml/src/ggml-sycl/ggml-sycl.cpp` | 1 | 削除側優先 | 削除済み op の隣に足される追加行だけ残す | 可（機械的） |
| `xmx-compat.hpp`（新設） | — | 競合なし | そのまま入る | 可 |
| `common.hpp` / `fused-gemm.{cpp,hpp}` / `fused-gemm-esimd.cpp` / 両 `CMakeLists.txt` / `docs/backend/SYCL.md` | — | 競合なし | そのまま入る | 可 |

### #32730 XMX 型サポート完成（b13093）

| ファイル | hunk | 種類 | 解決方針 | cherry-pick 可否 |
|---|---|---|---|---|
| `convert.cpp` | 1 | **削除側優先** | upstream が追加する IQ1_S/IQ1_M/IQ2_*/IQ3_XXS の dequant 行は捨ててよい（自ブランチで削除済み） | 可（機械的） |
| `mmvq.cpp` | 1 | **削除側優先** | 同上（IQ 系の mul_mat_vec 分岐） | 可（機械的） |
| `tests/test-backend-ops.cpp` | 2 | 削除側優先 | テスト。削除型のケースを落とす | 可 |
| `fused-gemm-esimd.cpp` | 3 | 生存コード | 32728 適用後に見え方が変わる。下記 論点 C と同源 | 要確認 |
| `ggml-sycl.cpp` | 1 | 削除側優先 | — | 可 |
| `layout.hpp`（新設）ほか 10 ファイル | — | 競合なし | そのまま入る | 可 |

### #33697 fused TOP_K_MASK（b13051）

| ファイル | hunk | 種類 | 解決方針 | cherry-pick 可否 |
|---|---|---|---|---|
| `top-k-mask.cpp` / `top-k-mask.hpp`（新設） | — | 競合なし | そのまま入る | 可 |
| `ggml-sycl.cpp` | 3 | **削除側優先（機械的）** | 3 hunk すべて ours 側が空行。upstream は `TIMESTEP_EMBEDDING` / `RWKV_WKV6` / `RWKV_WKV7` / `GATED_LINEAR_ATTN` / `POOL_2D` / `CROSS_ENTROPY_LOSS` の隣に case を足すが、**これらは solid-backends が削除済み**（各 2→0 参照を実測）。追加行だけ生存 op の隣に移設する | 可 |

### #31313 lightning indexer VEC+XMX（b13250）

| ファイル | hunk | 種類 | 解決方針 | cherry-pick 可否 |
|---|---|---|---|---|
| `xmx.hpp`（新設） | — | 競合なし | 32728 適用後に入ります | 可 |
| `lightning-indexer.cpp` / `tests/test-backend-ops.cpp` | — | 競合なし | そのまま入る | 可 |
| `common.hpp` | 1 | 生存コード（軽） | ours 側は `g_ggml_sycl_fa_dpas_sg8` / `dpas_gemm` / `xmx_sg8` / `xmx_sg8_grf` / `fa_sg8_probe` の extern。**5 つとも LOCAL-ONLY**（b12887=0, upstream=0 を実測）。upstream 追加行との**和集合で解ける** | 可 |
| `fused-gemm.cpp` / `fused-gemm.hpp` | 3 / 2 | **生存コード** | 下記「論点 B」 | 不可（要解析） |
| `ggml-sycl.cpp` | 3 | 削除側優先 | — | 可 |
| `docs/backend/SYCL.md` | 1 | 軽微 | 文書 | 可 |

### #34190 ESIMD grouped GEMM per-dpas-width 分割（b13257）

| ファイル | hunk | 種類 | 解決方針 | cherry-pick 可否 |
|---|---|---|---|---|
| `fused-gemm-esimd-xe2.cpp`（新設） | — | 競合なし | そのまま入る | 可 |
| `fused-gemm-esimd.cpp` | 1 | **生存コード** | 下記「論点 C」 | 不可（設計判断） |

---

## 3. 論点（このパケットで判明した本質）

### 論点 A — `xmx_load_t` の抽象が上下で競合（#32728 / 5 hunk）
同一関数シグネチャを**両者が別方向にリファクタ**している:
- 自ブランチ: `template <int W, bool SR, int NT = XMX_ROWS>` に変更（`XMX_ROWS` 直書き → `NT` 化。
  目的はコメント上「Xe1 の sg8 families で NT=8」。`+136/−94` を `esimd.hpp` で実測）
- upstream: `template <typename HW, int W, bool SR>` に変更（ターゲット arch を第1引数化。
  `xmx::load_2d<HW,...>` 経由。`NT` は逆に `XMX_ROWS` 固定へ）

**重要**: upstream の `xmx-compat.hpp` は
`xe2 = arch<16,true>`（Xe2/Xe3/Xe-HPC）**と `xehpg = arch<8,false>`（Xe-HPG: Arc A-series, ARL-H）**
を両方定義している。dpas 幅と 2D block message の有無を arch で表現する層で、
**自ブランチが sg8 用独自実装で再現したかった意図と同じ**。
本番は B60（Xe2, 16 幅）+ **A770（Xe-HPG, 8 幅）** の混成なので、
この互換層は A770 律速の実情に直接かかる。自ブランチの sg8 ハックを互換層へ寄せられるなら
`GGML_SYCL_XMX_SG8` / `_SG8_GRF` 系は上書き削除の候補。ただし
**A770 の 8 幅・2D block 無しパスの正しさを別途確認できる腕が必須**。
→ 削除側優先では解けない。判断は Jolly + owner。

### 論点 B — combo 走査が `xmx.hpp` に移る（#31313 / `fused-gemm.*` 5 hunk）
自ブランチは `fg_built()` / `GGML_SYCL_XMX_AOT_SG` / `FG_N_COMBOS=8` で
combo をビルド時に絞り込んでいる（spir64_gen AOT で ocloc が無い sub-group の kernel を弾く運用）。
upstream はこの machinery を `xmx.hpp` の動的な型・shape レジストリへ置き換える方向。
**AOT SG 固定の運用が upstream 側にあるか未確認**。無ければ移植が必要で、
置換すると A770/B60 でビルドされる combo 集合が変わりうる（=速度にも精度にも効く）。

### 論点 C — `GROUPED_GEMM_ESIMD_INSTANCE` マクロ（#34190 / 1 hunk）
- 自ブランチ・b12887（同一）: half/bfloat16 × NW=**16 と 8** の 4 実体化を 1 TU で展開
- upstream: `GGML_SYCL_GROUPED_GEMM_ESIMD_NW`（**arch 毎に 1 TU 1 幅**、新設の
  `fused-gemm-esimd-xe2.cpp` へ分割）
`..._ESIMD_NW` は自ブランチに**定義が無い upstream 専用**。つまり #34190 の狙い
（dpas 幅ごとに device image を分ける）は、自ブランチが 1 TU で 16 と 8 を両方立てている
部分にそのまま衝突する。自ブランチの NW=8 実体化は Xe-HPG(A770) 用そのものなので、
**単純に upstream 側へ揃えると A770 の grouped GEMM が消えうる**。要設計判断。

### 論点 D — 32730 の価値は半分くらい消える（が本番形状には残る）
premise の見出し「Complete type support」の中心である IQ 系は
`solid-backends` で削除済み。32730 が触る 26 型のうち **14 型が自ブランチに存在しない**
（IQ1_M/IQ1_S/IQ2_S/IQ2_XS/IQ2_XXS/IQ3_XXS/MXFP4/NVFP4/Q1_0/Q2_0/Q2_K/Q4_1/Q5_0/Q5_1）。
生存 12 型: **F16 / BF16 / F32 / Q4_0 / Q8_0 / Q4_K / Q5_K / Q6_K / Q3_K / IQ4_NL / IQ4_XS / IQ3_S**。
本番モデル（Q4_K_M）と KV（q8_0/q4_0）は**すべて生存側の型でカバー**されるので、
本番形状に対する便益は残る。削除側優先の方針と矛盾しない。

### 論点 E — `ggml-sycl.cpp` が全 PR の統合ホットスポット
5 PR のうち 4 PR（34190 を除く全て）が `ggml-sycl.cpp` と競合する（計 8 hunk）。
競合自体は軽いが、**同じ 1 ファイルを 4 回触る**ので、個別 cherry-pick を
足す順に変えないと再現しない。統合は専用ブランチで 1 系列に決めること。

---

## 4. ビルド結果（Arc 機で実測）

実行ホスト: `192.168.0.31`（`ryzen-5600`）。oneAPI **2026.2**（`icpx 2026.2.0.20261001`）。
GPU は **A770（`06:00.0 DG2`）+ B60（`10:00.0 Battlemage G21`）の両方を実認**、
`/dev/dri/renderD128`・`renderD129`。`icx`/`icpx` は `/opt/intel/oneapi/2026.2/bin` 配下
（`setvars.sh` を `sh` で source すると PATH に入らないので直接 PATH 指定）。
作業は `/mnt/nvme/XeLlama.cpp/.packet001/repo` の**ネストした自前 clone**（hardlink で 634 MB）。
`/mnt/nvme/XeLlama.cpp` は owner と共有の作業ツリー（`.git/FETCH_HEAD` が `kent` 所有）なので、
**そこで git を動かさず**、読み取りだけして自前 clone で組んだ。

### #33697 fused TOP_K_MASK → **ビルド成功**
`ggml-sycl.cpp` の 3 hunk を競合マップどおりに解いて（`TOP_K_MASK` の追加行だけ残し、
削除済み op の case と `pool.hpp` / `cross_entropy_loss.hpp` の include を落とす）ビルド。

- `cmake -B b33697 -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx`
  （JIT、`GGML_SYCL_DEVICE_ARCH` 未指定）→ configure 成功
- `cmake --build b33697 --target ggml-sycl -j 8` → **`[100%] Built target ggml-sycl`、error 0 件**
- `top-k-mask.cpp.o` は実際にコンパイルされている
- **シンボルがライブラリで生存を確認**:
  `nm` に `T ggml_sycl_op_top_k_mask(ggml_backend_sycl_context&, ggml_tensor*)`、
  カーネルは `top_k_mask_sycl<float>` と `top_k_mask_sycl<half>` の 2  Instantiate
- 警告 **0 件（`top-k-mask.*` 由来はゼロ）**。ビルド全体の警告 15,819 件は
  すべて `fattn-tile.hpp`(7,821) / `fattn-vec.hpp`(2,396) / `fattn-dpas.cpp`(903) /
  `esimd.hpp`(730) など**既存の SYCL 非推奨ノイズ**で本パケットの追加とは無関係
- コスト: build ディレクトリ **133 MB**、`-j 8` で約 6 分

→ **競合マップの「#33697 は機械的に解けて cherry-pick 可」は実測で正しかった**。
   この 1 腕は owner の merge 判断だけ残して即実装に進める。

### #32728 の `xmx-compat.hpp` → **単体で通る**（重要な追い風）
自ツリーに対して `#include "xmx-compat.hpp"` だけの TU を
`icpx -fsycl -fsyntax-only` にかけて **exit 0・error なし**。
つまり**上流の XMX 互換層ヘッダ自体は自ツリーと同居できる**。
競合しているのは同居ではなく `esimd.hpp` / `ggml-sycl.cpp` の**張り替え部分**
（論点 A）だけ。→ 論点 A は「入るか」ではなく「sg8 をいつ寄せるか」の問題に縮小した。

### 混成 arch の XMX 喪失 → **実測で確定**（論点 A/C の背景）
`GGML_SYCL_DEVICE_ARCH` を振って configure して出た値を実測:

| `GGML_SYCL_DEVICE_ARCH` | CMake が出す XMX sub-group |
|---|---|
| `dg2`（A770） | **8** |
| `xe2`（B60） | **16** |
| `dg2,xe2`（混成 1 ビルド） | **0 = XMX 経路オフ** |

`ggml/src/ggml-sycl/CMakeLists.txt:292` 前後のロジックどおりで、
**A770 と B60 を 1 つの AOT ビルドに同居させると XMX が丸ごと切れる**。
上流の `xmx-compat.hpp` は arch を型引数にしてこの制約を外す代物なので、
**XMX 3 点セットを入れる動機は「速度」以前に「混成構成で XMX を活かせない」の解消**。
ただし本番が AOT を使っているか JIT かは未確認（`GGML_SYCL_DEVICE_ARCH` 未指定の JIT なら
この制限に当たらない）。**次パケットで本番ビルドが AOT か JIT かを先に確定させること**。

### 未実施
- XMX 3 点（32728/32730/31313）と #34190 の**フルビルドは未実施**。
  これらは論点 A/C の設計判断（A770 の 8 幅を互換層へ寄せるか）が先で、
  仮解決で通しても実在しないツリーを測ることになるためやっていない。
- GPU 実測なし（本パケットは GPU 実測なし、と packet に明記）。


---

## 5. 次パケットの実測条件案

全腕共通（`campaign/run-solid-smoke-v2.sh` の本番形状を踏襲）:
`Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf` + DFlash ownhead drafter、
`-ctk q8_0 -ctv q4_0`、`-sm tensor -ts 6,4`、`-b 4096 -ub 2048`、`-np 1`、
ctx 262144、`--ctx-checkpoints 4 --checkpoint-min-step 8192`、
`--spec-type draft-dflash --spec-draft-n-max 3 --spec-draft-n-ubatch 256`、drafter SYCL0、
env `GGML_SYCL_SPARSE_FA=1 GGML_SYCL_FA_DPAS_SG8=1 GGML_SYCL_SPARSE_FA_PREFILL=32
GGML_SYCL_FA_ONEDNN=0 GGML_SYCL_DPAS_GEMM=0`。
- **needle 異常域を全腕に必ず入れる**（needle が先頭 8,192 内 かつ 総量 約 28,672 超）。
  control として needle-early-short（約4k）と needle-late-long（約34k）も。
- decode の数を語るときは **acceptance と mean len を併記**（無記名の tok/s 比較は無効）。
- GPU 実測は本番と競合するので直列・停止窓にまとめる。

**A. fused TOP_K_MASK（#33697）— 速度の機序は「pp 高速化」ではない**
現状 TOP_K_MASK は SYCL 実装が無く CPU フォールバック（=デバイス同期が 1 回追加）。
だから見るのは peak pp/tg より **増分 prefill での同期回数と総推論時間**。
- 正しさ: baseline と greedy（`-s 1 -temp 0`）で token 一致。needle 3 腕一致。
  TOP_K_MASK は QSA の sampling 経路なので**選択が変わってはならない**。
- 容量: VRAM 傾き KiB/token を ub 毎に（baseline ub2048 42.6 / ub1024 39.7 / ub512 37.4）。
  top-k mask は KV に乗らないので**傾きは不変のはず**。動いたら sel-mask 側の話として切り分け。
- 追加計測: CPU フォールバック op 回数（`GGML_SYCL_DEBUG=1` の graph dump）を before/after。

**B. lightning indexer VEC+XMX（#31313）— 速度より先に正確性**
operand の精度変換で score と top-k が変わりうる。`_XMX_TYPES` は
F32=1 / F16=2 / BF16=4（既定 7=全部）。腕を分ける:
`indexer off` / `on+TYPES=1` / `on+TYPES=2` / `on+TYPES=4` / `on+TYPES=7`。
- 各腕で: needle 3 腕（異常域含む）+ **同一プロンプトの greedy logit/hash を
  indexer off と比較**（`scripts/compare-logprobs.py` が流用可）。
  indexer の top-k 選択行が 1 つでもずれた腕は**速度が良くても却下**。
- 速度: 262k 形状の pp/tg、および session replay の増分 prefill。
- DFlash acceptance（baseline 0.67〜0.89）が動くか。indexer の出力精度が
  下層 attention に効くので acceptance 変化は重要な読み物。

**C. grouped GEMM 分割（#34190）— デバイス別で測る**
per-dpas-width 分割は「8 幅の実体化を Xe-HPG 用に専用にできるか」が要点。
合計値ではなく **B60 と A770 を個別**（`-ts` を片側に振った腕）で tg を見る。
付随して device image 数とビルド時間も記録（分割の代償）。
正しさは needle 3 腕 + greedy hash。

**D-0. 先に潰す前提ドリフト疑い（実測した食い違い）**
`campaign/run-solid-smoke-v2.sh` は `GGML_SYCL_DPAS_GEMM=0` を export する（43 行目）。
ところが premise シートが「2026-12-15 に本番 environ で確認済み」として挙げる env は
`SPARSE_FA=1` / `FA_DPAS_SG8=1` / `SPARSE_FA_PREFILL=32` / `FA_ONEDNN=0` の **4 つだけで、
`GGML_SYCL_DPAS_GEMM` が無い**。この変数の既定値は **1**（`ggml-sycl.cpp:463` で実測）。
しかもこのシンボルは **LOCAL-ONLY（b12887=0・upstream=0）** で、
GEMM 経路の ON/OFF を切り替える効く設定のはず。
→ **smoke の 2026-12-15 通過（acceptance 0.67〜0.89・needle 3 腕 PASS）は
本番と同じ env で測ったものでない可能性がある**（GEMM 経路が 0 の腕）。
次パケットの baseline を決める前に、**本番 environ のこの値を 1 行確認**すること。
premise の env 表記が不完全なだけなら、env リストに 1 行追記が要る（agents は書き換えない）。
この 1 点が未解決だと、forward-sync 前後の比較が env 差と混ざって無効になる。

**D. 横断 — 未説明 約 5.9 KiB/token の帰属**
ub 非依存の残差を forward-sync 前後で測り、sel-mask 分と切り分ける
（premise の既知事実: 名目 26.0 超え 16.6 の内訳 = graph reserve 約 6.5 +
indexer KV 約 4.25 + 未説明 約 5.9）。#31313 は indexer の確保形状を変えうる位置なので、
B の腕と組み合わせると 4.25 と 5.9 の境界が動く可能性がある。

---

## 6. 停止条件の判定

| 停止条件 | 該当 | 根拠 |
|---|---|---|
| 削除済み領域の復活が必要 | **いいえ** | 競合 28 hunk のうち削除済み領域が絡む分は
いずれも「削除を維持したまま追加行だけを移設」で解ける（論点 D）。
XMX の論点 A/C は削除ではなく**生存コード同士の衝突**なのでこの条件の該当外 |
| 前提ドリフトを見つけた | **1 件あり（上記 D-0）** | smoke の `GGML_SYCL_DPAS_GEMM=0` が
premise の本番 env 表記に無く、既定値は 1。証拠は上記。**競合マップの範囲は止めない**
（このドリフトは次パケットの baseline に効く話で、競合判定の結論を変えない）。
baseline 確定前に本番 environ の 1 行確認を要求 |
| （premise 側）前提シートの版が合っている | **はい** | シートは v1 のまま。
実行中に `8ee58a7c6`（sheet を安定パスへ rename）と `8099914ec`（Explore 利用許可・
実行ホストは Arc 機と別・ssh で実機確認）が入ったが、**版は上がっておらず gate は通過**。
Content の追記はいずれも本パケットの進め方と矛盾しない |

**採用ゲート 3 項目の達成本態**

| ゲート | 判定 |
|---|---|
| 競合マップで cherry-pick 可否が判定できる | **達成**（14 ファイル×PR・28 hunk、可否と方針を全行記載） |
| 試行ブランチがビルド成功、または失敗原因が特定できる | **達成**（#33697 でビルド成功を実測。
XMX 3 点は失敗原因＝論点 A/C の設計判断として特定。未着手のフルビルドは残る） |
| 実測条件案が書けている | **達成**（§5。ただし §5 D-0 の env 確認と
「本番が AOT か JIT か」の確定が前提条件として残る） |

### 再現コマンド（次パケット用・Arc 機）

```sh
# 共有作業ツリーでは git を動かさない（owner と共有）。自前 clone で組む
mkdir -p /mnt/nvme/XeLlama.cpp/.packet001 && cd /mnt/nvme/XeLlama.cpp/.packet001
git clone --no-tags -b campaign-2026-12 /mnt/nvme/XeLlama.cpp repo   # hardlink で ~634 MB
cd repo && git fetch --depth=400 https://github.com/ggml-org/llama.cpp master:refs/upstream/master

export PATH=/opt/intel/oneapi/2026.2/bin:$PATH      # setvars.sh は sh だと効かない
export ONEAPI_ROOT=/opt/intel/oneapi
cmake -S . -B b -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON \
      -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx \
      -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF \
      -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=OFF
cmake --build b --target ggml-sycl -j 8             # 約 6 分・133 MB
```
`GGML_SYCL_DEVICE_ARCH` を振ると AOT（spir64_gen）になり、混成指定で XMX が落ちる（§4 の実測表）。


---

## 7. 10行判定

1. 3 単位とも上流に取り込み済み・タグも premise と一致（33697→b13051, 34190→b13257, 31313→b13250）。
2. 競合は局所化できる（14 ファイル×PR / 計 28 hunk）。うち **14 hunk は削除側優先で機械的に解け**、
   残る 14 hunk は XMX / grouped GEMM の生存コードで判断を要する。
3. **TOP_K_MASK（#33697）は単独で即 cherry-pick 可、かつ Arc 機でビルド成功を実測**
   （error 0・新コードの警告 0・`ggml_sycl_op_top_k_mask` がシンボルとして生存、f32/f16 2 Instantiate）。
   現状これは CPU フォールバックで、**増分 prefill の同期を 1 回減らす便益**。
4. ただし TOP_K_MASK の見どころは peak pp/tg ではなく**セッション総時間**。測定条件をそう変える必要がある。
5. **XMX 経路（#32728 → #32730 → #31313）は「削除側を勝たせる」では解けない**。
   ただし上流の `xmx-compat.hpp` は**自ツリーで単体コンパイル通る**（実測）ので、
   争点は同居可否ではなく `esimd.hpp` の sg8 張り替えだけ。上流は `xe2`/`xehpg` を
   arch 型として両対応させており、自ブランチの sg8 ハックと**同じ意図の別実装**。
6. 特に #34190 は 1 TU で NW=16 と 8 を両方立てている自ブランチの実装と正面衝突し、
   **upstream 側に揃えると A770（Xe-HPG, 8 幅）の grouped GEMM が消える恐れ**。これは止める判断。
7. **混成 1 ビルドだと XMX が丸ごと切れるのを CMake 出力で実測した**
   （`dg2`→8、`xe2`→16、`dg2,xe2`→**0=オフ**）。上流互換層を入れる動機は
   速度以前に**この混成喪失の解消**。本番が AOT か JIT かは未確認で、これを先に確定させる。
8. 逆に #32730 の見出し価値（IQ 系対応）は 26 型中 14 型が既に削除済みで**半分消える**。
   が、本番モデル（Q4_K_M）と KV（q8_0/q4_0）は生存側でカバーされ、便益は残る。
9. 31313 は 32728+32730 に**依存**（`xmx.hpp`→`xmx-compat.hpp`、`layout.hpp`）。3 点同時でしか入らない。
10. 推奨順序: **まず TOP_K_MASK 単独で 1 腕**（ビルド成功済み・機序明確・低风险）。XMX 3 点は
    論点 A/C を Jolly+owner が先行判断（A770 の 8 幅を互換層へ寄せるか自ブランチ維持か）してから着手。

---

## 参照（再実行の手がかり）

- 競合実測: 各マージ済みコミットを scratch worktree で
  `git cherry-pick -x --no-commit <sha>` → `git diff --name-only --diff-filter=U`
- 削除領域の同定: `git diff --numstat e89795bf7 HEAD -- <file>`（b12887 → 現ツリー）
- LOCAL-ONLY 判定: 同一シンボルを `HEAD` / `e89795bf7` / `upstream/master` で比較
- 生成した scratch: workspace 側の scratch worktree と `refs/research/*` は削除済み。
  workspace の作業ツリーは clean。
- **残したが 2 つ（owner が要否を判断）**:
  1. workspace の remote `upstream`（`https://github.com/ggml-org/llama.cpp`）。
     不要なら `git remote remove upstream`
  2. Arc 機の `/mnt/nvme/XeLlama.cpp/.packet001/`（自前 clone 634 MB + ビルド成果 `b33697` 133 MB）。
     共有作業ツリーの中に置くのが邪魔なら `rm -rf /mnt/nvme/XeLlama.cpp/.packet001`
     （#33697 のビルド証跡はここにある。次パケットで流用するなら置いておくと速い）
- 本パケットで **`solid-backends` / `main` / 本番サービス / owner 共有の作業ツリーに
  一切触れていない**（`solid-backends` は premise 記載のとおり `8e1fa9938` のまま）。
  成果物コミットは workspace の `campaign-2026-12` にのみ。

