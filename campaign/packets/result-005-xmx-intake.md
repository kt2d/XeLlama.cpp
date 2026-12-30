# パケット005 結果: XMX 取り込み（設計メモ＋stage1〜3 差分＋窓 A 実測）— 現行の本番前提のままでは **NO-GO**

- 実行: 2026-12-17（S5-14 確定）。**文書確定のみ**（GPU ゼロ・ビルドゼロ・Arc 機非接触。引用数値はすべて
  コミット済みの証跡 bundle から再抽出 — コマンド §9。実行済み・乖離ゼロ）。
- 入力 packet: `campaign/packets/packet-005-xmx-intake.md`（成果物=設計メモ＋diff＋実測ログ＋10行判定）。
  前提シート v1（版一致）。測定しだれ・窓構成の正本は設計メモ（§3 索引）。
- **判定: 現行の本番前提のままでは NO-GO**（オーナー裁定 2026-12-17・セッション内。逐語は §7）。
  **窓 B なし・merge なし・本番 restart なし**。製品ブランチ `p005-xmx`=`341a3e925`（4 コミット・**未 merge**）と
  全証跡は保持（ブランチ削除なし）。S5-11/S5-12/S5-13 はオーナーの終了指示により中止（裁定の書き写し:
  "Close packet-005 as NO-GO … No window B"）。
- 本結果は**前提シート・地図・`00_project_state.md` に書かない**（オーナー/Jolly・Row のみ）。シートへ置くべき
  事実は §8 に「シートへ記録すべき事実」として 1 項立てる。本結果の成果物コミット先は `campaign-2026-12` 直接
  （push なし・製品ブランチ非変更）。

---

## 1. 前提の訂正 — packet-005 の前提が誤っていた（production のドリフトではない）

packet-005 は「#31313 を opt-in のまま env（TYPES しだれ）で段階有効化すれば indexer XMX を検証できる」前提だった。
これは**誤り**である。S5-03 が静的に指摘し（`20_challenge.md` §S5-03 F-01）、S5-10 A1 が実測で確定した:

1. **実測（A1 フリー収得・`-lv 4`）**: 本番形状 `-ctk q8_0` のまま 4 腕すべてで indexer KV cache（K-only
   1088.00 MiB・262144 cells・16 層・V=0.00 MiB）の型行が **`K (q8_0)`**（`S5-10/arc_raw/S510_A1_free_capture.out`
   221/223 行帯・A2/A3/A4 の server.log も同一パターン）。
2. **静的チェーン**: `indexer_k` ノードの元テンソル型 = indexer KV cache の K 型 = `-ctk` の値そのもの
   （llama-model.cpp `params.type_k` → `llama_kv_cache` → kpool_access view → get_rows → cb `indexer_k`）。
   **indexer_k は `-ctk` に追従する**。
3. **発火条件**（`341a3e925:lightning-indexer.cpp:559–567`・S5-09 が静的確認）: XMX は
   `k->type ∈ {F32,F16,BF16}` の type_bit（F32=1/F16=2/BF16=4/**それ以外 0**）∧ `n_batch>=8` ∧ TYPES マスク ∧
   `dynamic_precision≠F32` でしか発火しない。**q8_0 は type_bit=0 ⇒ TYPES が何であれ xmx_combo=−1 で不発火**。
  TYPES しだれ（D7 の B 腕）は本番 KV 型で判別力ゼロ（B2〜B5 は「indexer ON・非 XMX」の複製になる）。

**オーナードキュメント裁定（2026-12-17）の性格づけ**: これは**生産のドリフトではなく packet の前提の誤り**
（production indexer_k=q8_0 により #31313 の indexer XMX 経路は本番形状で発火せず、TYPES に判別力なし）。
パケット停止条件「前提ドリフトを見つけたら止めて報告」は A1 実測で発火し、停止報告→裁定で NO-GO 確定となった。
設計メモ ⑨ の自己申告どおり、単一結論（upstream xmx-compat 寄せ・esimd.hpp 張替え）自体は B60 本番 XMX 経路の
forward-sync 争点切断として別途有効だが、動機の「indexer 加速」側が前提ごと成立しなかった。

## 2. 差分（製品ブランチに保持・未 merge）とレビュー所見の運搬

製品差分は作業ブランチ `p005-xmx` @ **`341a3e925`** に保持（基点 = packet-004 merge 後 tip `d957b22e2`。
**merge しない**・§7）。4 コミット・23 ファイル・**+3524/−1055**（`git diff --stat d957b22e2..p005-xmx`）:

| stage | commit | 中味 | ビルド/レビュー |
|---|---|---|---|
| 1 | `e09ad5d12`（`-x` ← `e07f2c6cb` #32728）＋ `d54627ec7`（sg8 mmvq ランチャ退役・追加 0/削除 71） | upstream xmx-compat 寄せ（esimd.hpp 全取り・`xmx-compat.hpp` 新設・バイト同一証拠） | p005s1（build 12978・libllama.so `398088a0…ecb037`）exit 0・S5-05 **pass** |
| 2 | `e2a328591`（`-x` ← `6e782a1e6` #32730） | IQ 系は削除側維持（drop 12／adopt 3 = q4_0・half・bf16）。1 TU 2 幅併存維持・A770 grouped GEMM 実体化消滅なし | p005s2（build 12979・`7d2b269f…4aef`）exit 0・S5-07 **pass**（trait 裁定は D1 範囲と支持） |
| 3 | `341a3e925`（`-x` ← `d6affb538` #31313） | indexer 取り込み。`common.hpp` 和集合（LOCAL-ONLY 5 extern 生存）。opt-in **既定 OFF 不変**（`LIGHTNING_INDEXER=0`/TYPES=7/SHAPES=255 を実測） | p005s3（build 12980・`520106fb…fff30`）exit 0・S5-09 **pass**（D9 非包含 0 件・dry-run sha 4 経路一致） |

**本番で挙動が変わり得るものの射程**（本結果が受け取る副次事項・S5-09 の構造検証による）: env は opt-in 既定 OFF で、
フォールバックは stage2 と同一式・同一 launch 形状（ゲート配下のみが新経路）。**env 既定時の唯一の観測差分は
backend-init INFO 3 行**（CR-07-03）。window A の accuracy both-arms（§4）はこれと整合的に baseline 一致。

レビュー所見の運搬（`40_code_review.md` §S5-07/§S5-05 から、この結果が受け取る項目）:

- **CR-06-01（射程注記・本判定文に反映）**: stage2 の「drop 型 runtime 不変」の射程は **esimd 面・mmvq 主 switch・
  convert テーブル・tests に限定**。auto-merge された `fused-gemm.cpp/hpp` では `fg_visit_type` 8→18 と既定マスク
  `~0` により drop 型 7（Q4_1/Q5_0/Q5_1/Q1_0/Q2_0/MXFP4/NVFP4）の**非 esimd XMX dequant-GEMM 適格性が
  false→true に拡大済み**（本番型では起きないため gate 影響なし。S5-09 で stage3 への追加進行なし確認済）。
- **CR-06-02（docs fork-note 1 行）**: `docs/backend/SYCL.md` の MMID_ESIMD 対象記述は本ブランチ実態（13 型カバー）と
  食い違う。**本ブランチは非変更のまま**なので fork-note は反映未実施（merge が行われる場合の付帯作業としてここに運搬）。
- **CR-05-04 / memo ⑨-a（knob の正式退役）**: 自前 `GGML_SYCL_XMX_SG8` 系（extern 5・env ダンプ）は stage1 で
  実働を失ったが（退役で失った**稼働中**経路はゼロ・F-12）、**knob の正式退役はオーナー判断事項のまま**
  （NO-GO クローズで merge が起きないため、extern 群は保持側にある。判断は §7 の裁定行に紐づく）。
- 後片付け済み事項: Arc 側 scratch `refs/research/p005-*` は役目完了後削除（残 0・S5-04/S5-06/S5-08 記録）。

## 3. 実測ログ・設計メモの所在（索引）

すべて `campaign-2026-12` にコミット済み（各 evidence ディレクトリに `EVIDENCE_SHA256.txt`。append-only）。
設計メモは索引（所在）でよい、というのが S5-14 の受理条件なので本文は置かない:

| 場所 | commit | 中身 |
|---|---|---|
| `logs/packet-005/S5-01/` | `d1dcb05a6` | nest clone 更新・`p005-xmx` 切断・baseline フルビルド（build **12976@`d957b22e2`**・libllama.so `2e06be6a…daa13`）・GPU 2 モジュール実測（level_zero :gpu=2・06:00.0 DG2 + 10:00.0 B60） |
| `logs/packet-005/S5-02/design-memo.md` | `63894e0e0` → 改訂 `ecf240a0c` | 作業1 の正本。**単一結論=upstream xmx-compat へ寄せる（sg8 退役）**・混成正しさ L0–L7・A770 8-wide 腕の定義（D8）・env しだれ・⑦ 腕表・**窓 B 凍結ゲート（memo §⑦）**-⑩ 織り込み対応表（F-01〜F-12 採用 12/不採用 0） |
| `logs/packet-005/S5-04/` | `832296e11` | stage1 cherry-pick＋sg8 退役＋p005s1 ビルド証跡（追加行 577/577 upstream 一致・nm 生存一式） |
| `logs/packet-005/S5-06/` | `af5f16f28` | stage2 cherry-pick＋p005s2 ビルド証跡（drop 12/adopt 3・grouped_gemm 6127・trait link fail 回復記録） |
| `logs/packet-005/S5-08/` | `88046a9a4` | stage3 cherry-pick＋p005s3 ビルド証跡（UNION 4 ブロック・opt-in 既定不変・D9 0 件） |
| `logs/packet-005/S5-10/` | `a28929b7e` | **窓 A 全実測**: A1 フリー収得（indexer_k=q8_0）・accuracy 4 腕＋比較 3 本・INFO 3 行 probe・replay2 生（r1/r2 の raw 束×2・内訳は report ⑥）・guards 全時点 |
| （S5-03/S5-05/S5-07/S5-09） | — | 反証原文 `20_challenge.md` §S5-03・レビュー原文 `40_code_review.md` §S5-05/07/09（Row 逐語保存・launches 対応行） |
| （S5-11/S5-12/S5-13） | — | **中止**（オーナー裁定・§7）。生成物なし。窓 B の腕設計（memo §⑦ 凍結ゲート後分岐表）は実行されないまま終了 |

## 4. 判定の読み方 — accuracy PASS の射程（non-firing）と混在正しさの射程

**窓 A accuracy: 腕間一致は PASS だが、その意味は「XMX indexer が発火しない状態での退行なし」に限る**
（裁定原文: accuracy の一致は **non-firing PASS** にすぎず、XMX indexer の正確性・速度の証拠ではない）:

- 実測: A1↔A2 / A1↔A3 / A1↔A4 の 3 ペア、id 集合 6（greedy-a/b/c = content_sha256 完全一致
  `c1a52bcedcb2…`/`397f53c79c5c…`/`8b2ffda911cc…` ＋ needle 3 本 = needle_code_found 一致・うち**異常帯
  needle-early-long**（先頭 8192 内 ∧ 総量 >28,672）も一致）で **`[AGREE]` 全数・非一致 0**
  （`S510_compare_A1_A{2,3,4}.out`。S5-10 報告・TASK の計上「7 ids」はアーティファクトで、生データの id 実測は
  6×3 ペア。CR-07-01 と同種の訂正をここに置く）。
- **この一致が担保しないもの**: #31313 の XMX indexer 経路の正確性・速度（§1 のとおり本番 KV 型 q8_0 で
  一度も発火していない。「top-k がずれたら不採用」ゲートも、発火して初めて効くゲートだった）。
  診断腕（`-ctk f16` で発火連結項を通す唯一の構成）はオーナー裁定で**不採**。
- **XMX として実際に検証済みの射程**（stage 連鎖のビルド exit 0・nm 実体化サバイバル・diff レビューまで）:
  **mmvq XMX（B60 arch 述語生存・`mul_mat_vec_q_xmx`=6）、grouped GEMM（NW16/NW8 併存・13 型実体化・
  named nm 過不足なし）、FA sg8（シンボル 48・fattn は 3 stage とも非接触）**の各面と、accuracy both-arms が
  本番形状で走る B60 側の XMX 実働パスの退行なし（design-memo ⑦ A2 行の設計意図）。
- **混在正しさの射程（判定文に明記・受理条件）**: **B60（Xe2 16-wide）= 上記 XMX 面が実検証済。A770（Xe-HPG 8-wide）=
  FA sg8（XMX とは別物・自前 DPAS・稼働中）と非 XMX フォールバックの実検証のみ**。XMX 8-wide の**実行証拠は
  本 packet で取得不可能だったことを名指しする**（F-02: 計画全腕で A770 の XMX 実行は 0 回。機構そのもの —
  per-device combo ゲート・1 TU 2 幅併存・combo 表 idx4/7=Xe-HPG — は静的レビューで正しいが「検証腕が機構を
  試さない」構成だった。能力の実行時锚ですら indexer 試行の内部に閉じていた・F-03）。

## 5. replay baseline（同窓・基準腕のみ。after 腕は不存在）

- 入口は正本 `bash orch_p004_replay.sh replay2` のみ（guards/supersede 迂回なし）。bin = **p005base
  （build 12976@`d957b22e2`・llama-server sha `0971fd38…`・libllama.so `2e06be6a…daa13`）**。
  conditions 条件ヘッダ r1↔r2 正規化一致（arm/date/run-id 差のみ）。S4-07 との差分は bin/bin_sha/notes/date のみ
  （model・kv・引数・env 8 変数はバイト一致）→ D2 同一窓の前提成立。raw 完備（session_summary・requests・
  conditions・acceptance・checkpoint_events・fixture_shas・server.log。n=4/4）。
- **TOTAL_SESSION = 720.560 s（r1）/ 718.803 s（r2）**。gate3 r1↔r2 −0.24%（limit +2.0%・informational）。
  旧世代 719.493/718.087 s と **+0.148% / +0.100%（+0.1% 台）で整合**（世代跨ぎ絶対比較は参考・D2）。
  S4-07 の r1/r2 は orch 設計どおり `*.superseded-*` に退避済み（旧証跡は git に残存）。
- **after 腕（B1）は窓 B 中止により不存在**。session 総時間ゲート（packet ゲート 2）の after↔baseline 判定は
  **実施されずに終了**した。env 既定 OFF 構造上 after の session 時間は baseline 相当と**構造検証上言えるが、
  それは実測ではなく、ゲート PASS とは書かない**（S5-09 の構造検証は §2 の射程まで）。

## 6. probe 教訓 — 「ログに出ない」を証跡に使う前に

窓 A で確定した方法論の事実: **llama-server のログ経路は ggml-init の INFO ブロック（Build with Macros 以下・
backend env ダンプ込み）を構造的に出力しない** — 4 腕（`-lv 4`）＋`-lv 5`/`--log-debug`/`--list-devices`
変種で観測 0 行（report ⑤）。ログパイプライン構築前の ggml 初期化の実行順が原因。opt-in 既定 OFF の挙動証跡（CR-07-03 の INFO 3 行）は
p005s3 自身の libggml をリンクした**デバイス列挙 probe**（バックエンドレジストリ初期化 → libggml-sycl dlopen →
`ggml_check_sycl()` の INFO ブロック。モデル/アロケーション/カーネルなし）で取得した:
`GGML_SYCL_LIGHTNING_INDEXER: 0` / `..._XMX_TYPES: 7` / `..._XMX_SHAPES: 255`（`S510_info3.out`）。

**教訓（次世代への常設）**: 「ログに出ない」を証跡に使う前に、初期化パス直接起動の probe で
**「未実行」と「出力経路欠陥」を区別する**こと（S5-10 report.md ⑤・⑦）。

## 7. オーナー裁定（2026-12-17・セッション内）と再開条件 — 処分の一覧

裁定の要点（書き写し・判定語は原文）:

> 現行の本番前提のままでは packet-005 は **NO-GO** で閉じる。F-01 は生産のドリフトではなく **packet の前提の誤り**
> （production indexer_k=q8_0 により #31313 の indexer XMX 経路は本番形状で発火せず、TYPES に判別力なし）。
> accuracy の一致は **non-firing PASS** にすぎず、XMX indexer の正確性・速度の証拠ではない。replay 数値は baseline のみ。
> **窓 B なし・merge なし・本番 restart なし**。ブランチと証跡は保持。result-005 には (1) 前提の訂正 (2) PASS の
> non-firing 射程 (3) replay baseline (4) ggml-init INFO の probe 教訓を書く。**再開は変更された前提でのみ**
> （indexer key/cache 型の f16 へのデカップリング／q8_0→f16 cast 腕の追加／q8_0 XMX サポート実装のいずれか。
> 各々は別 packet とオーナー承認を要する）。前提シートには indexer_k が `-ctk` に追従し本番で q8_0 であることを記録
> — シート編集自体は保留中の reserve ctx-slice 項とあわせてオーナー/Jolly 側。

裁定の処分を本結果で確定させる:

| 処分 | 状態 |
|---|---|
| 窓 B（S5-11） | **中止**（凍結ゲート条件 1〔A1 の型〕成立後の裁定。「診断腕も採らず窓 B 実行せず」）。B1 の after replay も行わない |
| ゲート検証（S5-12）・反証（S5-13） | **中止**（result-005 が replay baseline を直接引き受ける裁定） |
| merge / push / tag / 本番 restart | **なし**（NO-GO により依頼自体が不発生。待ち記録は Row がクローズ済） |
| 製品ブランチ `p005-xmx`=`341a3e925` | **保持**（削除しない。未 merge）。ビルド資産 p005base/s1/s2/s3・全証跡も保持 |
| 再開条件（いずれか 1 つ以上） | (a) indexer key/cache 型の **f16 へのデカップリング**／(b) **q8_0→f16 cast 腕**の追加／(c) **q8_0 XMX サポート実装**。**各々別 packet＋オーナー承認**を要する（本 packet 内で方向を決めない） |
| knob `GGML_SYCL_XMX_SG8` の正式退役 | **オーナー判断事項として残す**（§2 の CR-05-04 運搬行。本裁定の行に紐づく） |

## 8. シートへ記録すべき事実（シート自体はオーナー/Jolly が書く。本結果は運搬のみ）

- **indexer key/cache の型は `-ctk` に追従する**（静的チェーン `params.type_k`→`llama_kv_cache`→kpool_access
  view→get_rows→cb `indexer_k`）。**本番形状 `-ctk q8_0` では indexer_k = q8_0**（実測: A1 の KV cache 型行
  `K (q8_0)`・4 腕一致・窓 A）。
- 含意: #31313 系の indexer XMX は本番 KV 型で発火しない（type_bit=0・TYPES しだれに判別力なし）。
  XMX-indexer 系の将来案を前提シートに載せる際は、**KV/indexer key 型の前提を明示する**こと（§7 の再開条件
  (a)(b)(c) はいずれもこの型前提を変える話）。
- 編集は保留中の reserve ctx-slice 項とあわせてオーナー/Jolly 側（裁定原文）。

## 9. 再抽出コマンド（すべてオフライン・読み取り専用・実行済み・乖離ゼロ）

```bash
# 前提訂正（A1 実測の indexer KV cache 型行・4 腕共通の同パターンは server.log.gz 215/221/223 行帯）
grep -A2 'creating indexer KV cache' campaign/packets/logs/packet-005/S5-10/arc_raw/S510_A1_free_capture.out

# 発火条件の静的確認（q8_0 は type_bit=0 → xmx_combo=-1。ゲートは lightning-indexer.cpp:559）
git show 341a3e925:ggml/src/ggml-sycl/lightning-indexer.cpp | sed -n '559,567p'

# accuracy 3 ペアの判定行（id 6 × 3 ペア・非一致 0）
grep -E '^\[AGREE\]|^compare' campaign/packets/logs/packet-005/S5-10/arc_raw/S510_compare_A1_A2.out
grep -E '^compare' campaign/packets/logs/packet-005/S5-10/arc_raw/S510_compare_A1_A3.out
grep -E '^compare' campaign/packets/logs/packet-005/S5-10/arc_raw/S510_compare_A1_A4.out

# replay baseline（TOTAL_SESSION 機械可読行）
grep 'TOTAL_SESSION wall_s' campaign/packets/logs/packet-005/S5-10/arc_raw/S510_replay2.out

# opt-in 既定の正例（probe 出力の INFO 3 行）
grep 'GGML_SYCL_LIGHTNING' campaign/packets/logs/packet-005/S5-10/arc_raw/S510_info3.out

# 製品ブランチの差分と未 merge 確認（4 コミット・p005-xmx のみに含まれる）
git log --oneline d957b22e2..p005-xmx
git branch --contains 341a3e925
git diff --stat d957b22e2..p005-xmx | tail -1
```

## 10. 10行判定

1. **判定: 現行の本番前提のままでは packet-005 は NO-GO**（オーナー裁定 2026-12-17・§7 逐語）。
   **窓 B なし・merge なし・本番 restart なし**。製品差分 `p005-xmx`=`341a3e925`（#32728＋sg8 退役→#32730→#31313の
   4 コミット・23 ファイル +3524/−1055・`git branch --contains` = p005-xmx のみ）と全証跡は**保持**（削除・rewind なし）。
2. **前提の訂正（packet 側の誤り・production のドリフトではない）**: 本番形状 `-ctk q8_0` で indexer_k=q8_0 実測
   （A1 `-lv 4` の KV cache 型行 `K (q8_0)`・4 腕一致＋静的チェーン params.type_k→llama_kv_cache→kpool_access→gather）。
   #31313 の indexer XMX は `k->type∈{F32,F16,BF16}` でしか発火せず（q8_0 は type_bit=0）、**TYPES しだれは
   判別力ゼロ**。indexer_k は `-ctk` に追従する（§1。シート記録事項は §8）。
3. **ゲート1（正確性）: non-firing 射程で PASS** — A2/A3/A4↔A1 の greedy sha 一致・needle 3 本一致（異常帯
   needle-early-long 含む）非一致 0。ただしこれは**「XMX indexer が発火しない状態での退行なし」の証拠**であり、
   **XMX indexer の正確性・速度の証拠ではない**（裁定原文）。診断腕（発火の唯一形）は不採。
   「top-k がずれたら不採用」は発火前提のため本番形状では不発のゲートだった。
4. **混在正しさの射程と A770 証拠強度（判定文に明記・受理条件）**: XMX として実検証済みは **mmvq／grouped GEMM／FA 側**
   （stage 連鎖のビルド exit 0・nm 実体化サバイバル・diff レビュー。B60=16-wide）。**A770=FA sg8 と
   非 XMX フォールバックの実検証のみ**で、**XMX 8-wide の実行証拠は取得不能のまま終了**（F-02。機構は正しいが
   検証腕が機構を試さない構成だった）。
5. **ゲート2（session 総時間）: 判定実施らず** — 同窓 baseline 腕のみ確定: TOTAL_SESSION **720.560 / 718.803 s**
   （p005base・build 12976@`d957b22e2`・orch 正 entry・条件ヘッダ r1↔r2 一致・raw 完備。旧世代 719.493/718.087 と
   +0.1% 台で整合）。**after 腕は窓 B 中止により不存在**。opt-in 既定 OFF の構造検証（§6 の CR-07-03 含む）は
   あるが、それは実測ではなくゲート PASS とは書かない。
6. **ゲート3（測定条件=本番形状）: PASS（窓 A の実施分について）** — accuracy 4 腕・replay とも本番形状
   （`-ctk q8_0 -ctv q4_0`・`-sm tensor -ts 6,4`・`-b 4096 -ub 2048`・ctx 262144・env 8 変数・JIT）。replay の
   条件ヘッダは S4-07 と bin/notes/date 差のみ（model・kv・引数・env8 バイト一致）。開示済みの observability 逸脱は
   `-lv 4`（accuracy A 腕・design-memo ⑦ が free 収得のため設計済み）のみ。
7. **停止条件**: 正確性ずれ=**非発火**（§3 の全一致）。**前提ドリフト=発火**（A1 実測→停止報告→裁定で
   「packet 前提の誤り」と確定→NO-GO）。非包含 #34190・W8=**持込みゼロ**（S5-09 D9 機械確認・`_ESIMD_NW`
   コード 0・xe2 分割 TU 不在・W8 0）。
8. **stage・TYPES 単位の採用/不採用**: stage1〜3 の diff=**保持・不採用（未 merge）**（各レビューは pass だったが
   packet レベル NO-GO で差し止め）。**TYPES 腕=実施らず**（q8_0 で判別力ゼロ。しだれ不採用）。indexer=**既定 OFF
   のまま**（発火側の採用/不採用判定は証拠不存在で保留、が正確）。CR-06-01 の射程注記（drop 型 runtime 不変は
   esimd/mmvq/convert/tests 限定。fused-gemm.cpp の非 esimd XMX 適格性は drop 型 7 が false→true に拡大済み・
   本番型では起きない）を判定に反映。CR-06-02 の docs fork-note は未反映（ブランチ非変更・merge 時の付帯）。
9. **probe 教訓（常設）**: server ログ経路は ggml-init INFO を構造的に出力しない（多変種実測）。INFO 3 行
   （0/7/255）は初期化パス直接起動の probe で取得。**「ログに出ない」を証跡に使う前に probe で「未実行」と
   「出力経路欠陥」を区別する**（§6）。
10. **再開条件＝前提変更のみ**（裁定原文）: (a) indexer key/cache 型の f16 へのデカップリング／(b) q8_0→f16 cast 腕／
    (c) q8_0 XMX サポート実装。**各々別 packet＋オーナー承認**を要し、本結果の範囲ではいずれの方向も選ばない。
    `GGML_SYCL_XMX_SG8` の正式退役は**オーナー判断事項として残る**（§2・§7）。次に動く判断はすべてオーナー。
