# パケット003 結果: 非決定性の切り分けと本番昇格ゲートの残件

- 実行: 2026-12-16（S3-08 確定）/ 前提シート v1（版一致。packet-003 v1 / シート `版: v1`。
  硬ゲート1 通過。シートへの 2026-12-16 の 4 行反映は**オーナー裁定による v1 記録補完・版上げなし**
  （commit `4cde55aac`）で、v1 のまま一致している）
- 対象: 作業 ref `campaign-2026-12` @ `431b7ccf4`（packet-002 merge 済み）上の実測系列
  S3-01〜S3-07・S3-09。**製品コードの変更なし**（plan Assumptions の既定どおり。§1）
- 方法: S3-08 は GPU 作業なし・Arc 機非接触。引用する実測値は全て
  `campaign/packets/logs/packet-003/` の pinned bundle から**本ステップで再抽出**（コマンド §7）し、
  S3-06（Test・ゲート検証・commit `579e1b566`）と S3-07（Challenge・反証・commit `3e3b0f002`）の
  所見を織り込んで確定させた。S3-09 の反映入力は**注記として**受ける（シート反映はオーナー裁定で
  実行済・`4cde55aac`）。既存証跡（S3-01〜S3-07・S3-09・packet-002 一式）には一切触れていない
  （append-only。S3-06 内の文言 2 件も非変更のまま本結果で射程を正す — §4）。
- **ビルドモード（必須注記）: JIT 確定（owner 確認 2026-12-16）**。全 13 conditions の実測値
  `build_mode=JIT (owner-confirmed 2026-12-16)` を本ステップで再確認（13/13。packet-002 世代の
  「明示假定」はもう存在しない）。本番起動構成（env `ZES_ENABLE_SYSMAN=1`・`-c` 指定なし・モデル
  既定 ctx 262144・`-mg 0`）は packet 作業1 の owner 確認事実で、シート v1 記録補完に反映済み。
  絶対値の本番そのまま性は注記留保（§3 Gate 3・S3-03 §C + F-10）。
- **昇格可否の判断はしない**（packet-003 定め。G3-B は owner + Jolly）。merge なし。
  本番 llama-server は実測系列の終始から本ステップまで**停止中・非接触**（guards 12/12 inactive）。

---

## 1. 差分

**製品コードの差分はゼロ**（本 packet は実測・切り分けのみ。plan §Assumptions「製品コード diff は
既定でなし」）。基点 `431b7ccf4` から本世代のコミットで触れたファイルは **`campaign/` 配下の
証跡・packet・前提シート（v1 記録補完）のみ**。再抽出（§7-0）:

- `git diff --name-status 431b7ccf4..campaign-2026-12` → ggml/llama/common 等の製品範囲 **0 ファイル**
  （追加はすべて `campaign/packets/logs/packet-003/**`、変更は `campaign/premise-sheet.md` 1 件のみで、
  これはオーナー裁定「v1 記録補完」`4cde55aac`）。
- `git diff --name-only 9b26302a8 431b7ccf4 -- ggml llama` は**空**（S3-01 実測の再確認。
  after 腕 `431b7ccf4` のビルド木は packet-002 merge 木と ggml/llama ソースが同一。
  証拠 `S3-01/p003-diff-ggml-llama.txt`・`S3-01/diff-stat-9b26302a8-431b7ccf4.txt`）。

## 2. 実測ログの所在

`campaign/packets/logs/packet-003/`（すべて `campaign-2026-12` にコミット済み・D6。各ディレクトリに
`EVIDENCE_SHA256.txt` 付き。本ステップで S3-04 **28/28 OK**・S3-05 **55/55 OK** を再実測）:

| 目录 | commit | 中身 |
|---|---|---|
| `S3-01/` | `2baacfd21` | 腕バイナリ同一性。bbase `3047c467a399…ea04ed` 一致（R4）、after `431b7ccf4` 新規ビルド bin `3321b51ee10c…3122f`（build 12949・JIT・SERVER=ON・exit 0/241s）、ハーネス正本 v3.1 sha `b1fea582…` 再確認 |
| `S3-02/` | `27ce22e64` | orchestrator `orch_p003.sh`・腕スクリプト・verdict・H1〜H4 patch（正本ハーネス v3.1 は非変更）・argv プロブ・on-host selftest PASS（GPU 非接触） |
| `S3-03/` | `303a99070` | CodeReview **PASS**（受理①〜⑤）。争点裁定: phase2 bin=bbase 固定=支持（§B-5）・オーナー再編集（ZES/`-c`/`-mg 0`）は §C「S3-02 改修不要・絶対値の本番そのまま性は S3-08 で注記留保」 |
| `S3-04/` | `0bc1b6cd7` | **phase1（≤34k repeat-control）bundle**（report.md が地図。`phase1_verdict.txt`・`sha_matrix.tsv` 24 行・run 4 本の conditions/requests/summary/server.log.gz・`f02-orchestrator.diff`）。Arc 生ログは `.packet002/p003-run/` 保持 |
| `S3-05/` | `519153ea4` | **phase2（≥62k 切り分け）bundle**（report.md が地図。契約 `run/phase2_verdict.txt`・`sha_matrix.tsv` 11 行・run 7 本 + sdev loadfail 証拠 2・dfoff r3 の驱动と実ログ） |
| `S3-06/` | `579e1b566` | Test によるゲート3項目検証（**3/3 PASS・判定不能なし**・独立再抽出）。※文言 2 件の射程は §4 |
| `S3-07/` | `3e3b0f002` | Challenge 反証（F-01〜F-12・§A 代替案・§R ルーティング。助言のみ・実行なし） |
| `S3-09/` | `a37ce0f1e`・`4cde55aac`・`b47a691be` | 前提シート反映入力 v2 → オーナー裁定実行（v1 記録補完）→ 実行記録 |

## 3. ゲート判定（packet-003 の 3 項目 + 停止条件 + 硬ゲート1）— 最終状態

**3 項目すべて PASS・不能項目なし・新規の前提ドリフトなし**（S3-06 の独立再抽出と、本ステップの
再抽出の乖離ゼロ。以下に**裁定済み留保つき**の最終状態を書く。昇格の可否は書かない — §6）。

### Gate 1 正確性（≤34k repeat-control）— **PASS**（範囲と強度の限定つき）

- ゲート条項（packet L41）: 「≤34k の repeat-control で両腕とも安定し、腕間一致が保たれること」= 充足。
- 根拠（本ステップ再抽出 §7-1・`phase1_verdict.txt:9,16,17-23,24`）: bbase 腕内 **6/6 identical**・
  after 腕内 **6/6 identical**・腕間 **6/6 AGREE**（契約の rep1 組＋加算の rep2 組）、
  `OVERALL=STABLE (exit 0)`、**GATE-REVIEW 行は全ログに不在**（S3-03 F-05 のエスカレ事象ゼロ）、
  停止条件（≤34k run-to-run 不安定）非発火で 4 本完走 rc=0、assert/UR error lines 4/4 とも 0。
  全 24 サンプルのプロンプト最大 33,989 ≤ 34k で needle 異常域（33,989・前提シート §既知事実）を含む。
- **S-09 §6 の留保の解消結果**: 解消されたのは「≤34k の一致が run-to-run 対照を伴わない」という
  **方法論的留保**（両腕×2 回の対照・停止条件コード化・exit 0 が実施済み）。
  「≤34k は決定論的」の証明ではない（F-07。上界: 6 比較で 95% に `p ≤ 1−0.05^(1/6) ≈ 0.39`。F-06）。
- 強度の注記（fail 要因ではない）: 6 ID は**実質 4 個の独立な出力**（needle 3 ID が 10 token 完了で
  同一 sha `473020b79dea…` を共有 → **needle sha の識別力は低い**。F-05/F-08-3）。
  全 24 リクエスト `logprob_sha256 = null` で、この計器は sub-token drift に盲目（token 級。F-05）。
  安定を実際に支えているのは n ではなく**世代間一致**（L4・F-06）。

### Gate 2 切り分け（≥62k 腕ごとの安定/不安定）— **PASS**（条項は「判定できていること」）

- ゲート条項（packet L42）: 安定/不安定が**腕ごとに判定済み**であること。STABLE の多寡ではない。
  3 腕すべて判定済み・**CANNOT-EVALUATE 腕ゼロ**（本ステップ再抽出 §7-2。契約成果物
  `run/phase2_verdict.txt:3-5` + D4 裁量の dfoff r3。r1/r2/r3 全 run prompt_n=61,961・pred_n=128）。

| 腕（本番形状からの単一逸脱） | 契約判定 r1 vs r2（n=2） | 追加 r3 | 採用判定（最終形） |
|---|---|---|---|
| dfoff（DFlash off） | STABLE（`bbdc4739…`=`bbdc4739…`） | r3=`998035f1…` ≠ r1/r2 | **MOVES（n=3）**。n=2 STABLE は**偽陰性実例** |
| sdev（単一デバイス SYCL0） | **MOVES**（`bbdc4739…` vs `84bccc3c…`） | — | MOVES（ctx 98304・fit 有効。§7-4） |
| spfa0（`GGML_SYCL_SPARSE_FA=0`） | **MOVES**（`998035f1…` vs `bbdc4739…`） | — | MOVES |

- 判定の最終形は**報告（r3 込み）**。契約成果物 `phase2_verdict.txt` の dfoff=STABLE 行は原文のまま
  参照扱い（F-11-3。契約と追加証拠の混在なし）。dfoff r3 の条件同一性は
  `diff dfoff_r1 dfoff_r3 conditions.txt` が arm/date/rep マーカーのみであることを独立再確認
  （r3 は orch 外驱动・bin sha 手実測・guards OK。F-11-4 の位置づけ）。
- **判定強度の非対称**（S3-05 §0/S3-06 申し送り・判定文に明記事項）: **MOVES は別値 1 回の
  存在証明で強い。STABLE は n に依存して弱い** — dfoff の n=2 偽陰性はその実例。
- 参照（D4 で再走しない bbase 本番形状 3 サンプル: S-05 baseline + S-09 ctrl1/ctrl2）は
  **3/3 別値 = MOVES**。つまり ≥62k の非決定性は**本 packet のどの run 以前から baseline 側に存在**
  （#33697 と無関係 — §6）。
- 判定内容の帰結は**必須注記 4 条**として 10 行判定 L6〜L8 に書く（F-01/F-02/F-03/F-04 の裁定）。

### Gate 3 測定条件の明記（本番形状・硬ゲート3）— **PASS**（留保 3 件つき・すべて裁定済み範囲）

- 根拠（本ステップ再抽出 §7-3・S3-06 Gate 3）: **全 13 conditions**（accuracy 4 + session 7 +
  sdev loadfail 2）が本番形状（モデル/drafter/KV `-ctk q8_0 -ctv q4_0`/`-b 4096 -ub 2048`/
  `-np 1 --ctx-checkpoints 4`/DFlash `-ts 6,4`/env 7 変数の値・bin 同一性）。
  **build_mode=JIT (owner-confirmed 2026-12-16) 13/13**（UNCONFIRMED 語なし）。
  単一逸脱の名指し（dfoff=dflash off のみ / sdev=`-sm none -dev SYCL0`+容量帰結 ctx 98304 /
  spfa0=`GGML_SYCL_SPARSE_FA=0` のみ・残り 6 env 本番値）。acceptance/mean len raw
  （accuracy 4 本各 6 行・session DFlash-on 4 本・**dfoff 3 本は空 = R5 の「NA の記録」**で欠測でない）。
- assert/UR は**成功 run 11 本（phase1 4 + phase2 7）が 0**。sdev loadfail 証拠の
  `UR_RESULT_ERROR_OUT_OF_DEVICE_MEMORY` 1 行は「全 run 0」には含めない（それが R1 の証拠そのもの。
  F-11-1 の扱いを本結果も踏襲）。
- 留保 3 件（ゲートを動かさない・S3-03 §C / packet 作業1 で裁定済み）:
  1. `ZES_ENABLE_SYSMAN=1` は本番 env にあるが計測系列の env にはない（env 行 0 件を本ステップでも
     実測）。PROD-DIFF(info) 情報行 13/13 を照合項目として確認。
  2. `-mg 0` = フラグ既定値同値・`-c` 明示 = ctx 262144 値同値。
  3. sdev の ctx 98304 は単一逸脱の容量帰結（R1）として名指し済み。参照 262144 との絶対比較は
     2 要因開きで、sdev は腕内比較のみが証拠。
- **S3-03 §C の指示「絶対値の本番そのまま性は S3-08 で注記留保」への回答**: 腕間/rep 間の比較結論は
  有効（S3-03 §C 裁定維持）。ただし F-10 で 1 句強める — **本番は free-memory 照会（SYSMAN）有効、
  計測系列は無効**で、`llama_params_fit` のような照会値に感応する経路が存在するため、
  **割り当て圧の非決定性への寄与は本系列では除外されていない**。絶対値の本番そのまま性は留保つき。

### 停止条件と硬ゲート1

| 項目 | 判定 | 根拠 |
|---|---|---|
| ≤34k で run-to-run 不安定 → 全停止 | **非発火**（phase1 4 本完走 STABLE → phase2 へ。 packet L48-49） | `phase1_verdict.txt:24`・§7-1 |
| 前提ドリフトを見つけたら止める | **新規なし**。留保 3 件は裁定済み既知。シートはオーナー裁定の v1 記録補完で packet 作業1 の指示と整合（packet L50） | S3-06 §前提ドリフト点検・§7-3 |
| 硬ゲート1（前提シートの版一致） | **一致**（packet-003 L3「前提シート v1」== シート L3 `版: v1`。記録補完は版上げなし・裁定どおり） | §7-0 |

## 4. 判定の読み方（S3-06→本結果で引き継がない文言・射程の正本）

既存証跡は append-only で非変更。ただし S3-06 と S3-04 にある次の文言は**本結果では引き継がない**
（S3-07 §S3-06 追補が所在地つきの訂正として記録済み。G3-B で S3-06 を読む者への注記）:

1. **「3 日連続」（`gate-verification.md:47`・S3-04 report §3）は誤り**。正しい記述は
   「**2 暦日・3 バイナリ・6 run**」（S-05 conditions `date=2026-12-15T11:13:18Z` /
   S3-04 `date=2026-12-16T02:27:45Z` を本ステップで実測。S-09 は session のみで accuracy なし。F-08-1）。
2. **「全陰性」（`gate-verification.md:107,198`・S3-05 §0/§10）は単独で使わない**。射程は
   「3 候補はいずれも**必要条件ではない**」までで、「その層は関与していない」は含意しない（F-01）。
3. **n の基準の書き分け**（F-11-2）: step0 の sha 観察は「**run 7（値 3 個）＋参照 4 行＝11 サンプル
   （値 6 個）**」。S3-05 §1 の「6 値 / 10 run」は r3 追加前の陳腐化値で引用しない。
   本番形状の「3/3 別値」は参照 3 サンプル（S05-after 参照行を含む 4 行とは別基準）。
4. **判定強度は非対称**（MOVES=存在証明で強い / STABLE=n 依存）。≤34k と ≥62k の計器は
   **感度が 1〜2 桁違い**（token 級 sha vs 全文 sha・F-05）で、「≤34k 安定／≥62k 不安定」の対比は
   同一尺度の比較ではない。区間 **34k〜62k は未測定**。

## 5. ハンドオフ対応（S3-03〜S3-09 から S3-08 宛ての明示分）

| 申し送り | 対応 |
|---|---|
| S3-03 §C/F-2: 絶対値の本番そのまま性は S3-08 で注記留保 | §3 Gate 3 末段 + 10 行判定 L2（F-10 で 1 句強めて受ける） |
| S3-04 §10: 判定文に n=2 の弱さ + needle sha 識別力の観察を注記 | 10 行判定 L3（実質 4 出力・識別力低）・§3 Gate 1 |
| S3-04 §10: ≤34k 留保解消＝両腕 STABLE・腕間 AGREE・世代間一致 | L3/L4。ただし F-07 の方法論限定・F-08 の 2 暦日へ訂正のうえ |
| S3-05 §10: 判定の最終形＝報告（r3 込み）／契約成果物は参照。非対称の formulate | L5・§3 Gate 2・§4-3 |
| S3-05 §10: S3-08 向け判定文草案「3 候補での『層の切り分け』は全陰性」 | **原案どおりは不採用**。F-01 の射程（必要条件でない、まで）に置換（L6・§4-2） |
| S3-06 §申し送り: 判定強度の非対称・build_mode=JIT 確定・needle sha 識別力の低さを 10 行判定に明記 | L5・L2・L3 |
| S3-06 §申し送り: 昇格可否（G3-B）の判断はしない | §6（論点と事実のみ。判断は留める） |
| S3-07 §R: ≥62k 判定文の必須 4 条件 (i)(ii)(iii)(iv) | L6=(i)・L7=(ii)(iii)・L8=(iv) |
| S3-07 §R: ≤34k 側は「決定論」を主張しない | L3（方法論的解消＋上界 p≲0.39） |
| S3-07 §R: G3-B へ渡す事実（≥62k 独立存在・108k 数値反転） | L10・§6 |
| S3-07 §A: 代替案は「やるなら」の助言（実行しない・再スコープではない） | §6 に採否助言のみ転載。実行なし |
| S3-09 §run 側受け渡し: 判定文に JIT 確定（owner 確認 2026-12-16）。本番起動構成に触れる注記は同一出典 | L2（出典=packet 作業1・シート v1 記録補完 `4cde55aac`） |

## 6. G3-B に残す論点（判断は owner + Jolly。本結果はゲート充足と事実の報告まで）

1. **本番昇格の可否そのもの**（前提シート §owner 判断待ちの所定項目。packet-003:
   「このパケットの結果を受けて owner + Jolly が判断」。実行・merge はオーナーのみ）。
2. 判断に効く**事実**（判断は書かない）:
   - ゲート 3 項目は PASS（§3。不能項目なし）。≤34k の正確性一致は run-to-run 対照つきになり、
     #33697 は ≤34k の出力を変えていない（世代間一致 2 暦日・3 バイナリ・6 run — 最-strong の旁証）。
   - **≥62k の run-to-run 非決定性は #33697 と無関係に存在する**（参照 3/3 別値は baseline バイナリ。
     3 の単一逸脱では消えず。L5〜L8）。昇格判断は「速くなった kernel が壊したか」ではなく
     「**長文脈の応答がそもそも再現しない**」という別の論点に触れる（S3-07 §R）。
   - 効能直結の事実: 108k（step3）で同一 baseline バイナリが**回答内の数値そのもの**を変える
     （`…all 1,536 entries mention pallets.` ↔ `…all 1,516 entries…`。S3-05/S-09 間。
     本ステップ再抽出 §7-5。本 packet の sha 判定より本番効能に効く文なので G3-B へ送る — F-05-4）。
   - ≤34k 安定の上界は p≲0.39（F-06）で「決定論」は未証明。区間 34k〜62k と、≥62k の after 腕
     （n=1 未測・L8）は空白。
3. **S3-07 §A 代替案（採否助言のみ。本 packet では実行しない）**:
   A. ≤34k のサンプル増 or logprob 級計器（F-06 の上界を下げる・計器非対称を消す。GPU 窓 ~19 分規模）、
   B. 発散位置の記録（出力全文保存＋rep 間最初の相違位置。次回 run からの最安の機構解像度改善）、
   C. after×2@62k（**別質問**。腕内比較なので 2 変数化しないが packet 作業3 の範囲外＝承認が必要。~12 分）、
   D. sparse FA 発火確認（`GGML_SYCL_SPARSE_FA_DEBUG=1` で 1 run・~6 分。spfa0 陰性の解釈を確定）。
   採否の判断は Row/オーナー/Jolly。本結果は選択肢として提示するだけ。
4. オーナー手順（既知）: GitHub push（本環境に認証なし）、本番 restart の実行。
5. **スコープ外の非持込みを再確認**: XMX 3 点（#32728/#32730/#31313）と #34190 は本 packet に
   含まない（packet L56。論点 A/C の判断が先。JIT 確定はそちらの入力事実になる — 作業1）。

## 7. 再抽出コマンド（本結果の主な数値。すべてオフライン・GPU 非接触）

```bash
# 0) 差分ゼロ・版一致・バンドル健全性（workspace）
git diff --name-status 431b7ccf4..campaign-2026-12 | grep -v $'^A\tcampaign/\|^M\tcampaign/'   # 0 件
git diff --name-only 9b26302a8 431b7ccf4 -- ggml llama                                          # 空
grep -n '前提シート v1' campaign/packets/packet-003-determinism-and-promotion-gate.md | head -1
grep -n '版:' campaign/premise-sheet.md | head -1
(cd campaign/packets/logs/packet-003/S3-04 && sha256sum -c EVIDENCE_SHA256.txt | grep -c ': OK$')  # 28
(cd campaign/packets/logs/packet-003/S3-05 && sha256sum -c EVIDENCE_SHA256.txt | grep -c ': OK$')  # 55

# 1) Gate1: 腕内 6/6×2・腕間 6/6×2・実質 4 出力・最大 33,989・GATE-REVIEW 0（S3-04/）
cd campaign/packets/logs/packet-003/S3-04 && python3 - <<'EOF'
import json
def load(p): return {json.loads(l)["id"]: json.loads(l)["content_sha256"] for l in open(p) if l.strip()}
g={r:load(f"run/{r}/accuracy/requests.jsonl") for r in ("bb_rep1","bb_rep2","af_rep1","af_rep2")}
ids=sorted(g["bb_rep1"])
print("bbase within :", sum(g["bb_rep1"][i]==g["bb_rep2"][i] for i in ids), "/6")
print("after  within:", sum(g["af_rep1"][i]==g["af_rep2"][i] for i in ids), "/6")
print("crossarm r1  :", sum(g["bb_rep1"][i]==g["af_rep1"][i] for i in ids), "/6")
print("crossarm r2  :", sum(g["bb_rep2"][i]==g["af_rep2"][i] for i in ids), "/6")
print("distinct outputs:", len({g["bb_rep1"][i] for i in ids}),   # 4（needle 3 が同一 sha）
      "max prompt_n:", max(json.loads(l)["prompt_tokens"] for r in g for l in open(f"run/{r}/accuracy/requests.jsonl") if l.strip()))
EOF
grep -rn GATE-REVIEW . | grep -v report.md | wc -l    # 0

# 2) Gate2: 7 run・dfoff n2/n3・11 サンプル 6 値・先頭 120 文字 1 種（S3-05/）
cd ../S3-05 && python3 - <<'EOF'
import json, collections
def s0(p):
    for l in open(p):
        j=json.loads(l) if l.strip() else None
        if j and j.get("id")=="step0": return j["content_sha256"], j.get("content_head")
runs=["dfoff_r1","dfoff_r2","dfoff_r3","sdev_r1","sdev_r2","spfa0_r1","spfa0_r2"]
g={r:s0(f"run/{r}/session0/requests.jsonl") for r in runs}
for r in runs: print(r, g[r][0][:12])
vals=collections.Counter(); heads=set()
for r in runs: vals[g[r][0][:12]]+=1; heads.add(g[r][1])
for p in ("../../packet-002/S-05-run/run/baseline/session/requests.jsonl",
          "../../packet-002/S-05-run/run/after/session/requests.jsonl",
          "../../packet-002/S-09-control/run/ctrl1/session/requests.jsonl",
          "../../packet-002/S-09-control/run/ctrl2/session/requests.jsonl"):
    for l in open(p):
        j=json.loads(l)
        if j.get("id")=="step0": vals[j["content_sha256"][:12]]+=1; heads.add(j["content_head"])
print("dfoff n=2:", g["dfoff_r1"][0]==g["dfoff_r2"][0], "| +r3:", g["dfoff_r3"][0]==g["dfoff_r1"][0])
print("11 samples:", sum(vals.values()), "distinct:", len(vals), dict(vals))   # 6 値・bbdc×5
print("heads:", len(heads))                                                     # 1
EOF
grep -n CANNOT-EVALUATE run/phase2_verdict.txt   # L2（ルール文言）のみ = 該当腕ゼロ

# 3) Gate3: build_mode 13/13・PROD-DIFF 13/13・ZES は env 行に 0 件
cd .. && grep -h "^build_mode" S3-04/run/*/accuracy/conditions.txt S3-05/run/*/session0/conditions.txt \
  | cut -d= -f2- | cut -c1-33 | sort | uniq -c          # 13 × JIT (owner-confirmed 2026-12-16)
grep -l "PROD-DIFF(info)" S3-04/run/*/accuracy/conditions.txt S3-05/run/*/session0/conditions.txt | wc -l  # 13
grep -h "^env=" S3-04/run/*/accuracy/conditions.txt S3-05/run/*/session0/conditions.txt | grep -c ZES      # 0

# 4) sdev の fit（sdev のみ fit 進む・drafter 未計測）と dfoff r3 条件同一性
for d in S3-05/run/dfoff_r1 S3-05/run/sdev_r1 S3-05/run/sdev_r2 S3-05/run/spfa0_r1; do \
  printf "%s fit-without-it=" $d; zcat $d/session0/server.log.gz | grep -c 'fitting without it'; done  # 0/1/1/0
diff S3-05/run/dfoff_r1/session0/conditions.txt S3-05/run/dfoff_r3/session0/conditions.txt  # arm/date/rep のみ

# 5) 108k 数値反転（F-05-4）: S-05 baseline vs S-09 ctrl2（同一 baseline バイナリ）。workspace ルートで実行
for p in campaign/packets/logs/packet-002/S-05-run/run/baseline/session/requests.jsonl \
         campaign/packets/logs/packet-002/S-09-control/run/ctrl2/session/requests.jsonl; do \
  python3 -c "import json;[print(j['content_sha256'][:12], j['content_head'][-38:]) for l in open('$p') for j in [json.loads(l)] if j.get('id')=='step3']"; done

# 6) ソース側の順序依存箇所（F-01/F-04）。workspace ルートで実行
grep -c fetch_add ggml/src/ggml-sycl/top-k-mask.cpp     # 0（after 専用 op にアトミックなし）
grep -n "Unordered output is fine" ggml/src/ggml-sycl/fattn-sparse.cpp   # :36（:55-62 の fetch_add は長さ gate）

# 7) 暦日（F-08）: 2 暦日・3 バイナリ・6 run
cd campaign/packets/logs/packet-003
grep -h '^date=' ../packet-002/S-05-run/run/*/accuracy/conditions.txt S3-04/run/bb_rep1/accuracy/conditions.txt
# 2026-12-15T11:13:18Z / 2026-12-15T11:27:34Z / 2026-12-16T02:27:45Z
```

---

## 8. 10行判定

1. **差分: 製品コードはゼロ差分（既定どおり）**。基点 `431b7ccf4` からの変更は `campaign/` 配下の
   証跡・packet・前提シート（オーナー裁定の v1 記録補完 `4cde55aac`）のみ（§7-0）。after 腕ツリー
   `431b7ccf4` の ggml/llama ソースは packet-002 merge 木 `9b26302a8` と同一（S3-01・再抽出空）。
   硬ゲート1 版一致（packet v1 == シート `版: v1`）。
2. **ビルドモード: JIT 確定（owner 確認 2026-12-16）を全 run conditions が実証（13/13）**。
   前世代の「JIT 明示假定」は解消。本番起動構成（`GGML_SYCL_DEVICE_ARCH` 指定なし・env
   `ZES_ENABLE_SYSMAN=1`・`-c` なし=モデル既定 ctx 262144・`-mg 0`）は packet 作業1 由来でシートへ
   反映済。**留保（S3-03 §C + F-10）**: ZES は腕間/rep 間比較に影響ゼロ（裁定維持）だが、
   **本番=free-memory 照会有効・計測系列=無効**であり、割り当て圧の非決定性への寄与は本系列では
   除外されていない。絶対値の本番そのまま性は留保つき。
3. **ゲート1 正確性（≤34k）: PASS — S-09 §6 の留保は「方法論的に」解消（決定論の証明ではない）**。
   bbase 腕内 6/6・after 腕内 6/6・腕間 6/6（rep1/rep2 両組）・GATE-REVIEW ゼロ・停止条件非発火・
   异常域 33,989 を含む（`phase1_verdict.txt:9,16,24`・§7-1）。ただし 6 ID は実質 4 独立出力
   （needle 3 が 10 token で同一 sha 共有 = **needle sha の識別力低**）、計器は token 級
   （logprob_sha256=null）、n の上界は 6 比較で p≲0.39（F-06/F-07）。
4. **≤34k 安定を実際に支える最强証拠は世代間一致**: 全 6 ID が packet-002 S-05 の accuracy sha と
   完全一致 — **2 暦日・3 バイナリ（`714a139ec`/`9b26302a8`/`431b7ccf4`）・6 run**（S3-04/S3-06 の
   「3 日連続」は誤りでこれに訂正。F-08・§4-1。原文証跡は非変更）。=#33697 は ≤34k の出力を
   変えていない。一致の射程は ≤34k の token 級のみで、≥62k の再現性には何も言わない（F-08-2）。
5. **ゲート2 切り分け（≥62k）: PASS（条項は「腕ごとに判定できていること」）。dfoff: n=2 STABLE →
   D4 裁量 r3 で MOVES（偽陰性実例）／sdev: MOVES／spfa0: MOVES／CANNOT-EVALUATE ゼロ**（§7-2・
   契約 verdict は r1/r2 のまま参照扱い、最終形は r3 込み）。**判定強度は非対称: MOVES=別値 1 回の
   存在証明で強い／STABLE=n 依存で弱い**（dfoff が実例）。参照 bbase 本番形状 3 サンプルは
   3/3 別値=MOVES（D4 で再走せず）。
6. **≥62k 帰結・必須注記 (i)**: 3 つの単一逸脱（DFlash off / 単一デバイス / sparse FA off）のいずれを
   外しても ≥62k の run-to-run 非決定性は消えない — **3 候補はいずれも「必要条件ではない」という
   ことであって「関与していない」ではない**（F-01。「全陰性」は言いすぎ。複数 source 可能性は
   除外されず）。spfa0 は sparse FA を**切って MKL dense に置き換えた**実験で関与を否定しない上、
   **sparse FA gather の発火は本系列で未測定**（全 run debug=plain・sparse ログ 0 行。ソース側の
   順序依存 `fattn-sparse.cpp:55-62` は長さ gate 発火）。層の同定には届いていない。checkpoint 経路・
   MKL FA 内部・JIT 冷状態も未測定（F-12 情報）。
7. **≥62k 必須注記 (ii)(iii)**: **target 側 forward への帰属が可能なのは dfoff（純 greedy）のみ**。
   sdev/spfa0 の MOVES は drafter 経路の交絡と区別していない（同一入力で acceptance 0.638〜0.723 と
   振れる。F-02）。**sdev は「単一デバイス ctx 98304・`llama_params_fit` 有効（drafter 未計測）」の実測**
   で、262144/131072 は loadfail 証拠保持（4309 MiB 不足 / OUT_OF_DEVICE_MEMORY）。
   **単一デバイスの本番形状（ctx 262144）は B60 24 GB で表現不能**であり、配置の隔離実験は原理的に
   本番形状ではできない（F-03）。sdev は腕内比較のみが証拠（参照との絶対比較は 2 要因開き）。
8. **≥62k 必須注記 (iv): after 腕の ≥62k は n=1 で未測**。phase2 の bin=bbase 固定裁定
   （S3-03 §B-5・参照サンプルと同一バイナリ）の帰結で、**本結果は after の ≥62k 判定を書けない**
   （「baseline と同じ分布の内側に収まる」— S-05 の 1 回 — という限定表現のみ可。F-04）。
   補助所見（静的）: after 専用 op `top-k-mask.cpp` にアトミックなし・`ggml_sycl_op_top_k` は
   op 総括 workload で両腕 0 実行 =「新しい順序非決定を追加した」を支持する証拠は見つからなかったが、
   **動的には未測定**（代替案 C で安価に埋まる。未実行）。
9. **≥62k 逸脱の性格（n 基準: run 7=値 3 個＋参照 4 行=11 サンプル 6 値。S3-05 §1「6 値/10 run」は
   陳腐化値。F-11-2）**: **先頭 120 文字は 11 サンプル全一致**（§7-2）→ 逸脱は**出力の破損ではなく、
   候補が絞られたあとの late な near-tie 反転**。最頻 sha `bbdc4739…`（×5/11 = 本世代 4＋S-05 after
   参照 1）の「アトラクター」解釈は支持未知のままでは**時期尚早**で、肯定も否定も書けない（F-09）。
   発散率の粗推定 ≈80%（11 サンプル）/≈67%（7 run）（F-06）。「≤34k 安定／≥62k 不安定」の対比は
   成立するが**計器感度が違い**（token 級 vs 全文 sha）、**区間 34k〜62k は未測定**（F-05）。
10. **結論: ゲート 3 項目すべて PASS（不能項目なし・停止条件非発火・新規前提ドリフトなし。S3-06 と
    本ステップの独立再抽出が全数一致）。ただし昇格可否の判断はしない — G3-B（owner + Jolly）へ返す**。
    G3-B に渡す事実: ≥62k の非再現性は #33697 と無関係に存在し（参照は baseline バイナリのみ）、
    108k では同一 baseline バイナリが回答内の数値そのものを変える（1,536↔1,516。§7-5・F-05-4）。
    判断は「壊したか」から「長文脈の応答が再現しない」へ移る論点を含む。S3-07 §A 代替案 A〜D は
    **採否助言のみ提示**（実行なし。C は承認必要の別質問）。merge・本番 restart・push はオーナー。
    本番 llama-server は終始停止中・非接触（guards 12/12）。XMX 4 件（#32728/#32730/#31313/#34190）は
    本 packet のスコープ外のまま（論点 A/C の判断が先）。
