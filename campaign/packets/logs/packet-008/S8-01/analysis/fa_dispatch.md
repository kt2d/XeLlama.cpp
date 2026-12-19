# FA dispatch — 選択条件表と 12 区画発火仮説（S8-01 机上台）

対象: 作業ツリー `campaign-2026-12`@`805bb1dd4` の FA 系ソース。**`fattn.cpp`/`fattn-sparse.cpp`/`fattn-dpas.cpp`/`fattn-mkl.cpp` は本番バイナリの `p007-census2`@`54dfcb425` とバイト一致**（`git show p007-census2:<file> | diff - <file>` × 4 実測、`SPARSE/DPAS/FATTN/MKL_IDENTICAL`）。行番号はこのツリー基準で、全件 read/grep 実測。

## 0. dispatch の骨格（`ggml/src/ggml-sycl/fattn.cpp`）

- エントリ `ggml_sycl_flash_attn_ext()` `:265-344`:
  1. K/V の `ne[0]/ne[2]` 正規化（ MLA 寄せ・QSA では実質 no-op）`:271-281`
  2. **sparse 試行が最初**: `if (ggml_sycl_flash_attn_ext_sparse(ctx, dst)) return;` `:284-287`
  3. 任意デバッグ: `GGML_SYCL_MKL_FA_DEBUG=1` で **毎 FA 呼び出し** `[FA-DISP] #seq KERNEL D=n_kv=... delta=...` を出力（kernel 名 = ONEDNN/MKL/VEC/TILE/DPAS、`get_best_fattn_kernel` の結果をそのまま印字）`:290-318`。**既存のゼロ改造 dispatch トレーサ**（host log のみ・probe 以前の一次検証手段として S8-02/03 で使用可）
  4. `ggml_sycl_get_best_fattn_kernel()` の結果で switch（`:321-344`）。`NONE` は `GGML_ABORT`（`:323-325`）
- `get_best_fattn_kernel` `:81-263` の候補順（**最初の適合のみ**）:
  `ONEDNN(:111-114 事前/本命 :230-233, 失敗履歴 gate :16)` → `MKL(:135-157)` → `DPAS-Xe2(:163-168)` → `DPAS-sg8(:169-174、Xe2 不適合時)` → `VEC/TILE(:226-262)`
- sparse の gather 発火後は **`op_params[4]=0` の複製で再入**（`fattn-sparse.cpp:385-393` decode / prefill も同型）→ sparse 経路は二度通らない。gather 後の kernel 選択は上の dense 連鎖。

## 1. 候補別 選択条件表（受入基準①）

### 1.0 本番 env8（全腕で記録一致 — 引用は各腕 conditions.txt:11（S7-02）/:12（S7-03））

```
GGML_SYCL_SPARSE_FA=1  GGML_SYCL_SPARSE_FA_PREFILL=32  GGML_SYCL_FA_DPAS_SG8=1
GGML_SYCL_FA_ONEDNN=0  GGML_SYCL_DPAS_GEMM=0  LLAMA_SERVER_SLOTS_DEBUG=1
LLAMA_DFLASH_DEV=0  ZES_ENABLE_SYSMAN=1
```

| env | ソース既定 | 本番値 | cite |
|---|---|---|---|
| `GGML_SYCL_SPARSE_FA` | **0（デフォルト無効）** | **1** | `ggml-sycl.cpp:517` |
| `GGML_SYCL_SPARSE_FA_MARGIN` | 256 | 未設定→256 | `:519` |
| `GGML_SYCL_SPARSE_FA_PREFILL` | **0（無効）** | **32** | `:520` |
| `GGML_SYCL_FA_ONEDNN` | 1 | **0** | `:101,459` |
| `GGML_SYCL_FA_MKL` | 1 | 未設定→1 | `:461` |
| `GGML_SYCL_FA_DPAS` / `_SG8` | 1 / 1 | 1 / 1（SG8 明示） | `:462-465` |
| `GGML_SYCL_FLASH_ATTN` / `_SPLIT_KV` | 1 / 0 | 未設定 | `:503,502` |
| `GGML_SYCL_MKL_FA_DEBUG` | 0 | 未設定→0（=本番ログに [FA-DISP] 無し。probe 窓でのみ起用） | `:291`（fattn.cpp） |

> **是正（机上台の自己訂正）**: 作業メモは「SPARSE_FA 既定 1」としていたが**誤り**（既定 0・`ggml-sycl.cpp:517`）。発火は env8 の明示 `=1` 依存。probe/再現ビルドで env を落とした瞬間に sparse が全死する構成なので、S8-02 の conditions 記録は必須。

### 1.1 sparse decode gather（`fattn-sparse.cpp` decode 枝）

エントリ `ggml_sycl_flash_attn_ext_sparse` `:399-415`: prefill 枝（`Q->ne[1]>1` かつ chunk env>0）を先に試し、それ以外は decode 枝 `sparse_fa_applicable` `:151-207`。

| ゲート | 条件 | cite |
|---|---|---|
| env | `sparse_fa_enabled()`（=本番 1） | `:411`、`:18-20` |
| n_kv_max | `op_params[4] > 0`（QSA では **n_sel**。下記 §2） | `:162-165` |
| bias | `max_bias==0 && logit_softcap==0` | `:167-172` |
| パス | **`Q->ne[1]==1` のみ**（multi-row は decode 枝に入らない） | `:174-176` |
| 形状 | `K/V ne[3]==1`・`mask ne[2]==ne[3]==1`・`mask f16` かつ `mask->ne[0] >= K->ne[1]`・`K/V nb[0]==type_size` | `:177-191` |
| 行サイズ | K/V の `ggml_row_size % 4 == 0`（q8_0/q4_0@D256: 192B/128B ✓） | `:193-197` |
| **gather 幅** | **`n_kv_g = PAD(n_kv_max + margin, 256)` = PAD(2051+256,256) = 2560** | `:199`（`SPARSE_FA_PAD=256` `:8`、margin 既定 256 `ggml-sycl.cpp:519`） |
| **発火条件** | **`n_kv_g × 2 ≤ n_kv`** → **`n_kv ≥ 5120`**（n_sel=2051・margin=256 のとき。5120 はハードコードでなく導出値） | `:200-202`（`SPARSE_FA_MIN_RATIO=2` `:9`） |
| 選択機構 | mask を 1 work-item/位置でスキャンし **`isfinite(mask)` の列のみ** index 化（`fetch_add` で順不同 — 「softmax は順列不変」が設計明文化）。K/V は行の**バイトコピー** gather、padding スロットはゼロ | `:36-64`（compact_mask）、`:91-110`（gather_rows） |
| マスク変換 | 収集後マスクは**元マスク値を保持**（選択列 = 元の有限値、padding = −INF） | `:140-148` |
| 再入 | `dst_c.op_params[4]=0` で `ggml_sycl_flash_attn_ext` 再呼出 → dense 連鎖で kernel 選択 | `:385-393` |

### 1.2 sparse prefill gather（`fattn-sparse.cpp` prefill 枝・本番は chunk=32 で ON）

| ゲート | 条件 | cite |
|---|---|---|
| env | `sparse_fa_enabled() && sparse_fa_prefill_chunk() > 0 && Q->ne[1] > 1`（本番 32） | `:402-404` |
| **MKL 同時条件** | **`g_ggml_sycl_enable_mkl_fa == 1 && g_ggml_sycl_fa_onednn == 0`**（env8 ✓ — gather 後の再 dispatch が MKL に着地する組合せのみ許容） | `:228-230` |
| 形状 | `Q->ne[1] > 1`・`dst->ne[2]==Q->ne[1]`・`mask f16, ne[0]>=n_kv, ne[1]==Q->ne[1]` ほか（decode と同型） | `:247-263` |
| fit/chunk | `fit = n_kv / (2·n_kv_max)`、`chunk = min(env, fit)`、**`chunk ≥ 32` 必須** | `:271-277` |
| gather 幅 | `n_kv_g = PAD(chunk·n_kv_max + margin, 256)`（chunk=32・n_sel=2051 → `PAD(65,888,256)=66,048`）＋ ratio `×2 ≤ n_kv` | `:280-283` |
| 選択機構 | chunk 行のマスクの**和集合**（`sparse_fa_union_rows`）で collect → 行 gather。行内は per-row マスクが残り意味は不変 | `:66-89`、prefill gather 本体 `:290+` |

**発火閾値（本番値に代入）**: `fit ≥ 32` ⇒ `n_kv ≥ 65,536`… ではなく `fit = n_kv/(2·2051) ≥ 32` ⇒ **`n_kv ≥ 131,264`**、さらに ratio ⇒ **`n_kv ≥ 132,096`**。fixture 最大 108k（109,158）は**届かない**。本番 ctx 262,144 なら 132k を超えた地点で prefill/verify も gather（66,048 行読み）に切り替わる — **機構は存在し、閾値が ≤108k を除外している**だけ。

### 1.3 oneDNN（`fattn-onednn.cpp`）— 本番不発

env gate `if (!g_ggml_sycl_fa_onednn) return false` `:49`（既定 1 だが **env8=0**）。参考の形状・型 gate（mask `[1,1,q,seq]`・sinks 不可・KV 長 ceiling env など）は `:74-135` にあるが本番では一切到達しない。失敗履歴 gate は `fattn.cpp:16,231`。

### 1.4 MKL（`fattn-mkl.cpp` / 選択は `fattn.cpp:135-157`）

| ゲート | 条件 | cite |
|---|---|---|
| env | `GGML_SYCL_FA_MKL` 既定 1 ✓ | `ggml-sycl.cpp:461` |
| 型 | Q f32/f16・K,V ∈ {f16, q8_0, q4_0} | `fattn.cpp:136-138` |
| 形状 | **`Q ≥ 32 && n_kv ≥ 1024`**（Q=クエリ行数・n_kv=`K->ne[1]`=**実 KV 長。dense 全読み**） | `:139` |
| head | `D==128 \|\| D==256`（✓ 256） | `:141` |
| 内部 | chunk 8192・q_tile 8192（読み量ではない） | `fattn-mkl.cpp:23,29` |

### 1.5 DPAS Xe2 XMX（`fattn-dpas.cpp`）

| ゲート | 条件 | cite |
|---|---|---|
| build | `GGML_SYCL_FA_DPAS_BUILD`（XMX && `!AOT_SG`。**AOT_SG は `GGML_SYCL_DEVICE_ARCH` 時のみ** → 本番 JIT で 1） | `:4-14` |
| env | `GGML_SYCL_FA_DPAS` 既定 1 | `ggml-sycl.cpp:462-463` |
| 型 | Q f32/f16・K,V ∈ {f16,q4_0,q8_0}。K/V 混合は `GGML_SYCL_FA_ALL_QUANTS` **無条件 define** で許容（本番 K q8_0/V q4_0 ✓） | `:173-182`、`common.hpp:58` |
| 形状 | **`Q ≤ 31 && D ≤ 256 && D%8==0`**・非 causal・mask 必須・sinks NULL・head 次元一致 | `:163-199` |
| arch | `ggml_sycl_xmx_supports_arch` = bmg_g21/**bmg_g31(B60 ✓)**/lnl_m。ACM は不可（sg8 は別述語） | `common.hpp:273-276`、`fattn-dpas.cpp:166` |

### 1.6 DPAS ACM sg8（`fattn-dpas.cpp`）

| ゲート | 条件 | cite |
|---|---|---|
| build | `GGML_SYCL_FA_DPAS_SG8_BUILD`（sg8 XMX && `!AOT_SG` → 1。`aot_sg2/acm_sg8s/` は AOT 専用で本番 JIT 経路とは別） | `:21-30` |
| env | `GGML_SYCL_FA_DPAS_SG8`（env8 明示 1・既定も 1） | `ggml-sycl.cpp:464-465` |
| **Q** | **`Q == 1` 必須**（verify の Q≥2 は不可） | `:72-74` |
| arch | `ggml_sycl_xmx_sg8_supports_arch` = **acm_g10/g11/g12(A770 ✓)** | `common.hpp:281-284`、`:68` |
| 型 | q8_0 / q4_0（K/V 混合）経路・非 causal・D ゲート | `:71-129` |

### 1.7 VEC / TILE（`fattn.cpp:226-262`）

- 最後の受け皿。**分岐は `n_kv % FATTN_KQ_STRIDE == 0` なら VEC、そうでなければ TILE**。`FATTN_KQ_STRIDE = FA_WARPS(4) × ITERS_PER_BLOCK(64) = 256`（`:19`）。
- TILE/VEC は KV をカーネル内で F16 変換しながら読む（`fattn-common.hpp:695-704` の `to_fp16_sycl` staging）。**full n_kv 読み**。

## 2. 本番 shape の導出（実測ログ + ソース）

実測锚（S7-03 `k108_verify_on` server.log.gz・build 12988@54dfcb425・env8）と引用行:

| 量 | 値 | 根拠 |
|---|---|---|
| arch / D | `qwen35` / **256** | `load_backend: type = qwen35`・`D = 256` |
| head / head_kv | 24 / **4**（gqa=6） | `load_backend: head = 24 (4)` |
| indexer_top_k | **2048** | hparams `qwen35.attention.indexer.top_k = 2048` |
| **n_sel = op_param[4]** | `kpool·min(n_pool, indexer_top_k/kpool) + kpool − 1` = **4·512+3 = 2051**（n_pool≥512 で全層一律。比 1/2/8 層も top_k/ratio ≥ 512 で同値） | 式 `src/models/qwen35.cpp:510`。FA への受渡し `:462`→`build_attn_qsa` 引数 `n_sel`→`llama-graph.cpp:3210-3211` で `op_param[4]`（`ggml.c:5609-5615`） |
| FA マスク | `sel` = **[n_kv, n_q] f16**、選択 n_sel 列のみ有限（0）、他 −INF。`kq_mask_qsa` として ne[2]=ne[3]=1 に reshape | `qwen35.cpp:614`（fused）/`:663-666`（非 fused）・`:714-718` |
| FA 入力 shape | permute 後 `K=[256, n_kv, 4, 1]`・`Q=[256, q_rows, 24, 1]` | `llama-graph.cpp:3171-3173` |
| 検証 Q rows | DFlash n-max 3 → **Q=4**（コンテキストにより 2-4） | premise-sheet §本番構成 |
| **decode gather 読み幅** | `n_kv_g = PAD(2051+256, 256) = **2560 行**`（K・V・マスク。実選択 ≤2051 + 余裕） | `fattn-sparse.cpp:199` |
| **decode 発火閾値** | `n_kv ≥ 2·2560 = **5120**` | `:200-202` |
| **prefill gather 閾値** | `n_kv ≥ **132,096**`（読み幅 66,048） | §1.2 |

**読み量の要約**: dense 系（DPAS/VEC/TILE/MKL）は常に **full n_kv 読み**。gather 時のみ **2560 行**。40k@39,727 → 読み 15.5 分の 1、108k@109,158 → 42.6 分の 1。

## 3. 発火仮説 12 区画（受入基準②）

env8・K q8_0/V q4_0・Q f32・非 causal・D=256・head_kv=4・n_sel=2051・mask=sel[f16]。
文脈 n_kv: short ≈ 0.76–0.83k、40k ≈ 39.7–39.8k、108k ≈ 109.2k。pass: decode=Q1（plain decode。DFlash 腕の decode pass は draft ではない）、verify=Q2-4（DFlash）。dev: 0=B60（BMG-G31・Xe2 可）、1=A770（ACM・sg8 可）。

| # | 区画 | 仮説 kernel | FA の読み | 根拠（主 cite） | 確信 |
|---|---|---|---|---|---|
| 1 | short × decode × B60 | DPAS-**Xe2** dense | full n_kv(≈0.8k) | sparse 不発（`n_kv<5120` `sparse:200-202`）→ MKL 不発（Q=1）→ Xe2 全通過（Q1≤31・D256・q8_0/q4_0・g31）`dpas:163-199` | 高 |
| 2 | short × decode × A770 | DPAS-**sg8** dense | full n_kv | Xe2 不適合（ACM `common.hpp:273-276`）→ sg8（Q==1・ACM・型）`dpas:67-129` | 高 |
| 3 | short × verify × B60 | DPAS-**Xe2** dense | full n_kv | prefill 枝は chunk=32>0 で試みるが `fit=0<32` で不発（`sparse:271-277`）。MKL Q<32 不発。Xe2 Q=4≤31 ✓ | 高 |
| 4 | short × verify × A770 | **TILE**（通常）/ VEC（`n_kv%256==0` のみ） | full n_kv + F16 変換 | sg8 は Q==1 必須で不発（`dpas:72-74`）、Xe2 不適合。VEC/TILE 分岐 `fattn.cpp:226-239`。n_kv 762-826 で 256 倍数は稀 | 高（式）/中（頻度） |
| 5 | 40k × decode × B60 | **sparse gather → DPAS-Xe2** | **2560 行** | 発火: Q==1 ✓・`5120≤39,727` ✓（`sparse:199-202`）→ 再入後 Q1 で Xe2（`dpas:163`） | 高 |
| 6 | 40k × decode × A770 | **sparse gather → DPAS-sg8** | **2560 行** | 同上、Xe2 不適合で sg8 | 高 |
| 7 | 40k × verify × B60 | DPAS-**Xe2** dense | **full n_kv(≈39.7k)** | prefill 不発: `fit=⌊39727/4102⌋=9<32`（`sparse:271-277`）。MKL Q=4<32。Xe2 ✓ | 高 |
| 8 | 40k × verify × A770 | **TILE** / VEC | full n_kv + F16 変換 | 7 の不発連鎖 + sg8 Q≠1 | 高 |
| 9 | 108k × decode × B60 | **sparse gather → DPAS-Xe2** | **2560 行** | 5 と同一（`5120≤109,158` ✓） | 高 |
| 10 | 108k × decode × A770 | **sparse gather → DPAS-sg8** | **2560 行** | 同上 | 高 |
| 11 | 108k × verify × B60 | DPAS-**Xe2** dense | **full n_kv(≈109.2k)** | prefill 不発: `fit=⌊109158/4102⌋=26<32`。ratio 閾値 132,096 にも届かず | 高 |
| 12 | 108k × verify × A770 | **TILE** / VEC | full n_kv + F16 変換 | 8 と同一 | 高 |

**補助行（round 内に実在・12 区画外）**: prefill（コンテキスト処理。Q=ubatch 行数≥32）は fit<32（≤108k）で sparse 不発 → **MKL dense（full n_kv）**。short の n_kv<1024 ubatch と、Q≤31 に落ちる端数は VEC/TILE に着地しうる（境界の頻度は机上台では確定不能 → probe 実測）。DFlash ドラフトモデルの FA（Q=1・別 shape digest）も区画 1/2 と同経路と予測。

**中核の含意（packet-008 の靶）**
1. **gather が働くのは decode（Q==1）だけ**（prefill 枝は設計上存在するが `fit≥32`+ratio で n_kv≥132,096 のみ。≤108k では常に dense）。
2. **DFlash verify は long-context でも full n_kv を読む**（7/11: 39.7k/109.2k 行を 4 本の GEMM ループで）。ceiling 37.7%/60.2% の実体はこの dense 読み。
3. A770 の verify（4/8/12）は Xe2 DPAS 相当がなく **TILE の F16 変換付き dense** にしかなっていない — デバイス非対称の第 2 要因。
4. 閾値はすべて `n_sel=2051`・margin=256 から**導出値**（5120/132,096）。n_sel や margin を触ると閾値が動く（probe の `fa_sel_cap`/`fa_margin` で実測記録すること）。

## 4. 反証マトリクス（S8-02 probe + `GGML_SYCL_MKL_FA_DEBUG` で消し込む）

| 仮説 | 反証観察 | 死亡 |
|---|---|---|
| decode@long で gather（読み 2560） | [FA-DISP]/probe で decode の n_kv が実 KV 長のまま | 5/6/9/10 |
| verify は dense full-read | probe `fa_sparse=1` @ verify（≤108k） | 3/4/7/8/11/12 |
| Xe2=DPAS（B60 decode/verify・Q≤31） | branch=VEC/TILE @ B60（decode/verify） | 1/3/5/7/9/11 |
| A770 verify=TILE | branch=VEC 過半、または branch=DPAS | 4/8/12 |
| A770 decode=sg8 | branch=TILE/VEC @ A770 decode | 2/6/10 |
| Q rows=1 / 2-4 | `fa_q_rows` の分布が pass 定義と不一致 | 全区画の読み量 |
| n_sel=2051 全層一律 | `fa_sel_cap` に 2051 以外 | 全 sparse 判定・閾値 |
| マスクは構造的有限（0/−INF） | mask scan で非 0 有限値・密度の構造値乖離 | 選択機構（`isfinite`）の妥当性 |

注: [FA-DISP] は kernel 名に DPAS 一本（Xe2/sg8 区別なし・gather 別名なし・dev_id なし）なので、**枝の確定には probe（`analysis/probe_spec.md`）が必要**。[FA-DISP] は n_kv・Q・呼び出し順の独立検証に使える。

## 5. 不確実性の開示

1. 静的読解のみ（実行実証なし）。dispatch 順序・ゲート式はコード上確実。env8 の 8 変数は全腕 conditions.txt で一致確認（server.log の env ダンプは grep で SPARSE_FA 行を確認できなかった — conditions.txt を正本とする）。
2. `mask->ne[1]==Q->ne[1]`（prefill）など verify 形状（Q=2-4・n_stream=1）でしか満たされえない項目は、QSA マスクの reshape 定義（`qwen35.cpp:714-718`）からの推定を含む。
3. sg8 の K q8_0/V q4_0 混合型のカーネル実体Instantiate は型ゲート（`fattn-dpas.cpp:71-108`）まで確認。ビルド生成物の確認は S8-02。
4. n_kv が 256 の倍数を踏む頻度（VEC/TILE 分岐）は机上台では確定不能 → probe 実測分布。
5. compress_ratios の 4 層の所在は pattern 文字列からの推定。**n_sel=2051 は全層同一**なので FA 読み量への影響なし。
