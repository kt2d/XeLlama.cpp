# w5_decision — W5（108k ablation）発火の実決定（S9-09c・机上帝会）

- Date: 2026-12-20T23:0xZ. Desk-only: **窓なし・Arc GPU 接触なし・ビルドなし**（dispatch 規律どおり）。
- Tip 確認: `0ca739b67`（S9-09b 証跡）。台帳 3 点（`90_next_actions.md`/`00_project_state.md`/`launches.md`）は
  **読み取りのみ**（無接触）。
- 条件文の正典: `S9-08/analysis/ablation_selection.md` §4 = plan §S9-09「W4 の band 残留 **または**
  108k で share が 5% を跨ぐ／増える兆候がある場合のみ発火」。**発明せず、条件文の各節に忠実に**裁定する。

## 0. 裁定（宣言）

> **FIRE — W5（108k ablation）を発火させる。**

根拠は §2（条件文節ごとの充足）。使用数値はすべて生再計数で再検証済み
（§1）。感度分析でどの基準でも結論不変（§3）。

## 1. 使用数値の生再計数（決定に使う数値はすべて再計算）

証跡: `analysis/determinism_evidence.txt`（sha256・diff 記録）/ `analysis/w5_recount.txt`
（独立再計数。s908/s909b のコード不使用・s704/s706 正典手順を宣言済み定義から再実装・3 実行 diff=0）。

| 数値 | 申告値 | 再計数 | 判定 |
|---|---|---|---|
| W3_d_k108 FA med-span share **dev1**（条件適用の正典基準） | 20.46% | **20.46%** | **MATCH** |
| 同 dev0 | 11.51% | 11.51% | MATCH |
| W2_d_k40 dev1 / dev0（トレンド照合） | 20.32% / 8.40% | 20.32% / 8.40% | MATCH |
| W2_d_short dev1 / dev0（トレンド照合） | 9.65% / 4.87% | 9.65% / 4.87% | MATCH |
| s908_analyze.py 再実行 | — | committed 出力と **diff=0**（sha `9dd38ae7…` 一致） | PASS |
| W4 fa@40k GATE ceiling med（再突合） | 15.23%（sens 15.18/15.17） | s909b_ceiling.py 再実行 **diff=0**（sha `7159fec2…` 一致）。15.23/15.23・sens 15.18/15.17 確認 | MATCH |
| W4 fa@short REF | 5.04%（sens 4.99） | 同上 diff=0 内で 5.04/4.99 確認 | MATCH |
| rounds 健全性（recount 側） | — | 6 腕×2dev すべて rounds==completion−accepted MATCH・cov_ok=True | PASS |

## 2. 条件文の節ごとの充足表

### 節 A「W4 の band 残留」→ **不充足**（GATE 実測は明確に帯の外）

- 「band 残留」の定義は D4/R4 の残留帯 **4 ≤ 値 < 5**（`s908_analyze.py` §6 の BAND-RESIDUAL 宣言・
  ±0.5pp 跨ぎ手順は ablation 対象腕＝GATE に適用、`ablation_selection.md` §4）。
- W4 GATE（fa@40k）実測 ceiling = **15.23% med**（感度 15.18/15.17・±0.5pp 帯は**どこにも掛からない**）。
  15.23 ≫ 5 → 残留どころか明確に上側で解決。**節 A は不充足**（これは W4 が正しく閉じたことを意味し、
  発火条件の否定要因ではない—条件は Disjunction「または」）。

### 節 B「108k で share が 5% を跨ぐ／増える兆候」→ **充足**

- **「5% を跨ぐ」**: 108k FA 残存 share（QMAX=4・census-ON・med-span）= **20.46%（dev1・生再計数）**／
  dev0 **11.51%**。両 device で 5% を明確に超える（跨ぎ成立）。108k 全基準（verify/decode × 2dev ×
  med/mean/sens の 8 基準）の最小でも **9.82%**（=線の 2.0 倍）— どの基準でも成立。
- **「増える」**: トレンド（verify・med-span share）dev0 4.87→8.40→**11.51%**（単調増加）、
  dev1 9.65→20.32→**20.46%**（108k で横ばい〜微増・short 比 +10.80pp）。W4 が加えた実測勾配
  （ceiling short 5.04→40k 15.23%、+10.2pp）と同方向。条件は Disjunction なので跨ぎ単独で充足十分だが、
  増える側も sub-条件として成立。

### 正本の裁定: 生実測 20.46% を条件適用の正本とする

- 条件文が言う「share」は分解表の census-ON share そのものであり、`ablation_selection.md` §4 が
  兆候の根拠として**明示的にこの実測値（20.46%・dev1・census-ON）を指名**している。よって
  **W3 生実測の再計数値が正本**。
- 「over-attribution 補正 ~16%」は U_prod(24.7%)×W4 実測比(≈0.65) から導いた **W5 ceiling 出力の
  予測値**であり、条件評価の基準としては発明（条件文は「share」について述べており「予測 ceiling」について
  述べていない）。**規模見積り（§4 の期待値）の正本**として使用する。
- 感度: §3 のとおり、予測基準に切り替えても結論（fire）は変わらない。

## 3. 感度分析（もう一方の基準でも結論が変わるか）

| 基準 | 値 | 5% を超えるか |
|---|---|---|
| 生実測 med-span share dev1（正本） | 20.46% | YES（4.1x） |
| 生実測 med-span share dev0 | 11.51% | YES（2.3x） |
| 108k 全 8 基準の最小（dev0 mean denominator） | 9.82% | YES（2.0x） |
| over-attribution 補正予測（W5 ceiling の見積り） | ~16% | YES（3.1x） |
| 生 share × 補正比 0.651 | 13.31% | YES（2.7x） |
| 節 A を最大包含読み（fa@short sens 4.99 を「band 残留」とみなす） | — | fire のまま（Disjunction。§3.1 参照） |

- dev1 の med-span share を 5% 未満へ押下に必要な補正比は **0.244**（観測 0.651 のさらに 2.7 分の 1）。
  K4/K6 前例の screen 過大帰属の範囲では到達不能。
- **no-fire に転じる基準は存在しない。**

### 3.1 fa@short MARGINAL（5.04 / sens 4.99）は「band 残留」か → **該当しない**（裁定）

- fa@short は W4 で **reference 腕**として事前宣言済み（`TASK-S9-09b.md` §8-1・`ceiling_w4` §8 status 行:
  「transcribed 5.15 keep remains operative; **no gate**; straddle reading → relay note per PRE_DECLARATION」）。
  band 跨ぎ→stop-and-report 手順は GATE 腕限定で事前スコープ済みで、本決定の dispatch も
  「reference 限定だった旨の読み」との整合を要求している。
- 現行読みは移転された **5.15% keep**（path+acceptance 不変の close reading・result-007 系譜）で、
  5.15 は 5% の上。新実測 5.04 も同方向（keep）で、sens 4.99 のみ帯下——これは result-007 以来既知の
  「MARGINAL 縁」の再現であり、**W4 が新たに生ませた band 残留ではない**。
- 仮に最大包含読み（sens 4.99 を残留とみなす）を採っても、条件は Disjunction なので
  **結論は fire のまま**（moot）。よって感度なし。

## 4. FIRE の場合 — W5 run 表要求・窓見積り・エンベロープ

### 4.1 計器（確認済み・窓追加実装ゼロ）

- 計器は**同一 `p009-ablate@98dc8b9aed54`**（parent `2449a2a23`=p009-probe、NEVER MERGE、Arc-only、
  CR-S9-09C PASS）。108k は**新しいコードを一切要求しない**: 計器の mask は `P009_ABLATE=fa` のみで
  ctx 非依存（W4 で short/40k を同一 bin で実行済み・JIT delta ゼロ）。skip サイト・B1 アーム・
  interlock（census-ON 必須・P007_*/P009_SKIP tripwire）はすべて ctx 不変。
- 必要なのは**ラッパの運搬定数だけ**（実装ではない）: `FIX108=$P002/p007-run/fixtures/s701-108k.txt`
  （fixture sha `a2324a90c3bb…72ebcd02`）と D2 canon `SHA_BASE_K108=a2433232ff18aa7c…f3df72`、
  `ASK_CAP_K108`。出典は `S9-07/scripts/s907_lib.sh` L36–37/49 に実在（W3 で使用済み）。bin は同一なので
  窓頭・窓尾の 5-sha 再ハッシュ一致が身元証明（W4 と同一表: `3a4266ff…`/`c5a7e9eb…`/`c7b7508a…`/
  `e9e8ebd4…`/`f7cc82b0…62e85`）。

### 4.2 W5 run 表要求（108k・fa ablate・base matched）

| # | run | mode | fixture | env | 役割 |
|---|---|---|---|---|---|
| 1 | `W5_b_k108` | base（env9+census ON・P009_* 無指定） | s701-108k.txt（npred=32） | `GGML_SYCL_GRAPH_CENSUS=<new path>`（53-col） | D2 canon HARD MATCH（`a2433232…`）＋ヘッダ canon53 バイト一致＋matched base |
| 2 | `W5_fa_k108` | abl（env9+census ON+`P009_ABLATE=fa`） | 同上 | 59-col armed | PRIMARY GATE 腕（fa@108k ceiling）。出力は設計上 INVALID（greedy record only） |

- ceiling = (med_base − med_fa)/med_base・**同一窓内 matched census-ON**・per-device（絶対合算しない）・
  median primary・drop-first-span 感度併記 — **算法は s706/s909b verbatim**（W4 と直接比較可能）。
- 発火監査は W4 と同一 AND 式を in-run で再計算（mask=32∧abl_skip_fa>0 ≧1 行・pre-B1 skip 0・
  first idx 行 target/seq≥12・cov_gap=0・foreign skip 0・banner 1＝corroboration）。
- **OFF 腕は不要**（inertness は同一 bin で W4 で閉済み・コード不変のため移転有効）。
- band 跨ぎ（GATE の ±0.5pp）手順は W4 同様: 該当時停止→セッション内報告→オーナー待ち。
  期待される居場所: ceiling **~15–16% 領域**（W4 実測勾配 15.23@40k・補正予測 ~16%）— 5% から遠い。
- ask cap 宣言: `ASK_CAP_K108=1200`（観測 ask 1007 s＋マージン）・LOAD cap 720 s 継承（実測 15–17 s）。

### 4.3 予想 wall time・最長無音・エンベロープ残余

- 根拠実測: W3_d_k108 base ask **1007 s**（arm 端到端 1030 s・LOAD 15–17 s。prefill 1004.6 s が支配で
  ablate 腕も pre-B1 非スキップにより prefill 不変—40k で ablate≦base だった W4 パターンと同機構）。
- **予想 window occupancy: 35–55 分（plan の帯をそのまま申告）。証拠ベースの中心見積り ~37–41 分**
  （2 腕 × ~17.2 分 + pre/post・arm 間 ~2–3 分）。JIT 事前 warm 腕の緊急時追加（+~12 分）でも ≤55 の内側。
- **最長無音 ~17 分**（腕あたり ask ~1007–1012 s。cap 1200 s で頭打ち。monitor 30 s ポーラーで
  証跡上の epoch gap は有界）。plan 申告（35–55 分・~17 分）と一致。
- エンベロープ: 累計 **~142.8 分**（W1 ~46 + W2 18.4 + W3 ~62.2 + W4 16.2。台帳回収値）に
  W5 条件部 +35–55 を加えると **177.8–197.8 分**。
  **条件部を満額使っても 197.8 ≤ 200（固定エンベロープ上限）— 200 を超えない。**
  承認済みの最大 255（115–200 固定＋条件部）には reached しない（発火が追加承認を要求しないことを明示）。
  予想着地 ~180/115–200。

## 5. 逸脱・開示

- なし。窓不使用・Arc 接触なし・ビルドなし・台帳 3 点読み取りのみ。全読みはコミット済み local 証跡束
  （Arc からの取得不要だった）。
- 再実行決定性: s908 ×2・s909b ×1・recount ×3、すべて diff=0（`analysis/determinism_evidence.txt`）。
- 注意（非逸脱）: recount スクリプトのロバスト性表示行を初版で 6 腕全体に取っていた（無関係な short の
  mean 4.37% を最小として表示）ため、108k 家族にスコープして確定版をコミット（数値自体は最初から
  全行正しく、決定に used した 20.46% は両版で同一）。

## 6. 移転先への引継ぎ行（机の転記用・台帳へはこのセッションから書き込まない）

`S9-09c DONE 2026-12-20T23:1xZ: W5 発火 FIRE — 条件節B充足（108k FA med-span share 生再計数 20.46% dev1
/11.51% dev0、108k 全 8 基準最小 9.82% >5%。節A「band 残留」は GATE 15.23% 明確超で不充足・fa@short
5.04/sens4.99 は reference 限定・現行読み 5.15 keep 移転のため該当せず（最大包含読みでも Disjunction で
moot）。条件適用の正本=W3 生実測（~16% 補正予測は規模見積り用の正本・全基準で感度なし）。W5 run 表=
W5_b_k108+W5_fa_k108（108k・fa ablate・base matched・計器 p009-ablate@98dc8b9aed54 変更ゼロ／ラッパ運搬
のみ）・予想着手 35–55 分（中心 ~37–41）・最長無音 ~17 分・累計 142.8+55=197.8 ≤ 200。決定書
S9-09c/w5_decision.md・証跡 recount diff=0・commit <SHA>, push 無。→ TASK-S9-09c.md`
