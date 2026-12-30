# S7 生証跡の再利用表（S8 で使い回す量・出所・sha）

基準日: 2026-12-19。sha256 は本セッションで `sha256sum` 実測（TSV 4+2 本は S7 の `EVIDENCE_SHA256.txt` と**一致確認済**）。
全生ファイルは変更していない（読み取りのみ）。`dev0=B60 / dev1=A770`（lspci 確認済み写像）。

## 1. 再利用するファイル一覧

| ファイル | sha256 | 中身 |
|---|---|---|
| `packet-007/S7-04/analysis/decomposition.txt` | `f897d781…1d93c` | ラウンド span・busy/gap・slice wall・K クラス band（以下 §2–§4 の一次出所） |
| `packet-007/S7-04/analysis/s704_decomposition.py` | `17d065d1…eb1a7` | 分解スクリプト（**round/slice 定義の実装**、§5） |
| `packet-007/S7-02/arc_evidence/census/short_verify_on.tsv` | `b4bc304e…dc9b69` | 53 列 census 生（W1・build 12988） |
| `packet-007/S7-02/arc_evidence/census/short_decode_on.tsv` | `a18b0866…04ee4695` | 同上 |
| `packet-007/S7-02/arc_evidence/census/k40_verify_on.tsv` | `c504d3ae…eb599331` | 同上 |
| `packet-007/S7-02/arc_evidence/census/k40_decode_on.tsv` | `57fefd1a…997943df` | 同上 |
| `packet-007/S7-03/arc_evidence/census/k108_verify_on.tsv` | `dd08d1b5…20d98dc3` | 同上（W2） |
| `packet-007/S7-03/arc_evidence/census/k108_decode_on.tsv` | `bf88c439…444bce146` | 同上 |
| `packet-007/S7-01/arc_evidence/census-block.txt` | `d10c8d2b…04b0271f0` | census v2 パッチ本体（run 構造・クラス定義・ヘッダ 53 列。`GGML_SYCL_GRAPH_CENSUS` 起動 `:26`） |
| `result-007-decode-floor-rederivation.md` | `fb04e3d4…b152b4e5` | ceiling 表・誤差向き・判定（§6 の出所） |

（sha は省略形併記。完全値は本セッションの sha256sum 出力 = S7 側 `EVIDENCE_SHA256.txt` と一致。）

## 2. FA slice wall（F slice。decomposition.txt §4・§6「K-class fa」）

**定義注意（co-slice）**: F slice = `n_fa==1` の census 行（16/round、中行成 1 fa + 3 idx + 10 mv + 19 small + 11 other — `s704_decomposition.py:75`）。**純 FA ではなく idx_topk と同じスライス**（result-007 の K3 co-slice 指摘と同根）。FA 削減効果の上限 band の上側としてのみ使用可。

share of census-ON span（wall/R、§4 より）:

| arm | B60 F wall/R | A770 F wall/R |
|---|---|---|
| short_verify_on | 7.04ms (**4.4%**) | 13.96ms (**8.8%**) |
| k40_verify_on | 17.12ms (**6.7%**) | 92.19ms (**35.8%**) |
| k108_verify_on | 31.89ms (**8.1%**) | 213.81ms (**54.0%**) |
| short_decode_on | 6.51ms (7.1%) | 8.30ms (9.1%) |
| k40_decode_on | 9.69ms (9.7%) | 13.88ms (13.9%) |
| k108_decode_on | 13.10ms (11.9%) | 20.87ms (18.9%) |

**発火仮説との整合（机上台の独立裏づけ）**: verify（dense 全読み仮説）は n_kv にほぼ線形に 8.8→35.8→54.0%（A770）へ増加、decode（gather 2560 行仮説）は 9.1→13.9→18.9% と部分線形（残りは dense の prefill/初期 decode・gather 経路の scan/copy オーバーヘッド）。**A770 が B60 を全 arm で上回る**のは verify=TILE+F16 変換仮説（fa_dispatch §3 区画 4/8/12）と向きが一致。数値の再現抽出は decomposition §11 相当のコマンド（result-007 に再抽出コマンド同梱済）で可能。

## 3. busy/gap（decomposition.txt §3）

busy = census slice walls の和、gap = span − busy（gap は host 側 share の**上限**。census の fprintf/timer 費を含む。D4）。span は両デバイス共通、**デバイス別非加算**。

| arm (rounds) | span med/mean ms | busy B60/A770 | gap B60/A770 |
|---|---|---|---|
| short_verify_on (20) | 144.6 / 159.3 | 37.4% / 45.3% | 62.6% / 54.7% |
| short_decode_on (64) | 89.5 / 91.3 | 49.3% / 40.6% | 50.7% / 59.4% |
| k40_verify_on (12) | 231.6 / 257.5 | 26.6% / 58.1% | 73.4% / 41.9% |
| k40_decode_on (32) | 93.6 / 100.1 | 47.3% / 42.9% | 52.7% / 57.1% |
| k108_verify_on (12) | 390.2 / 396.1 | 21.1% / **68.1%** | 78.9% / **31.9%** |
| k108_decode_on (32) | 98.9 / 110.2 | 46.1% / 45.4% | 53.9% / 54.6% |

→ S8 の削減効果は「busy の中の FA 分」に上限があるので、**108k verify（A770 busy 68.1%）が最も効き、108k decode（busy 45.4%・FA は gather 済）が最も効かない**という優先順位が S7 からそのまま引き継がれる。

## 4. 摂動比 r(inflation)（decomposition.txt §1・各 §5 の `[measured (S7-02 §5)]`/`[PROXY…]` タグ付き）

| arm | r | 性質 |
|---|---|---|
| short_verify_on | **1.343** | measured |
| short_decode_on | **1.552** | measured |
| k40_verify_on | **1.256** | measured |
| k108_verify_on | **1.207** | measured |
| k40_decode_on / k108_decode_on | **1.552** | **PROXY**（max measured。decode OFF プローブ無し・同一 ctx の verify 実測 1.256/1.207 とは別値） |

S8 の production 換算（census-ON share × r）は必ずこの arm 値を使う。decode アームは PROXY である旨を常に併記（過大評価側に振れている可能性）。

## 5. round / slice の定義（`s704_decomposition.py` 実装）

- **round**: サーバ banner の head アンカ間で区切った 1 デコード反復。window 内 head→次 head の span（`t_first..t_last`、`:82-117`。先頭跨ぎ trim あり）。verify 腕の rounds 数は completion − accepted（§2 の自己照合: 例 k40_verify 32−20=12 MATCH）。
- **slice 種**: `n_fa==1`→**F**（FA-layer、16/round）、`n_lm_head>0`→L、GDN island 48/round→G/G'、drafter（B60 のみ）→D+Xres、他。Xres は op レベル同一性が解像できないため drafter 碟に計上（開示済）。
- **ラベル**: census TSV は 53 列（col29 `n_fa`・col45 `host_us_fa`・col53 `row_kind`）。FA の中身（kernel/shape）は皆無 — probe 仕様は `probe_spec.md`。
- window 端の部分 round 汚染 ≤~9 rows/arm（~0.2%、§4 の注記）。

## 6. ceiling 锚（result-007 §13・sha `fb04e3d4…`）

`ceiling=(span_base−span_arm)/span_base`、median-primary、census-ON matched、実装 overhead 不入れ（実節約 ≤ ceiling）。**fa med: short 5.15% / 40k 37.71% / 108k 60.19%**（B60≈A770、感度〔±.0x〕）。FA 以外に 5% ゲート残なし。→ S8 の測定設計はこの ceiling と比較可能な**同一 span 定義**（§5）を維持すること。raw: `S7-06/analysis/ceiling_w3.txt`・`S7-07/analysis/ceiling_w4.txt`。

## 7. S8 での使い道マトリクス

| S8 の作業 | 再利用する節 | 新規採取が要る点 |
|---|---|---|
| S8-02 probe 実装・ビルド | §1 census-block（パッチ元）・§5 の 53 列定義 | 追加列 54–64（`probe_spec.md`） |
| S8-03 発火実測窓 | §5 round 定義（同一性維持）・§4 r（PROXY 注記） | probe 列の実測。`GGML_SYCL_MKL_FA_DEBUG=1` 併用可（診断のみ） |
| 削減効果の見積り（before/after） | §2 F slice・§3 busy/gap・§6 ceiling | after 側の再実測（ceiling 方式同一） |
| A770 非対称の追跡 | §2 の A770>B60 全 arm 一致 | probe branch 列で VEC/TILE/sg8 を確定 |
