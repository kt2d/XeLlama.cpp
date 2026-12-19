# p008-probe 追加カラム仕様（census v2 FA 行の粒度判定と拡張定義）

## 1. census v2 の FA 行粒度 — 判定:**不十分（分解不能）**

実測: `S7-02/arc_evidence/census/*.tsv` ヘッダ 53 列（`tr '\t'` で列番号実測）。FA 関連は
**29 列目 `n_fa`（FA ノード数）と 45 列目 `host_us_fa`（head ノード級 host dispatch µs）のみ**
（定義: `S7-01/arc_evidence/census-block.txt:90-92`、ヘッダ出力 `:235-239`）。行は run（=1 dispatch 反復）単位、
`row_kind`(53) で target/guard を区別。

| 質問 | census v2 で答えられるか |
|---|---|
| FA slice の wall/host share（クラス合計） | ○（これが既出の ceiling/分解の全部） |
| どの kernel 枝が飛んだか（DPAS-Xe2 / sg8 / MKL / VEC / TILE / sparse 有無） | **×** |
| 1 呼び出しの n_kv・Q rows・gather 後読み幅 | **×** |
| selection 数・マスク密度/finite 判定 | **×** |
| 同上のデバイス別（列はあるが FA の中身が無い） | **×** |

→ **plan D1 の想定どおり probe の追加列が必須**。`GGML_SYCL_MKL_FA_DEBUG` の `[FA-DISP]`（`fattn.cpp:290-318`、既存）は kernel 名・n_kv を印字するが、(a) Xe2/sg8 区別なし、(b) gather の別名なし（再入後のみ印字）、(c) dev_id・run 対応なし、(d) ログ行と census 行の突合が手作業 — で**補助手段どまり**。

## 2. probe の実装要否判定と原則

**要（新カラム追加）。ただし以下を硬性制約とする:**

1. **host-only**: 計装点はすべてホスト側（`ggml_sycl_flash_attn_ext` の kernel 選択直後と `fattn-sparse.cpp` の再入直前）。**新規 SYCL kernel はゼロ**。マスク実測（§3 の level 2）のみ D2H を許す（サンプリング上限付き）。
2. **追記のみ**: 53 列の後に **col 54 以降として追加**（既存列番号・既存ツール連鎖を不動）。probe 無効時はヘッダごと従来通り（列数不変）。
3. **env 既定 OFF**: `GGML_SYCL_FA_PROBE`（新）= 0 既定 / 1 = shape+branch / 2 = +マスク sample。census 自体（`GGML_SYCL_GRAPH_CENSUS=<path>`、`census-block.txt:26`）が ON のときのみ有効。
4. **NEVER MERGE**: `p008-probe` は `p007-census2`@`54dfcb425` から派生（FA ソースは本作業ツリーとバイト一致済み — `fa_dispatch.md` 冒頭）。計装差分のみ・計測専用。
5. 1 run 内の全 FA 呼び（48 層 × n_g）は同一パスなので**同一値のはず** — 相違は異常として `fa_anom` に記録（それ自体が発火仮説の検証になる）。

## 3. 追加カラム仕様（col 54–64）

| # | 列 | 型 | 取得式（実装位置） | 目的 / 検証する仮説 |
|---|---|---|---|---|
| 54 | `fa_branch` | enum:int | `get_best_fattn_kernel` の戻り値 + sparse フラグで決める: 0=none, **1=sparse→DPAS-Xe2, 2=sparse→DPAS-sg8, 3=sparse→MKL**, 4=DPAS-Xe2, 5=DPAS-sg8, 6=MKL, 7=ONEDNN, 8=VEC, 9=TILE, -1=mixed | 12 区画の kernel 同定（Xe2/sg8 は arch 述語 `common.hpp:273-284` ではなく**選択結果そのもの**を分岐 id にする） |
| 55 | `fa_sparse` | 0/1 | `fattn-sparse.cpp` の再入直前（`:385-393` の dst_c 経路）でプロセスローカルフラグを立て、再入先 `ggml_sycl_flash_attn_ext` で読み取り・消去 | gather 発火の直接証拠（decode@≥5120・prefill@≥132,096） |
| 56 | `fa_q_rows` | int | `Q->ne[1]`（**gather 前の元 FA op の値**。再入時は保存値） | decode=1 / verify=2-4 / prefill=ubatch 行数の同定 |
| 57 | `fa_n_kv` | int | `K->ne[1]`（元 op。実 KV 長） | dense 読量の分母。摂動文脈の突合 |
| 58 | `fa_n_kv_eff` | int | 実読み幅 = sparse 時 `n_kv_g`（2560/66,048）、否则 `fa_n_kv` | **読み削減の実測**（fa_dispatch §2 の 2560 予測と突合） |
| 59 | `fa_sel_cap` | int | 元 op の `op_param[4]`（n_sel。再入時は保存値。0 以外期待=2051） | n_sel=2051 全層一律仮説・閾値（5120/132,096）の導出確認 |
| 60 | `fa_shape_digest` | hex64 | `hash(D, Q->ne[2], K->ne[2], K->type, V->type, mask!=NULL, causal, n_stream)` — 本番期待値は 1 組（D=256/24/4/q8_0/q4_0/mask=1/causal=0/1）。ドラフトモデル FA は別 digest | 本番/ドラフト/他モデル FA の分離（同一ログ内の混入検出） |
| 61 | `fa_anom` | bitmask | bit0=run 内 branch 混在, bit1=shape 混在, bit2=`fa_n_kv_eff>fa_n_kv`, bit3=sparse 時に cap≤0, bit4=q_rows≠{1,2,3,4}（decode/verify ラベル時のみ評価） | 仮説の自動反証（`fa_dispatch.md` §4 マトリクス） |
| 62 | `fa_mask_rows` | int | level 2 のみ: この run で D2H サンプルしたマスク行数（0 許容） | マスク検査の実行数（0=未実施） |
| 63 | `fa_mask_finite` | int | 同: サンプル行の finite 要素数の合計 | 選択数 = n_sel(2051)±tail 仮説の**実測**（`isfinite` 機構の妥当性） |
| 64 | `fa_mask_nonzero_finite` | int | 同: finite かつ ≠0 の要素数 | 「選択値=0」構造仮説。非 0 が多ければ選択機構の外れ |

**集約規則**: run 内で値が全 FA 呼び一致 → その値。不一致 → `fa_q_rows/fa_sel_cap` は最小値、`fa_branch`=-1、`fa_anom` bit 記録。`fa_n_kv`/`fa_n_kv_eff` は最大値（gen 中の +1 揺れは無視可能）。
**level 2 のコスト上限**: ラウンドあたり最初の 32 FA 呼びのみ、各 1 行（先頭マスク行 = n_kv×2B ≤ 512KB）を D2H。ラウンド worst ≈16MB・同期コスト ms 級 — 診断専用（測定腕では level 1 を使い、level 2 は検証専用ショートラン限定）。

## 4. probe が返すはずの予言（=S8-03 で消し込む行列）

`fa_dispatch.md` §3 の 12 区画予測は probe カラムで直接検証可能:

| 区画 | fa_branch | fa_sparse | fa_q_rows | fa_n_kv_eff / fa_n_kv |
|---|---|---|---|---|
| short×decode（1/2） | 4 / 5 | 0 | 1 | n/n（full） |
| short×verify（3=B60 / 4=A770） | 4 / 8–9 | 0 | 2–4 | n/n |
| 40k・108k×decode（5/6/9/10） | **1 / 2** | **1** | 1 | **2560 / n** |
| 40k・108k×verify（7/8/11/12） | 4 / 8–9 | 0 | 2–4 | n/n |
| prefill（補助） | 6（n_kv≥1024） | 0 | ≥32 | n/n |

`fa_mask_finite ≈ 2051`（decode、level 2）も予言に含まれる。

## 5. 範囲外（明示）

- kernel 内部の device-side カウンタ（busy/gap・サイクル）— probe の対象外（新 kernel 相当になるため禁止）。busy/gap は census の host_us/wall と S7-04 分解の再利用で足りる（`s7_reuse.md`）。
- n_sel・top_k の**品質**（選択の当たり率）— FA の読み量は不変なので本 probe の範囲外（packet-005 領分）。
