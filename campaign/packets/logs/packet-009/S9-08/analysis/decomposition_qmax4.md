# decomposition_qmax4 — QMAX=4 分解表（S9-08・正本）

S9-08（デスク）作業中核の成果物①。3 文脈 × 2 pass × 2 dev の QMAX=4 分解表、
result-007 分解表との差分表（分母変化の実測確認）、desk band 再計算。
選定（ablation 候補表）は `ablation_selection.md` を正本とする。

**再現**: `python3 s908_analyze.py`（本 dir。入力はすべてコミット済み生ファイル。
決定性再実行 diff=0 — 証拠 `determinism_evidence.txt`（同 dir）。機械生出力の全文は
`analysis-out.txt`（sha256 9dd38ae7b1601132…、evidence 側に記録）。本 md はその
**読める転記**であり、数値の正本はスクリプト出力。

## 0. 系譜・算法

- 本番形状: `GGML_SYCL_SPARSE_FA_QMAX=4`（env9 実測値は各 run の qmax_dump.txt。
  conditions.txt の宣言と一致）。census v2 ON・build/instrument `p009-probe`（**非 merge**）・
  greedy seed 1234・fixture canon。W2=S9-06・W3=S9-07（both 2026-12-20）。dev0=B60 dev1=A770。
- 算法は s704_decomposition.py **verbatim**（`typ()` 分類・slice-sum U / host-launch L・
  `U_prod = U × r`・ cited microbench 定数 FLOOR_Q/COPY_BW）。span = round head→次 head
  （census epoch_ns、nR−1 本）・**median-primary**・感度 line=両側第 1 span 除去・p10/p90 併記。
  **デバイス別（跨ぎ非加算・plan D4）**。share の分母は arm total span/nR（=mean。s704 verbatim）で、
  med-span share は §5 の FA 表に併記（D3・偏差 S-2）。
- 比較対象（S7-era 側）も**同じ生 census から再計算**（転記ではない）:
  packet-007 S7-02/S7-03 の census。よって §4 の差分表は両側同一算法・同一生データ経路。
- 内容物（§0 棚卸し・rows/sha16 は analysis-out.txt 冒頭 16 行）:
  QMAX=4 6 腕（W2_d_short/W2_n_short/W2_d_k40/W2_n_k40/W3_d_k108/W3_n_k108）
  ＋ OFF 4 腕（r 算出用）＋ S7-era 6 腕。

## 1. カバレッジ生再計数 — **12/12 MATCH**

6 QMAX=4 腕 × 2 dev。クラス列の窓内合計 == n_computed（census v2 カバレッジ定義）かつ
全ファイル gap=0。rounds: short verify 20 / short decode 64 / 40k verify 12 / 40k decode 32 /
108k verify 12 / 108k decode 32 — すべて宣言（acc 導出・S7 同数）と MATCH。

## 2. 条件タグ（全腕・acceptance 生再計数）

| 腕 | ctx | pass | acc | accepted | meanlen | content_sha12 |
|---|---|---|---|---|---|---|
| W2_d_short | short | verify | 0.77193 | 44/57 | 3.32 | ae691a6e9137 |
| W2_n_short | short | decode | nospec | — | — | ae691a6e9137 |
| W2_d_k40 | 40k | verify | 0.64516 | 20/31 | 2.82 | d17ff43c0e7d |
| W2_n_k40 | 40k | decode | nospec | — | — | d17ff43c0e7d |
| W3_d_k108 | 108k | verify | 0.66667 | 20/30 | 3.00 | a2433232ff18 |
| W3_n_k108 | 108k | decode | nospec | — | — | a2433232ff18 |

**世代不変**: content sha・acceptance・mean len は S7-era と完全一致（D2 CLOSED 系譜継続）。
prompt_ms は ±0.5% 級の drift のみ（例 short verify 7837→7792）。

## 3. census 膨張比 r = tps_OFF/tps_ON（生 requests.jsonl から再計算）

| 路 | QMAX=4 実測 | S7-era 再計算 |
|---|---|---|
| short verify | **1.341** | 1.343 |
| short decode | **1.541** | 1.552 |
| 40k verify | **1.323** | 1.256 |
| 108k verify | **1.356** | 1.207 |
| decode legs（40k/108k・PROXY=max 実測値） | **1.541** | 1.552 |

同一窓 OFF probe のない decode legs は s704 D-3 と同一規則（max 実測値の PROXY・偏差 S-1）。

## 4. 分解表 QMAX=4（span med primary・busy/gap は % of mean span・dev 別）

| ctx×pass | nR | span med/mean/sens [ms] | p10–p90 | busy B60 / A770 |
|---|---|---|---|---|
| short verify | 20 | **144.6** / 161.1 / 144.3 | 143.9–166.6 | 37.4% / 45.3% |
| short decode | 64 | **89.4** / 90.8 / 89.4 | 89.1–89.9 | 49.6% / 40.7% |
| 40k verify | 12 | **168.5** / 200.2 / 168.4 | 168.1–195.5 | 33.9% / 47.3% |
| 40k decode | 32 | **93.6** / 97.5 / 93.5 | 93.3–93.9 | 48.5% / 42.3% |
| 108k verify | 12 | **179.3** / 210.1 / 179.2 | 178.8–199.8 | 35.5% / 46.2% |
| 108k decode | 32 | **98.8** / 102.9 / 98.7 | 98.5–99.4 | 49.1% / 42.0% |

注記（s704 準拠）: span med は W2/W3 レポート値（144.4 系）と最終部分ラウンド定義の差。
**result-007 §3 とは s704 同一算法で完全一致**（144.6/231.6/390.2）— 差分表はこの_basis_ で立つ。
108k verify は外れ round（受容 1-token 化）で mean≫med。共有成分のクラス別 band（[L, U_prod]）は
§6 に転記（機械全文 = analysis-out.txt §6）。

## 5. result-007 分解表との差分表（両側生再計算・同一算法）

**分母変化（plan D4 期待値 ×1.37 @40k-verify / ×2.17 @108k-verify の実測確認）**:

| ctx×pass | S7-era med → QMAX=4 med | 比 | 比（mean） |
|---|---|---|---|
| short verify | 144.6 → 144.6 | **x1.000** | x1.000 |
| short decode | 89.5 → 89.4 | x1.002 | x1.007 |
| **40k verify** | 231.6 → 168.5 | **x1.374** ✅ | x1.316 |
| 40k decode | 93.6 → 93.6 | x1.000 | x1.031 |
| **108k verify** | 390.2 → 179.3 | **x2.176** ✅ | x2.013 |
| 108k decode | 98.9 → 98.8 | x1.001 | x1.076 |

→ **D4 の予測どおり**。QMAX=4 の発火は verify 路のみ（decode=q1 は設計上不変）で、
実測も decode leg 無変化（≤0.2%）。

**FA slice wall/R（K2′ 残存。S7-04 §4 と同一指標）**:

| dev | ctx verify | S7-era → QMAX=4 [ms/R] | share（mean-span） |
|---|---|---|---|
| B60 | short | 7.04 → **7.04**（不変） | 4.42% |
| A770 | short | 13.96 → **13.96**（不変） | 8.76% |
| B60 | 40k | 17.12 → 14.15 | 6.65% → 7.31% |
| A770 | 40k | 92.19 → **34.23** | 35.80% → 17.67% |
| B60 | 108k | 31.89 → 20.64 | 8.05% → 10.27% |
| A770 | 108k | 213.81 → **36.68** | 53.97% → 18.25% |

decode legs（nospec・パス不変の確認）: FA share dev1 short 9.09→9.11 / 40k 13.87→12.36 /
108k 18.94→13.60%（run-to-run 変動帯）。med-span share 併記は analysis-out.txt §7。
**FA 残存は依然全 arm で 5% を大きく超える**（最小でも B60 short verify 4.42% med-span 4.87%）。

## 6. desk band 再計算 QMAX=4（U_prod = U × r。クラス別最大・full 表は analysis-out.txt §6）

| クラス | L max | U_prod max（QMAX=4） | 生位置 | S7-era 再計算 max | 画面判定 |
|---|---|---|---|---|---|
| lm_head | 0.01% | **2.8%** | W2_n_short dev0 | 2.8% | BELOW（5% との余裕 2.2pp） |
| fa | 2.18% | **24.7%** | W3_d_k108 dev1 | 65.1% | REACHABLE ≥5% |
| idx_topk | 0.22% | **24.7%** | W3_d_k108 dev1 | 65.1% | REACHABLE（fa と co-slice・U 同一） |
| gdn_conv | 0.51% | **18.9%** | W2_d_short dev1 | 18.9% | REACHABLE |
| copy | 1.45% | **73.6%** | W2_n_short dev0 | 81.5% | REACHABLE（screen 水増し） |
| small | 2.60% | **76.5%** | W2_n_short dev0 | 82.2% | REACHABLE（screen 水増し） |

U は slice-sum の楽観上界（KEEP screen 専用・co-slice/fusion 頭・result-007 §4 の乖離先例:
K4 measured 3.71 vs screen 18.9・small 4.90 vs 82.2）。**screen 数値を gate 判定に流用しない**
のは result-007 裁定第 3 のまま — 選定ロジックは `ablation_selection.md`。

## 7. K3/K5 probe 結果の暫定読み（W1 分・S9-05 生ファイルから再計算）

- **K3（idx_topk）bracket**: micro chain3 medians（k3a TSV 生再計算）= d6400 40.2 / v5120 331.9 /
  d40k 90.7 / v40k 2226.9 µs。chains/R 再計数（s905 uk3 定義 verbatim: B60 target rows・
  n_idx_topk≥1 & n_computed<200・chains=idx ops/3）= 17.6（short verify）/ 16.8（short decode）/
  44.0（40k verify）/ 27.0（40k decode）— **宣言値と一致**。分母は S7-era span med（生再計算
  144567/89523/231578/93556 µs/R）。
  → **bracket 再計算 [0.49%, 6.21%] = 宣言値と一致**。40k の 2 腕（verify/decode）の q=49-full-slice 端点は u49 > busy/R
  （97,984 > 68,530 / 60,126 > 47,313 µs/R）で**物理排除**。straddle-possible は
  **short_decode q=49 上端（6.21%）のみ**。in-situ L 下限は 1.52–2.90%/R。
  K3-B（in-situ op-bracket）は p009-probe 未実装。
  **暫定読み: held-declared-low 維持**（下から見た推定しかゲート未満にできない。
  昇格/閉鎖のどちらもしない）。QMAX=4 は decode 分母を変えないので bracket の読みは現行。
- **K5（copy）C8 sub-audit 再計算**: 4 本全整合（chk_mismatch=0・spill=0・orphan=0）。
  named share 93.26–99.49%・gdn_state 0.51–6.74%・**unnamed 0.00%**（両 ctx）→
  **部材分離は成立**（result-007 held 規則の要求）。gdn_state は packet-006 が **1.86% で束縛済み**
  （NO-GO）。**F-11 分母注記**: 1.86% は pre-QMAX 分母の share。GDN replay copy は plain decode 路に
  住み、その分母は QMAX=4 で不変（x1.001/x1.001）→ **1.86% は decode 分母でのみ引用可**。
  verify 分母（40k x1.37・108k x2.18）では re-base か不使用。
  **暫定読み: probe 解決（部材分離）。ablation 不能クラス（R3）からの昇格候補は S9-10 の机上順位付けへ。**

## 8. 偏差・開示（数値に影響するもののみ。全文 = analysis-out.txt §99）

- **S-1** decode legs の r = PROXY 1.541（s704 D-3 同一規則）。
- **S-2** share 分母 = total span/nR（=mean・s704 verbatim）。108k verify の mean（210.1）は
  med（179.3）比 ~13% share を deflate するが、5% ゲートの両側は同一 basis で計算。
- **S-3** result-007 close reading は引用（S7-06/S7-07 の ablation 生ファイルは packet-007 asset）。
  本ステップの QMAX=4 全 count は S9-05/06/07 コミット済み生の再計数。
- **S-4** Xres 窓端汚染 ≤~9 rows/腕（s704 D-7）。QMAX=4 では gtm≤4 で D-slice 指紋不変。
- **S-5** GPU 接触ゼロ（デスクのみ・plan S9-08）。読み取り専用。
- **方法注記**: span med の head-to-head 定義は s704 verbatim（nR−1 本）。W2/W3 レポートの
  med（144.4 系）は最終部分ラウンドを含む定義差で、result-007 との差分表に必要なのは s704 一致側の値。
