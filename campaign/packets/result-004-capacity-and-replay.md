# パケット004 結果: 容量の残り特定（reserve ctx 切片）と session replay の定常化

- 実行: 2026-12-16（S4-10 確定）/ 前提シート v1（版一致。packet-004 L3「前提シート v1（記録補完済み）」
  == シート L3 `版: v1`。硬ゲート1 通過・§7-0）
- **S4-11（2026-12-17）: オーナー発注の追加計測を実施**（§6-1② の 2 本: ub→0 級 load 腕 / `-c 131072`
  load+probe 腕）。bundle `logs/packet-004/S4-11/`（rc=0・guards 4 時点 green・R1 非発火）。S4-01〜S4-10 の
  結論は不変のまま、**括弧と F-02 の射程が実測束に更新された**（§3 Gate 1 幅更新・§4-2/3・§8 L2/L3/L10）。
- 対象: 作業 ref `campaign-2026-12` @ `5b9d26fc6` 上の実測系列 S4-01〜S4-08 と反証 S4-09、確定 S4-10、
  オーダー済み追加計測 S4-11。
  製品差分は**ログのみ patch を作業ブランチに保持**（未 merge・§1）。merge・push・tag・本番 restart はオーナーのみ
- 方法: S4-10 は GPU ゼロ・Arc 機非接触・新規 run ゼロ。引用数値はすべてコミット済み pinned bundle から
  本ステップで再抽出（コマンド §7。実行済み・乖離ゼロ）。S4-08（Test・ゲート検証 **pass 3/3**・commit `453c903c7`）
  と S4-09（Challenge・反証・原文は `.workflow_doc/20_challenge.md`）の所見を織り込んで確定させた。
  既存証跡（S4-01〜S4-08・前世代）には一切触れていない（append-only。訂正は本結果 §4 に射程として置く）。
  **前提シートは書かない**（オーナーのみ）。シートへの指摘は §6-3 に置く。
- 本番 llama-server は全 GPU run（S4-03・S4-07）の guards で inactive を実測（R1 非発火・停止条件非発火）。

---

## 1. 差分

**本番系（`campaign-2026-12`）の製品コード差分はなし。差分は作業ブランチに保持したログのみ patch 1 件**。

- patch: ブランチ `p004-capacity` @ commit `0adf435ae`（起点 `5b9d26fc6`）。`src/llama-context.cpp` のみ
  **+37/−0**。env `LLAMA_RESERVE_TENSOR_LOG`（**既定 OFF**・未設定ならログ出力ゼロ）設定時のみ
  `sched_reserve()` の割当完了**後**にノード毎 `name/op/ne/nbytes` を key=value 1 行で出力（読み取りのみ・
  割当順序・サイズ・API 呼び出しの変更ゼロ＝R3 対応。public accessor のみ使用）。S4-02 CodeReview **PASS**
  （挙動変更ゼロ・機械可読・本番起動引数/env 非接触）。diff 全文は `logs/packet-004/S4-01/p004-reserve-log.patch`。
- **merge しない**（統合はオーナー裁定・§6-1①）。patch ビルド p004log（bin sha `47e6b477…b8c554`・
  `--version` build 12963 commit `0adf435ae`）で作業1 の実測を完了済み。
- 本番系の純度（§7-0 で再確認）: `git diff --name-only 5b9d26fc6..campaign-2026-12` は **120/120 ファイルが
  `campaign/` 配下**（製品範囲 0）。`431b7ccf4..5b9d26fc6` の製品範囲が空であること（D4・作業2 が bafter
  `3321b51e…` を再利用できる根拠）は S4-01 で実測済み（`0 バイト証拠`）。

## 2. 実測ログの所在（索引。S4-10 は新規ログを作らず・S4-11 はオーナー発注分のみ Append）

`campaign/packets/logs/packet-004/`（すべて `campaign-2026-12` にコミット済み・各ディレクトリに
`EVIDENCE_SHA256.txt`。S4-08 の repro で S4-03/04/05/07 の manifest **不一致 0 行**を再確認済み）:

| 目录 | commit | 中身 |
|---|---|---|
| `S4-01/` | `66937dca2` | 作業ブランチ切断記録・`p004-reserve-log.patch`（+37/−0）・p004log フルビルド exit 0（240s・JIT・SERVER=ON）・bin sha・R4 再確認（nest clone HEAD/bbase/bafter 非変更）・`431b7ccf4..5b9d26fc6` 製品範囲空の証拠 |
| `S4-03/` | `55a618bba` | GPU 系列 A: A/B 腕（probe・slope・**本番形状のまま**）＋ C/D 腕（`-lv 4` load 専用・内訳 8,497 ノード/arm TSV・機械可読）、`slope_check.txt`（乖離 +0.0004/+0.0003 とシート比 −25.53/−36.37 の両生記録）、guards 7 時点、assert/UR 0×4 腕、indexer KV・sel-mask・score の所在（`tensor_locations.txt`） |
| `S4-04/` | `31e205ebd` | 帰属分析 `report.md` ＋ `analyze_s404.py`（再実行で `analysis_output.txt` と**バイト一致**・S4-08 repro G1.1）＋削減可否・工数見積（実装なし） |
| `S4-05/` | `da8c3daed` | replay 定常化ハーネス `run-p004-replay.sh`（sha `e7640305…`・v3.1 正本 `b1fea582…` との diff 11 hunk=R0〜R6 文書化済み）＋ orch（`0b5fc4d7…`）。session 機構 argv は正本と**バイト同一**（fake-binary プロブ 45 語）、TOTAL_SESSION 機械可読行のインターフェース契約、local/Arc selftest PASS |
| `S4-07/` | `a9d34d124` | replay 2 回 run bundle: conditions（arm/date/run-id 差のみ）・requests/acceptance（mean len 含む）・checkpoint イベント・TOTAL_SESSION・gate3 INFO・出力 sha raw・guards 4 時点・MARKER ダミー開示（run 証拠ゼロ明記） |
| `S4-08/` | `453c903c7` | ゲート検証 `gate-verification.md`（**pass 3/3・不能なし**）＋ `repro_s408.sh`（96 PASS/0 FAIL・決定論的。本ステップで再実測 §7-1） |
| `S4-11/` | （本 commit） | オーダー済み追加計測（2026-12-17・rc=0）: 腕 E ub=1 → **load 時 assert で不可能**（raw 保持）→ ub=128 breakdown・腕 F `-c 131072` load+probe。`report.md`＋`analyze_s411.py`（オフライン再導出・`analysis_output.txt`）。guards 4 時点・pre_audit・bin sha 前後再実測 |
| `S4-12/` | （本 commit） | patch ズレ修正（オーナー指摘 2026-12-16＝S4-02 F-01 の根本修正・merge 前）: `p004-capacity` 上に追記のみの新コミットで env を**非空値のときのみ有効**（空文字=OFF・コメントどおり）＋ p004log クリーン再ビルド（新 arm sha=libllama.so・`--version`=修正後コミット・llama-server/libggml-sycl はビット一致）。述部ロジック 3 ケース実測（unset/空→OFF・"1"→ON）。**本結果の実測系列（S4-03/07/11）は `0adf435ae` ビルドに紐づく記録のまま非書き換え。以後のビルドは修正後コミット**（arm 同一性は `--version` と libllama sha で記録—報告 §4） |
| （S4-14） | — | §6-1③ の締結記録（オーナー裁定 2026-12-17・セッション内を転記）。文書更新のみで新規ログ・GPU なし。裁定の逐語引用と締結の内容は §6-1③ に置く |
| （S4-09） | — | 反証原文は `.workflow_doc/20_challenge.md`（Row が逐語転記・launch #35）。`logs/` 配下でないため本表は索引のみ |

## 3. ゲート判定（packet-004 の 3 項目 + 停止条件 + 硬ゲート1）— 最終状態

**3 項目すべて PASS・不能項目なし**（S4-08 の独立再抽出と本ステップの repro 再実測の乖離ゼロ。
以下は S4-09（High 2 件）の射程限定を反映した最終状態で書く）。

### Gate 1 作業1: 未説明分の割り当て元 — **PASS**（「特定」＋ R2 の数値区間・射程つき）

- **提出された答え**: 未説明 **5.70–5.90 KiB/token**（LSQ 再導出 5.70・シート ~5.9 は同系の丸め経緯）は
  **compute buffer（graph reserve）の ctx 切片**（ub→0 外挿切片）であり、**追加の割り当て源は存在しない**。
  機構をファイル/関数で名指し: `src/models/qwen35.cpp` の **QSA sel/pool 経路**（`build_qsa_sel` 定義 **:527**、
  `build_attn_qsa` 定義 :673。旧 report の :462 は呼出箇所 — S4-09 F-06#5 の訂正を本結果に反映）。
  実体アンカー: `GET_ROWS ne=[128,262144]`×16 層（idx-K 全量読下し）＋ pool チェーン `ne=[…,65536(=n_ctx/4)]`
  ＋ `TOP_K_MASK ne=[262144,ub]`（ub 比例側の主内容）。TSV で ub 比 1.0 の ctx 次元ノードとして再現
  （repro G1.5: GET_ROWS 16 本・TOP_K_MASK 16 ノード）。
- **幅（ゲート文言の「どこまで絞れたか」の数値。S4-10 時点の状態で、S4-11 実測後は次 bullet が先行）**:
  区間 **[4.21, 8.43] KiB/token** ∋ 5.70–5.90。
  下端 = cb(2048)=3,245.12 / cb(512)=1,620.12 MiB の ub 2 点線形外挿切片 1,078.45 MiB（= meta **max-slice**
  意味論）、上端 = 2 スライス同量仮定（×2）。
- **幅の更新（S4-11 実測束・2026-12-17・オーナー裁定 §6-1②）**: 区間 **[4.19, 4.88] KiB/token**。
  下端 = **ub 3 点（128/512/2048）LSQ 切片 1,073.12 MiB（SE 4.20・df=1）= 4.1919**。cb(128)=1,205.87 の
  2 点線からの偏差は **−8.00 MiB（−0.66%）**で**線形前提は成立**（F-01 の非線形仮疑は −8 MiB 以内に解消。
  ub=1 は本番起動経路で `GGML_ASSERT(n_ubatch > n_keep_tail)`〔`src/llama-batch.cpp:764`・warmup split 経路〕と
  衝突し実行不能〔raw 保持〕→ オーナー裁定どおり ub=128 を第 3 点とした）。上端 = ×2 仮定を**実測束に置換**:
  ub=2048 固定の L0 loaded 差分（262k−131k）7,162.58 − 名指し KV 差分 3,872.00（rotation 4.25+4.00・SWA 45.00・
  RS 163.20・SYCL0 cb 274.90・model は両 ctx 同一値と実測）= ctx スケーリング reserve の device 物理
  **3,290.58 MiB = max-slice ctx 内容 2,827.76 の 1.164×**。2 スライス同量（2×=5,655.52）は 2,365 MiB 不足で
  **棄却**（跨 run ノイズは 0.02/0.84 MiB オーダー）。ub128↔ub2048 で ctx 次元ノード 26 キーがバイト同一
  （名目 43,320.90 MiB・相違は ub 結合 2 キーのみ）— 帰属機構の根拠は保全。**ただし 5.70–5.90 は本リグ実測
  上端の外に出た**（差 ≥0.82 KiB/token）→「数値区間の包含」は書けなくなった。機構帰属（追加割当源を要請せず）は
  不変。シート側値は単体 B60 計器（直接比較禁止・F-01 原注記）で、締結は §6-1③ のオーナー判断に昇格。
  cb の ctx 比は 0.5643 ≠ 0.5（cb に ctx 非依存部 417.36 MiB@ub2048）で ctx 2 点線形は未分離 — 上端はその推定。
- **判定文の形（S4-09 必須注記①・F-01 High）**: 「5.70–5.90 は在 reserve 機構（名指し済み）の量括弧
  [4.21, 8.43] と**整合**し、**追加源を要請しない**」までを書く。**「残差 0.00」とは書かない** —
  括弧は 2× 幅で両端が別測定量（下=max-slice 切片／上=2 計上仮定）、シート側 5.70–5.90 は**単体 B60** の実測由来で
  本計器（2-GPU リグ）と異なる、切片は ub 2 点の線形外挿（非線形と区別不能）。どちらの端が単体 B60 に対応するかの
  裁定は実験でなく修辞（厳密化には ub=1 級 load 腕 1 本が必要 → §6-1②の追加計測助言。**S4-11 で実施済み・
  結果は上の幅更新**）。
- **教訓（F-04・使いどころ注記つき）**: `Meta() … buffer size` INFO は**和でなく max-slice**
  （KV: 4,160.00 MiB = max スライス、物理全量 6,656.00 MiB）。S4-04 の突合表は全量側（26.00）と max-slice 側（4.21）の
  2 意味論を混在しており、結論は括弧の広さで吸収されるが、**同じ表を真似る次パケットは各行がどちらの意味論か書くこと**
  （本結果 §8 L9・§6-3）。
- **簿記訂正（ゲート不変）**: §3 突合表「合成 34.53–38.74」は rotation 0.0322 の二重計上で再計算不能。
  正しい値は **34.49–38.71**（§7-4 で再計算実測）。C=35.95 は両区間に所属し判定不変。**10 行判定には流用しない**（S4-08 申し送り）。

### Gate 2 作業2: replay 再実行可能・条件ヘッダ・raw — **PASS**（「再実行可能（toolchain）」とだけ判定）

- **2 回完走**: rc=0×2。TOTAL_SESSION **719.493 s / 718.087 s**（n_requests=4。機械可読行
  `^TOTAL_SESSION wall_s=([0-9.]+) n_requests=([0-9]+)$`・以後の packet のゲートに組み込める器。
  24 分 53 秒で完走・見積 35–50 分より速い=warm cache）。内容構成 = 初期 prefill 61,961 tok → 追記 prefill×3 →
  decode（各 step）→ checkpoint（設定 argv 実在＋イベント raw 1 行/腕）。
- **条件ヘッダ**: r1 vs r2 の diff は arm/date/run-id の 3 箇所のみ。env **8 変数**（`ZES_ENABLE_SYSMAN=1` 含む・
  機械計数 8）。`build_mode=JIT (owner-confirmed 2026-12-16)`。fixture sha 4/4 が S-05 コミット済みバイトと一致。
- **raw 完備**: acceptance/mean len 4 行/腕（例 r1 step0 0.63846/83/130/2.89）・requests.jsonl 4 行/腕
  （content_sha 含む）・checkpoint イベント・post_check「raw齐」×2（機構側宣言）。
- **冪等（再実行可能）**: `supersede()` 実装＋発火実証 2 行。**ただし両方とも MARKER ダミーによる人工発火**
  （「Contains NO run evidence」・開示済み・S4-09 必須注記⑤/F-07）。証拠の強度は「dir があっても衝突せず旧証跡は
  保持される（追記汚染なし・n_requests=4 が各走で成立）」まで。**CR-01（同一 UTC 秒のネスト mv）は 12 分 37 秒差で未検証**。
- **射程（S4-09 必須注記④・F-05 Medium）**: 判定は **「再実行可能（toolchain）」であり「再現可能」ではない**。
  出力 sha は step1/2 一致・**step0(62k)/step3 相違**（`bbdc4739…`/`ca3ec80b…`・`bbcb3832…`/`f95bc86d…`）だが、
  相違値は**すべて packet-003 既知非決定性の値プール内の再出現（新値ゼロ。r2 step3 = S-09 再現値と同一）**。
  n=2・同一ホスト・連続 window で「再現」は語れない。sha は raw 記録のみ（D5）。
- **器の限界（D5 の含意・将来の誤読防止）**: ≥62k fixture では出力 sha の非決定性が**任意の出力回帰を吸収する**
  （信号＝ノイズ）。この器は**≥62k 経路の出力回帰を検出する能力がゼロ**であり、「sha 相違は raw 記録済み・ゲート PASS」
  を「出力を確認済み」と読まない。回帰検出は step1/2（決定性側）か別計器の役目。**gate3 −0.20%（limit +2.0%）は
  単一ペアの初期較正点であって分散較正ではない**。器を将来ハードゲートにするなら「1 回 fail では決めない（再測規則）」を先に決める。

### Gate 3 硬ゲート3: 測定条件 = 本番形状 — **PASS**（逸脱は observability/no-op のみ・列挙数え）

- 照合対象 6 conditions（A/B=vram ub2048/ub512、C/D=breakdown ub2048/ub512、replay r1/r2）で形状項目
  （モデル/drafter ownhead/`-ctk q8_0 -ctv q4_0`/`-sm tensor -ts 6,4`/`-b 4096`/`-np 1`/ctx 262144/
  `--ctx-checkpoints 4 --checkpoint-min-step 8192`/DFlash 行/env 8 変数機械計数/JIT）を**機械照合一致**（repro G3-* 全 PASS）。
- **逸脱の数え上げ**（S4-09 F-06#4・S4-08 §2.3 の裁定どおり「単一逸脱」とは数えない）:
  1. **`-lv 4`（C/D 腕のみ・S4-03 逸脱 B）**: observability-only。**適合と裁定**（既定 verbosity 3 では内訳ログが
     物理的に出ない機構実測 A/B 0 件 vs C/D 8,497 行。ログ閾値のみ・割当経路ゼロ diff。C/D は load 専用で推論なし。
     **slope/R3 証拠の A/B 腕は本番形状のまま**で逸脱が判定証拠に無汚染）。
  2. **`-mg 0` の argv 省略（全腕）**: main_gpu 既定 0 と同値の**挙動 no-op**（conditions notes に名指し済み）だが
     argv レベルでは本番からの差分。
  3. **`LLAMA_RESERVE_TENSOR_LOG=1`（A〜D）**: patch の observability env（既定 OFF）。
  4. ub512 腕（B・D）は逸脱でなく**計画 D7 が承認した 2 点設計**（conditions に名指し）。
- ビルド: A〜D = p004log（patch ビルド・作業1 の設計上必須）、replay = bafter-p003 `3321b51e…`（D4 照合 2 回・ドリフトなし）。
- **無摂動・ZES の anchor（S4-09 必須注記③・F-03）**: 実質根拠は**サンプル表** — 同製品 after 腕比 8 サンプル
  **±12 KiB**・`-lv 4` 腕 vs A/B の load 監査 **−4/+8 KiB** で実測ゼロ。slope +0.0004/+0.0003（同計器 bbase 比・
  閾値 1.0 で R3 非発火）は**補助証拠のみ** — slope 計器は**レベルシフトに盲目**の実例を bbase 自身が見せる
  （bbase loaded レベル −2,489 MiB は fused TOP_K_MASK の製品差で slope 不変）。**ZES（env 8 目）の割り当て影響
  ゼロは patch との結合観測**（単独寄与の分離は S4-02 の割当経路ゼロ diff レビューを認めて初めて可）。
  本番形状（明示 `-c 262144`）で `llama_params_fit` 経由の割り当て変化が起きなかった消極的実証として packet-003 F-10 への回答になる。
- **逸脱 A（S4-03・R3 照合対象を同計器 bbase に解決）は承認**（S4-08 §2.4・S4-09 §0）: シート 3 値 42.6/39.7/37.4 は
  単体 B60 判別計器で絶対比較不可（S-05 README:53-55 裁定）。同計器 bbase は独立バイナリの実測で摂動検出器を弱めていない。
  両読みの乖離は `slope_check.txt` に生記録済み（発火判定は同計器比のみ・非発火）。

### 停止条件と硬ゲート1

| 項目 | 判定 | 根拠 |
|---|---|---|
| 正確性がずれたら止める | **非発火**。出力の破損なし（assert/abort 0・A/B probe content_sha が S-05 ワークロードと一致・replay の相違 sha は既知非決定性プール内で新値ゼロ） | S4-03 §②④・`output_sha_compare.txt`・repro |
| 前提ドリフトを見つけたら止める | **新規なし**。v3.1 テンプレの build_mode/env 追随更新は計画観察どおり（ドリフトでなくシート v1 記録補完への追随） | S4-05 §4・plan Planning Notes |
| 実測窓は owner 判断 | 依頼発生なし（R1: 全 guards green・本番 inactive） | S4-03 §①・S4-07 §① |
| 硬ゲート1（版一致） | **一致**（packet-004 L3 == シート `版: v1`） | §7-0 |

## 4. 判定の読み方（原文は append-only 非変更。本結果が射程の正本）

1. **「合成 34.53–38.74」（S4-04 §3 突合表）は流用しない**。rotation 0.0322 の二重計上で再計算不能な値。
   正しい値は **34.49–38.71**（§7-4。判定不変・S4-08 §4 F-06#2）。
2. **「残差 0.00」「in-reserve 全量」（S4-04 §1/§3）をそのまま引用しない**: 「括弧と整合・追加源を要請しない」と
   読む（括弧 2× 幅・両端別意味論・**2-GPU リグの max-slice**。シート値は単体 B60 由来）。**S4-11 後は括弧が
   実測束 [4.19, 4.88] に更新され**、「5.70–5.90 ∈ 括弧」の数値包含は成り立たない（§3 Gate 1 幅更新・§6-1③）。
   読む文は「機構は名指し済み・本リグで追加割当源を要請せず」に置き換える。
3. **「out-of-reserve = 0.00」は load 時に限る**（S4-09 F-02 High・必須注記②）。初回推論の段差
   **735–1,161 MiB**（ub512/ub2048・§7-3 で自前再計算）は cb 割当外で観測された**未帰属の device 増分**で、
   **bbase（別バイナリ・別日）にも同型で patch 非由来**。S4-04 の「初回推論段差の 92.9% = 切片の実体化」は
   **ub512 反例（734.69 < 1,078.45）で成立せず本結果は採用しない**（段差は 592 MiB 定数 + ub 線形的性格）。
   定数項の ctx 依存性は S4-11（`-c 131072` 腕）で**実測済み**: ctx 半分で段差 1,119.75 MiB = 262k 値 1,161.11 の
   **96.4%**（暗示定数 551.18 = 592.55 の 93.0%・ctx 依存残余 ≤41.36 MiB・第 2 歩 440.25/440.27 一致が跨 run
   ノイズ ≲1 MiB の根拠）。**load 限定アーティファクトではなく定数は ≈ctx 不変** — 限定は**解除でなく確証**で
   据え置き。→「推論時を含む排尽」は書いてはいけない。
   **帰属の本体（reserve 内の ctx 切片・機構 QSA sel/pool）はノード列挙と cb 切片で支持されたまま**。
4. **「単一逸脱」の語は厳密には不正確**（S4-04/S4-03 conditions 文言）。§3 Gate 3 の 4 点列挙が正しい数え
   （`-lv 4`＝C/D のみ と `-mg 0` 省略＝全腕 を並べて数える）。
5. **行番号訂正**（S4-09 F-06#5・S4-08 §4 で `git show` 実測済み）: named source の関数定義は
   `build_qsa_sel` **:527**（正しい）と `build_attn_qsa` **:673**。S4-04 report の :462 は呼出箇所。
6. 表示系の書き込み揺れ（S4-08 §5 観察・判定不変）: S4-03 §④ r2=0.675408 は raw slope.txt の 0.675401 の写り込み
   （0.675408 は bbase 側値）。`analyze_s404.py` の「all values re-derived」申告に対し `unaccounted` はハードコード
   （実 line :93・値 16070/14445 は生ログ Meta 行と独立一致で無害）。

## 5. ハンドオフ対応（S4-08/S4-09 から S4-10 宛ての明示分）

| 申し送り | 対応 |
|---|---|
| S4-08 申し送り: 34.53–38.74 を 10 行判定に載せない | §4-1・§3 Gate 1・**L10**（34.49–38.71 を再計算で置く） |
| S4-08 申し送り: 「残差 0.00」「out-of-reserve 0.00」引用時に max-slice 意味論・2-GPU リグ限定の射程注記 | §3 Gate 1（①）・§3 Gate 3（無摂動）・**L2/L3** |
| S4-09 必須注記①（帰属は「括弧と整合・追加源を要請しない」で書く） | **L2** |
| S4-09 必須注記②（out-of-reserve は load 時限定・92.9% 主張を落とす） | **L3**・§4-3 |
| S4-09 必須注記③（無摂動・ZES はサンプル表 anchor・slope は補助・ZES は結合観測） | **L4**・§3 Gate 3 |
| S4-09 必須注記④（「再実行可能（toolchain）」とだけ。≥62k 回帰は検出不能・gate3 は初期較正点） | **L5/L6** |
| S4-09 必須注記⑤（supersede×2 は MARKER 人工発火・CR-01 未検証） | **L7**・§3 Gate 2 |
| S4-09 F-01/F-02（High 2 件） | L2/L3 に直結（§3 Gate 1・§4-2/3 に原文所在つき） |
| S4-09 F-04（教訓 max-slice＋「各行がどちらの意味論か書く」使いどころ注記） | **L9**・§3 Gate 1 教訓・§6-3 |
| S4-09 F-06 #1〜#5（簿記・再現コマンド・`-mg 0` 数え） | §4-4/§4-6・§3 Gate 3 数え・§7（パスは workspace 実構造に合わせて収録） |
| S4-09 F-07（MARKER 許容・人工発火を判定文に残す） | **L7** |
| S4-09「判定を動かしうる追加計測」助言 | **L10・§6-1②**（オーナー判断事項に昇格 → **S4-11 で実施・結果 L2/L3・新事項 §6-1③**） |
| S4-03 逸脱 A/B・S4-05 逸脱（gate3 単独コマンド化）・S4-07 開示（MARKER） | §3 Gate 3/2・**L8**（すべて正直に列挙・裁定は Test/Review 承認どおり） |
| 削減見積のエスカレーション（R7 裁定が前提・実装本 packet 外） | **L9・§6-2** |
| 前提シートへの指摘（reserve モデルに ctx 切片項が必要） | **L2 末尾・§6-3**（シートはオーナーのみが書ける。本結果を指摘の所在としておく） |

## 6. オーナー判断事項・エスカレーション（判断はオーナー。本結果は事実と選択肢の提示まで）

1. **オーナー判断（回収時に Row 経由で依頼。②は S4-11 で実施済み・残るは ① と新設 ③）**:
   1. **ログ patch の去就**: `p004-capacity` @ `0adf435ae`（挙動不変・+37/−0・env 既定 OFF・S4-02 PASS）を
     本番系に残すか放棄するか。**merge はオーナーのみ**。branch に保持されるだけで Goal は止まっていない。
   2. ~~**S4-09 の追加計測をやるか**~~ → **実施済み（S4-11・2026-12-17・オーナー発注）**:
     ① ub=1 は本番起動経路の assert で不能 → ub=128 で実施。2 点線形は成立（偏差 −8.00 MiB）し 3 点切片
     4.1919 KiB/token。② `-c 131072` で実施。段差は ctx 不変（96.4%）で「out-of-reserve 0.00」の load 限定は
     **解除されず確証**。結果は §3 Gate 1 幅更新・§4-3。
   3. **（S4-11 が生んだ新項目）5.70–5.90 の締結 → 締結済み（2026-12-17・オーナー・セッション内。S4-14 転記）**:
     本リグ実測上端 4.88 < シート側値。ただしシート値は単体 B60
     計器で直接比較禁止（F-01 原注記）。選択肢 (a) 計器差（B60 固有のレベル差は bbase −2,489 MiB の前例あり）と
     して締結、(b) B60 計器で同 patch ビルドの cb 切片測定を追加、(c) 本リグで物理束の残余（3,290.58 − 2,827.76 =
     462.82 MiB・ctx 比 0.5643 の非線形部と跨 run noise の内訳）を再査。**本 packet の結論（機構帰属・gate PASS）と
     は独立** — 切れたのは数値締結の修辞のみ。

     **オーナー裁定（2026-12-17・セッション内。逐語引用）**:
     > "(1) Close the numbers at the current scope — record that the bracket narrowed to [4.19, 4.88] KiB/token and the sheet-side 5.70–5.90 sits outside this rig's upper end; do not pursue the B60-specific difference or the ~463 MiB residual now."

     **締結の内容**: 現状の射程で締結。記録として確定するのは ① 括弧は実測束 **[4.19, 4.88] KiB/token** まで
     狭められたこと、② シート側 **5.70–5.90** は本リグ上端（4.88）の**外**であること（数値包含は書かない。
     差の帰属も断定しない）。**B60 固有差（選択肢 b）と残余 ≈463 MiB（選択肢 c の 462.82 MiB）は今回追及しない** —
     先送りとして明記（否定・棄却ではない。将来再査する場合は選択肢 b/c が起点）。機構帰属・gate PASS・§3 の
     数値は不変。
2. **エスカレーション注記（削減の実装は本 packet 外・S4-04 §6）**: 名指し済み対象（QSA sel/pool の ctx 次元中間
   テンソル — n_pool チェーン分割＋top-k 逐次マージ／f32 中間の f16 化・CONT 除去）の見積は **feasibility 中・
   概ね 1–2 開発週・効果上限 ≤1.5 GiB@262k（ctx 線形）**。**R7（QSA kpool の全キャッシュ再スキャン設計）の
   セマンティクスに触るためオーナー裁定なしには着手不可**（S4-04 は Plan への起案のみ・実装なし）。
3. **前提シートへの指摘（エージェントは書けない。オーナー裁定用の input）**:
   - シート §既知事実の内訳モデル「graph reserve 約 6.5（ub に比例）＋ indexer KV 約 4.25 ＋ 未説明 約 5.9」は、
     **reserve モデルに ctx 切片項が欠けている**（実際は `reserve(ub) = 切片(ctx) + 勾配×ub` で、未説明 5.9 は
     切片項として reserve 内に帰属）。版上げ時の追随候補。
   - 追記候補: 「`Meta() … buffer size` INFO は和でなく max-slice（意味論を表に書く）」（F-04 の教訓）。
4. 既知の非持込み再確認: XMX 3 点（#32728/#32730/#31313）・#34190・W8 展開・≥62k 非再現性の追及は
   本 packet のスコープ外のまま（持ち込みゼロ）。

## 7. 再抽出コマンド（本結果の主な数値。すべてオフライン・GPU 非接触・実行済み）

```bash
# 0) 差分の純度・patch・版一致（workspace ルート）
git diff --name-only 5b9d26fc6..campaign-2026-12 | grep -v '^campaign/' | wc -l   # 0（120/120 campaign）
git diff --stat 5b9d26fc6 p004-capacity                        # src/llama-context.cpp | 37 +（削除 0）
git log --oneline -1 p004-capacity                             # 0adf435ae（merge せず branch 保持のみ）
grep -n '前提シート v1' campaign/packets/packet-004-capacity-and-replay.md | head -1
grep -n '版:' campaign/premise-sheet.md | head -1              # 版: v1

# 1) S4-08 全検証の再実測（読み取りのみ・決定論的）
cd campaign/packets/logs/packet-004/S4-08
bash repro_s408.sh | tail -1                                   # S4-08 REPRO: ALL CHECKS PASS
grep -c '^PASS' repro_output.txt                               # 96（FAIL 0）

# 2) 作業1 の anchor: 区間・named source（訂正後行番号）
grep -E 'ctx-intercept = |interval \[4.21|out-of-reserve ub-independent' ../S4-04/analysis_output.txt
git show 0adf435ae:src/models/qwen35.cpp | grep -n 'build_qsa_sel' | head -3   # :527=定義（:413/:462=呼出箇所）

# 3) F-02 の段差を自前再計算（735–1,161 MiB・ub512 反例）
awk -F'\t' '$2=="loaded"{a=$3} $2=="probe_2048"{printf "%.2f MiB\n", ($3-a)/1048576}' \
  ../S4-03/arc_raw/run/p004log/vram/ub2048/vram_samples.tsv   # 1161.11（切片 1078.45 を超える）
awk -F'\t' '$2=="loaded"{a=$3} $2=="probe_2048"{printf "%.2f MiB\n", ($3-a)/1048576}' \
  ../S4-03/arc_raw/run/p004log/vram/ub512/vram_samples.tsv    # 734.69 < 1078.45 → 92.9% 主張は不成立

# 4) 合成行の訂正（rotation 二重計上の解消。S4-04 表の 34.53–38.74 は不使用）
python3 -c "print(f'{26.00+4.25+0.0322+4.2127:.2f} - {26.00+4.25+0.0322+8.4254:.2f}')"   # 34.49 - 38.71

# 5) 作業2: TOTAL_SESSION / 条件ヘッダ / raw / gate3 / 冪等（人工発火）
grep -h TOTAL_SESSION ../S4-07/arc_raw/replay_r{1,2}/session_summary.txt        # 719.493 / 718.087 n=4
diff ../S4-07/arc_raw/replay_r1/conditions.txt ../S4-07/arc_raw/replay_r2/conditions.txt | grep -c '^[<>]'  # 6 行=3 箇所
grep '^env=' ../S4-07/arc_raw/replay_r1/conditions.txt | tr ' ' '\n' | grep -c '='   # 8
cat ../S4-07/arc_raw/gate3_verdict.txt                         # -0.20% limit +2.0%（INFO のみ・D5）
cat ../S4-07/arc_raw/output_sha_compare.txt                    # step1/2 一致・step0/step3 相違（raw のみ）
grep -c 'superseded previous replay' ../S4-07/arc_raw/S4-07_replay2.out          # 2（MARKER ダミーの人工発火）
head -1 ../S4-07/arc_raw/MARKER-r1-superseded-dummy.txt        # Contains NO run evidence

# 6) 無摂動 anchor（サンプル表・F-03）
cat ../S4-03/arc_raw/slope_check.txt                           # 同計器 bbase 比 +0.0004/+0.0003 と sheet 比を両生記録
grep -hE 'loaded|probe_' ../S4-03/arc_raw/run/p004log/vram/ub*/vram_samples.tsv  # after 腕比 ±12 KiB の突合入力

# 8) S4-11 追加計測（2026-12-17・オーナー発注 §6-1②。以下はオフライン再導出・GPU 非接触）
cd ../S4-11 && python3 analyze_s411.py   # [1] 3 点切片/線形 [2] 131k 段差 [3] 物理束 [4] sanity（analysis_output.txt と比較）
grep -m1 'Meta() compute buffer size' arc_raw/breakdown/f01_ub128/server.log.gz  # 1,205.87 MiB（第 3 点）
grep -m1 'GGML_ASSERT' arc_raw/breakdown/f01_ub1_FAILED/server.log.gz            # n_ubatch > n_keep_tail（ub=1 不能の生証跡）
awk -F'\t' '$2=="loaded"{a=$3} $2=="probe_2048"{printf "%.2f MiB\n",($3-a)/1048576}' \
  arc_raw/run/f02_ctx131k_ub2048/vram_samples.tsv              # 1,119.75（= 262k 値 1,161.11 の 96.4%）
```

---

## 8. 10行判定

1. **差分: 本番系は不変。差分はログのみ patch を作業ブランチに保持**（`p004-capacity` @ `0adf435ae` ＋ S4-12 の追記のみ修正コミット・
   `src/llama-context.cpp` **+42/−0 合計**・env `LLAMA_RESERVE_TENSOR_LOG` 既定 OFF・非空値でのみ有効（ズレは S4-12 で修正）・割当経路ゼロ diff・S4-02 レビュー PASS・実測系列は `0adf435ae` ビルドに紐づく（§2 S4-12 行）・
   **未 merge**〔merge はオーナーのみ・§6-1①〕）。`campaign-2026-12` は基点 `5b9d26fc6` から製品コード 0 ファイル
   （120/120 が `campaign/` 配下・§7-0）。硬ゲート1 版一致（packet-004 == シート `版: v1`）。
2. **作業1 ゲート: PASS（機構帰属）— 未説明は在 reserve の ctx 切片に帰属。数値は S4-11 で実測束
   [4.19, 4.88] KiB/token に更新**（下端 = ub 3 点〔128/512/2048〕LSQ 切片 1,073.12 MiB・SE 4.20。ub 2 点線形の
   前提は cb(128) 偏差 −8.00 MiB で**成立**〔ub=1 は assert で起動経路が不能・ub=128 が下限〕。上端 = 物理実測束:
   ctx スケーリング reserve の device 和 3,290.58 MiB = max-slice ctx 内容の **1.164×**で、旧上界の 2 スライス同量
   仮定 ×2=8.43 は 2,365 MiB 不足で棄却。**2-GPU リグ・max-slice 意味論**）。機構は名指し済み: QSA sel/pool の
   ctx 次元中間テンソル（`qwen35.cpp` `build_qsa_sel` :527・`GET_ROWS ne=[128,262144]`×16＋`n_pool=65536` チェーン・
   ub128↔ub2048 で 26 キー・バイト同一）。**S4-11 後「5.70–5.90 ∈ 括弧」は書けない**（上端 4.88 < 5.70・シート値は
   単体 B60 計器で直接比較禁止 — 締結済み・2026-12-17・§6-1③）。「残差 0.00」も依然書かない。
   **前提シートの reserve モデル（ub 比例）は ctx 切片項が必要** — シートはオーナーのみ書けるため指摘は §6-3 に置く。
3. **ただし「out-of-reserve 0.00」は load 時についてのみ**（F-02）: load の ub 依存増分は cb 2 スライスで全説明
   （3,250.03 = 1,625.00×2・S4-11 の ub=128 第 3 点でも −0.84 MiB で再確認）・網羅排除表（checkpoint=host RAM・
   rope=host・drafter ctx 非依存・RS 定数・CPU 側）は妥当。
   一方**初回推論の段差 735–1,161 MiB は cb 割当外の未帰属増分で、bbase にも在来（patch 非由来・§7-3）**。
   S4-04 の「92.9% = 切片の実体化」は ub512 反例（734.69 < 1,078.45）で**不成立・採用しない**。
   段差の定数項 ≈592 MiB は **S4-11 で ctx 不変と実測**（`-c 131072` で 1,119.75 = 262k 値の 96.4%・ctx 依存残余
   ≤41.36 MiB・第 2 歩 440.25/440.27 一致）— **load 限定は解除でなく確証で据え置き**。推論時を含む「排尽」は書けない。
4. **無摂動・ZES: サンプル表が anchor**。同製品 after 腕比 8 サンプル **±12 KiB**・`-lv 4` 腕比 load 監査
   **−4/+8 KiB** で実測ゼロ。slope +0.0004/+0.0003（同計器 bbase 比・R3 非発火）は**補助のみ**
   （slope はレベルシフト盲目: bbase の −2,489 MiB は製品差で slope 不変の実例）。**ZES の割り当て影響ゼロは
   patch との結合観測**で、単独分離には S4-02 のゼロ diff レビューが必要。逸脱 A（R3 照合=同計器 bbase）は承認済み。
5. **作業2 ゲート: PASS — replay は「再実行可能（toolchain）」とだけ判定する**（2 回完走 rc=0×2・
   TOTAL_SESSION **719.493/718.087 s** n=4 機械可読・conditions 一致=arm/date/run-id のみ・env 8 変数機械計数・
   raw 完備〔acceptance/mean len・checkpoint・fixture 4/4==S-05〕）。**「再現可能」とは書かない**（n=2・同一ホスト・
   連続 window）。step0(62k)/step3 の sha 相違は既知非決定性値プールの再出現（新値ゼロ・r2 step3=S-09 と同一値）で
   作業2 の不成立ではない（D5/R5）。
6. **器の射程: ≥62k 経路の出力回帰はこの replay では検出不能**（sha 非決定性が任意の回帰を吸収する。D5 の含意）。
   将来「sha 相違=raw 記録済み・ゲート PASS」を「出力確認済み」と誤読しない。**回帰検出は step1/2（決定性側）か
   別計器**。**gate3 −0.20%（limit +2.0%）は初期較正点で分散較正でない** — ハードゲート化には再測規則が先。
7. **冪等（supersede）×2 は MARKER ダミーによる人工発火**（「Contains NO run evidence」・開示済み）。
   証拠の強度は「dir があっても衝突せず旧証跡が保持される（追記汚染なし）」までで、**CR-01（同一 UTC 秒のネスト mv）は
   未検証のまま**。
8. **硬ゲート3: PASS — 形状 6/6 機械一致・逸脱は observability/no-op のみ（「単一逸脱」ではなく並べて数える）**:
   ①`-lv 4`（C/D 腕のみ・内訳ログに必須・Test 適合裁定・A/B は本番形状のまま）②`-mg 0` argv 省略（全腕・既定 0 同値の
   挙動 no-op・notes 名指し）③`LLAMA_RESERVE_TENSOR_LOG=1`（observability env）④ub512 腕は D7 設計で逸脱でない。
   S4-05 の gate3 単独コマンド化はレビュー妥当裁定（compare.py 非変更・同一パーサ/許容）。
9. **教訓とエスカレーション**: `Meta() … buffer size` は**和でなく max-slice**（KV 4,160 vs 全量 6,656 MiB）—
   突合表を真似る者は**各行の意味論を書くこと**（F-04）。削減見積（**n_pool チャンク化/f16 化・feasibility 中・
   概ね 1–2 開発週・上限 ≤1.5 GiB@262k**）は **R7（QSA kpool 再スキャン設計）のオーナー裁定が前提**で、
   実装は本 packet 外（§6-2）。
10. **結論: ゲート 3 項目すべて PASS（S4-08 の独立再抽出 verdict=pass を本ステップで `repro_s408.sh` 96 PASS/0 FAIL
    として再実測・乖離ゼロ。不能なし・停止条件非発火・新規前提ドリフトなし）**。S4-04 の合成 34.53–38.74 は
    rotation 二重計上で流用禁止（正 **34.49–38.71**・判定不変）。**追加計測は実施済み（S4-11・2026-12-17）**:
    括弧は実測束 **[4.19, 4.88]**・段差定数は ctx 不変（load 限定は確証で据え置き）。**次にやること（オーナー判断）**:
    ①ログ patch `0adf435ae` を本番系に残すか放棄か（merge はオーナーのみ）。③は **締結済み**（2026-12-17・§6-1③:
    現状の射程で締結。B60 固有差と残余 462.82 MiB は今回追わない＝先送り）。XMX・#34190・W8・≥62k 非再現性の追及は
    スコープ外のまま。
