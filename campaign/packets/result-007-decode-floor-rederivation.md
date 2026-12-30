# result-007 — packet-007 decode 床の再導出: CLOSED

packet-007-decode-floor-rederivation を **オーナー裁定第 3（2026-12-19・地図 §Notes）により
result-007 でクローズ**する。判定の本質は一つだけだ: **現行本番構成（premise-sheet §本番構成）で
実測上限（ceiling）が 5% ゲートに残るのは FA の long-context 経路だけである**。他候補は measured
close か、ceiling 未測定の held（ desk share はゲート通過とみなさない）に分別された。

- 前提: premise-sheet v1（本番形状 B60+A770 tensor split 6,4・UD-Q4_K_M・QSA・KV q8_0/q4_0・
  DFlash n-max 3・JIT・greedy seed 1234）。全数値に条件タグ（acceptance / mean len / 腕 / dev）併記。
- 計器 bin: W1/W2 = `p007-census2`=`54dfcb425`（build 12988・libllama `cecd3ee7..ed57ef`）、
  W3/W4 = `p007-ablate`=`7eca679bb`（build 12989・libllama `922346dfea..5731`）。
  両ブランチ **MEASUREMENT ONLY — NEVER MERGE**。ablation 腕のモデル出力は設計上無効（instrument 読み）。
- 証跡の正本（git 上）: `campaign/packets/logs/packet-007/{S7-01..S7-07}/`。
  分解表 = `S7-04/analysis/decomposition.txt`、上界表 = `S7-06/analysis/ceiling_w3.txt` ＋
  `S7-07/analysis/ceiling_w4.txt`。Test 独立再導出 = `.workflow_doc/35_test.md` §S7-08
  （verdict=**pass**・算術乖離 0。git 外 — push に届かないことは §7 注記）。
- **push はオーナー**（地図 §オーナー待ち P-006 行・認証未達）。本コミットでローカル
  `campaign-2026-12` は origin tip よりさらに先行する。merge・tag・本番 restart なし。

## 1. 判定の経緯（手続の軌跡）

1. **S7-01〜S7-04**（GPU W1/W2 + desk）: census v2 計器と 108k fixture で短/40k/108k の verify・
   plain-decode round を分解。round 再計数 12/12 腕×dev MATCH・被覆 cov_gap=0。desk 上界 band で
   **K1 lm_head を排除**（U_prod_max 2.8%）、K2〜K6 を ablation 候補へ（band 残留なし）。
2. **S7-05**: ablation mask `P007_ABLATE`（計測専用・env マスク）を `p007-ablate` に。CodeReview
   ゲート PASS（#67・carry C1〜C5 を実装）。
3. **S7-06（W3）**: short×{K2,K4,K6}・40k×K2 を実測。**K3 idx_topk（LOAD 死 2/2）と K5 copy
   （mid-request 死）は R3 退却**（ハックせず・ablation 不能宣言）。5% 線: fa@short 5.15%（MARGINAL
   縁）・fa@40k 37.71% ABOVE・band 残留 **gdn_conv@short 3.71/9.66・small@short 4.90/10.78** →
   R4 手順で停止→セッション内報告→オーナー待ち発火。
4. **S7-07（W4・条件発火）**: fa@108k = **60.19/60.20%（clearly ABOVE）**。トレンド
   5.15→37.71→60.19%（dev 同一算術）は desk FA slice-wall 8.8→35.8→54.0% と同調単調増加。
   K3 は R3 準拠で不実施（load は context スケーリング前。再試行は plan R3 の再 HASH）。
5. **S7-08（Test 独立再導出）**: 全ゲート数値を生 TSV/requests.jsonl から新規スクリプトで再計算、
   **乖離 0・pass**。注記級開示 3 件＋所見は本結果 §10 へ運搬（裁定第 3 の指示）。
6. **オーナー裁定第 3（2026-12-19）**: ① S7-08 受理・S7-09 進行・packet-007 を result-007 で
   クローズ。② K3/K5 は「ceiling-unmeasured / held」行級（desk share は 5% ゲート通過とみなさない・
   部材への NO-GO ではない）。band 残留 2 は候補順位表の機械規則（median-primary）で close、
   band 跨ぎ数値は relay に保持。→ 本ドキュメントがその締手続。

## 2. packet 成果物条項の対応表

| packet 条項 | 提出先 | 状態 |
|---|---|---|
| 分解表（文脈長 × デバイス） | 本結果 §3（正本 = `S7-04/analysis/decomposition.txt` §1〜§9・W1/W2 実測） | **提出済** |
| 上界表 | 本結果 §4（正本 = `S7-06/analysis/ceiling_w3.txt` ＋ `S7-07/analysis/ceiling_w4.txt`・算法と誤差向き明記） | **提出済** |
| 候補順位（≥5% 残す / 2〜5% は理由明記の例外のみ / <2% 閉じる） | 本結果 §5（裁定第 3 の機械適用。2〜5% 例外は**ゼロ**） | **提出済** |
| 10行判定 | 本結果 §12 | **提出済** |
| 各 GPU 窓の予想所要時間と最長無音区間の明記 | 窓前に plan §6＋地図で申告済。本結果 §9 で見積 vs 実測と超過（W3 のみ宣言済超過）を対応 | **提出済** |
| ゲート: 測定条件タグ全数値併記（acceptance/mean len） | decomposition.txt §1・ceiling_w3/w4.txt §1・本結果 §4 表 | 充足 |
| ゲート: 行数・ノード数の生ファイル再計数照合 | decomposition.txt §2（12/12 MATCH）・ceiling 各 §2（C1 全走）・Test T3 | 充足 |
| ゲート: 独立再導出 1 回（算術乖離なら停止） | S7-08 verdict=**pass**・乖離 0（`.workflow_doc/35_test.md` §S7-08） | 充足 |

「取消・存在しない」条項は無い（上記が全条項）。

## 3. 分解表（引用: S7-04 生証跡。値は転記）

正本 `campaign/packets/logs/packet-007/S7-04/analysis/decomposition.txt` を参照節付きで引用する。
以下は主要行の要約転記（census-ON・span=round head→次 head・デバイス別で**単純加算しない**（D4）。
verify round 総時間は同期で決まる共通 span、busy% はデバイス別の同時進行シェア）:

| 腕（§1 条件タグ付き） | rounds | span med ms | busy% B60/A770（§3） | FA slice wall share B60/A770（§4） |
|---|---|---|---|---|
| short_verify_on（acc 0.77193・mlen 3.32） | 20 | 144.6 | 37.4 / 45.3 | 4.4 / **8.8%** |
| short_decode_on（nospec） | 64 | 89.5 | 49.3 / 40.6 | 7.1 / 9.1% |
| k40_verify_on（acc 0.64516・mlen 2.82） | 12 | 231.6 | 26.6 / 58.1 | 6.7 / **35.8%** |
| k40_decode_on（nospec） | 32 | 93.6 | 47.3 / 42.9 | 9.7 / 13.9% |
| k108_verify_on（acc 0.66667・mlen 3.00） | 12 | 390.2 | 21.1 / 68.1 | 8.1 / **54.0%** |
| k108_decode_on（nospec） | 32 | 98.9 | 46.1 / 45.4 | 11.9 / 18.9% |

- **FA slice wall share の 8.8→35.8→54.0%（A770 verify）が本 packet の分解核**。FA 層スライス
  （F・16/round）の壁時間が文脈とともにはげしく増加（13.96→92.19→213.81 ms/round・§4）。
- 108k verify では A770 busy 68.1% に対し B60 gap 78.9%（片側待ちが host 側待ちとして可視・§3）。
- gap は host 側シェアの**上限**（census 自前の fprintf/timer 代＋sampling を含む。本 fork は
  per-token model/sample 分解を -lv 4 でも出さず・D-4）。
- drafter 皿（D+Xres・B60 verify のみ）= short 4.42% census-ON（prod 楽観 5.93%）〜108k 1.72%（§6 非 ablation 成分）。
- target 重み matvec 合計 band（L=launch/wb 床、U=residual busy 残皿）: 例 short_verify A770
  L 2.52 / U 41.8%。matvec は「消せない床」であり候補化しない（K1 lm_head だけ別皿で §5）。
- census 水増し比 r（OFF probe 実測）: short verify **1.343** / short decode **1.552** / 40k verify
  **1.256** / 108k verify **1.207**（40k/108k decode は OFF probe ゼロのため max 1.552 の PROXY・D-3）。
- 注記（Test ③-a・§10-a）: **§3/§5 の span「mean」列は方法未開示の二次統計**（med・壁・busy/gap
  内部整合・share の分母自己整合は Test で再現済、mean のみ文書記載 span 定義から厳密一致しない）。
  引用は med と壁 share に限定し、mean を直接引用する場合のみこの分母注記を前提とする。

## 4. 上界表（算法と誤差向き。正本 = S7-06/S7-07 の生証跡）

**算法**（D4 運用的定義・ceiling_w3.txt §0 / ceiling_w4.txt §0）:
`ceiling_c = (span_base − span_arm) / span_base`、span = round head→次 head（census epoch_ns）、
**デバイス別**（跨ぎ非加算）。base と arm は**同一窓 census-ON の matched 比較**。**median-primary**
（感度 line = 両側対称に第 1 span 除去・headline ではない）。ablation = 対象成分の dispatch 全スキップ。

**誤差向き**（上界表に付随する宣告・ceiling_w3/w4.txt §0/§9）:
1. matched census-ON: 水増しは比に一次でキャンセル、残差方向は **ceiling 過小**（保守）。
2. **実装 overhead 不入れ**（skip のみ・置換パスの設計代はゼロ）: **実節約 ≤ ceiling**。
3. acceptance 路交絡（base 受容 77%→ablation 腕 0%）による共通項が絶対値に入る。K2/K4/K6 の
   per-round クラス delta が同一であることは交絡がクラス非依存であることを示す（ceiling_w3.txt §9・
   W4 §5。相対順序はクリーン）。Test で定性的結論は独立成立（§10-c）。
4. 日跨ぎ再現実測（base 腕）: W3 vs W1 = +0.098/+0.092/+0.099/+0.098%、W4 vs W2 = −0.016/−0.009%。
   = **±0.1% 級の日跨ぎノイズ（先例帯 +0.05〜0.27% を含む）**。方向を持たせない（Test 所見 2）。

**主表**（値は ceiling_w3.txt §4 / ceiling_w4.txt §4 の転記。acceptance は instrument 読み・ablation 腕の
出力は設計上無効。ablation 腕は round 数が増える=受容崩壊 1 tok/round。K5/K6 は target+drafter 合成皿）:

| 候補 @ ctx | B60 med→arm / med% / mean%（感度 med/mean） | A770 med→arm / med% / mean%（感度 med/mean） | 5% 分類（規則=§7） |
|---|---|---|---|
| fa @ short | 144.71→137.26 / **5.15** / 10.96（5.12/5.31） | 144.71→137.26 / **5.15** / 10.95（5.12/5.31） | ABOVE だが **MARGINAL 縁**（med−5=+0.148pp vs ノイズ ~±1pp・base n=19） |
| fa @ 40k | 231.81→144.40 / **37.71** / 41.35（37.68/38.12） | 231.81→144.41 / **37.70** / 41.35（37.68/38.12） | **clearly ABOVE** |
| fa @ 108k | 390.12→155.29 / **60.19** / 60.21（60.18/59.79） | 390.15→155.29 / **60.20** / 60.21（60.18/59.79） | **clearly ABOVE** |
| gdn_conv @ short | 144.71→139.34 / **3.71** / 9.66（3.68/3.92） | 同左 / **3.71** / 9.66（3.68/3.92） | **BAND 跨ぎ**（med<5・band 上端 9.66）→ 裁定で close・数値保持 |
| small @ short | 144.71→137.62 / **4.90** / 10.78（4.87/5.13） | 144.71→137.65 / **4.88** / 10.78（4.86/5.13） | **BAND 跨ぎ＋MARGINAL 縁**（band 上端 10.78）→ 裁定で close・数値保持 |
| idx_topk @ short/40k | NOT MEASURABLE（R3: LOAD 死 2/2。W4 不実施） | 同左 | **held**（ceiling-unmeasured） |
| copy @ short | NOT MEASURABLE（mid-request 死・リクエスト境界不定） | — | **held**（ceiling-unmeasured） |

- fa trend: short→40k **+32.56pp**、40k→108k **+22.49pp**（dev 同一・ceiling_w4.txt §8）。desk FA
  slice-wall 曲線 8.8→35.8→54.0%と同調（別指標・同量級。K2@40k 37.7% と desk 35.8% の近接は注記）。
- desk screen と measured ceiling の乖離（K4 3.7 vs screen 18.9・K6 4.9 vs 82.2）は D4 の過大帰属
  （co-slice/fusion 頭）として計画済み方向。screen は keep 選別専用（ceiling_w3.txt §9）。
- p10/p90・round 数・acceptance 併記は ceiling_w3.txt §4 / ceiling_w4.txt §4 の [] 内（再抽出 §11-c）。

## 5. 候補順位（オーナー裁定第 3 ＋ plan 規則の機械適用）

| 行級 | 候補（行） | 根拠読み |
|---|---|---|
| **keep（measured ≥5%）** | **fa @ 40k = 37.71%** / **fa @ 108k = 60.19%** | clearly ABOVE（med・両 dev） |
| **keep（measured ≥5%・縁注記）** | **fa @ short = 5.15%** | med ≥5 だが +0.148pp は span ノイズ ~±1pp 内 = **MARGINAL 縁**。感度 line でも 5.12 で不変 |
| **close（measured <5%・median 厳格）** | **gdn_conv @ short = 3.71%** / **small @ short = 4.90/4.88%** | med < 5 で閉じる（裁定第 3）。ただし band 上端（mean 9.66 / 10.78）は跨ぎ — **数値は §13 relay に保持**し次 packet の判断材料とする |
| **close（desk）** | lm_head（K1） | S7-04 desk で排除済（U_prod_max **2.8%** vs 5%・余裕 2.2pp。proxy 比込みの最楽読み。Test T5 で再導出分母でも ≈2.5%・判定反転なし）。owner 確認済みで未測 |
| **held（ceiling-unmeasured）** | **K3 idx_topk** / **K5 copy** | ablation 不能（R3・再現 2/2）。**desk share は 5% ゲート通過とみなさない**（K3=FA と co-slice で U 同一=混在、K5=水増し screen）。**部材への NO-GO ではない**が、ablation-safe な識別 probe か部材分離ができるまで**どの候補も次 packet の候補にしない**。K5: packet-006 が GDN replay copy 部分集合を **1.86% で束縛済**（result-006 NO-GO）。残 copy クラスは先に census split が必要。K3: TOP_K_MASK は fusion 済（packet-002）、残り indexer/top-k 作業は **packet-005 reopen 経路**（単独 packet にしない） |

- 2〜5% の「実装が小さく正確性リスクが低い場合の例外」は**該当ゼロ**（measured 2〜5% 帯は
  gdn_conv/small が該当するが、裁定により band 跨ぎ数値を relay へ運搬して閉じる）。
- 非包含（W8 展開〔案D〕・indexer f16 デカップリング・#34190）は本 packet で**一切評価も実装も
  していない**（§7）。本分解はそれらに上界を与えない — 判断は次 packet/オーナーに残留。

## 6. 判定文の射程（result-006 §8 の前例 — 事実であり提案ではない）

- §4/§5 の全 ceiling は**楽観上界レベルの結論**である（ablation=成分丸ごと除去・matched census-ON
  の保守方向・実装 overhead 不入れ）。したがって:
  - **close 行（gdn_conv/small）**: 「median-primary の ceiling が 5% 未満」であり、この読みが
    成立する限り、**その成分のいかなる設計・実装でも本番形状のこの実測を超える節約は期待できない**。
    close は設計選択に依存しない上界レベルの閉文である。ただし band（mean 読み）が 5% を跨ぐことは
    事実として §13 に保持済みで、跨ぎを有意と見るか否かの前提変更（別 round 形状・別 acceptance 体制）
    があれば再評価の余地は数値として存在する。
  - **keep 行（fa）**: 「上界が ≥5%」であって**実装が ≥5% を達成することの保証ではない**（FA 本体は
    消せない。削れるのは FA 経路の中の特定作業であり、ceiling のような丸ごと除去は非現実）。射程は
    「次 packet 候補として上界_screen を通した」まで。
  - **held 行（K3/K5）**: keep でも close でもない（**測定の欠如**）。desk share による推定を
    ゲート判定に流用しないことは裁定第 3 の宣告。NO-GO の宣言もここには無い。
- 判定は前提シート不変が条件（前提ドリフト時は本結果の射程も失効 — packet 停止条件と同根）。

## 7. 停止条件・制約遵守表

| 項目 | 状態 |
|---|---|
| 計器追加が本番形状を変える | **非発火**。census env `GGML_SYCL_GRAPH_CENSUS` 既定 OFF・`P007_ABLATE` 既定 unset（計測専用ブランチのみ）。機械クローズ: W4 で ablate bin を `P007_ABLATE` unset 実行した base が W2 census2 ビルドと**greedy content_sha256 完全一致**（ceiling_w4.txt §3）= OFF 時に完全非干渉 |
| 前提ドリフト | **報告ゼロ**（S7-01〜S7-08 の全申告にドリフトなし） |
| **非包含条項（W8 展開〔案D〕・indexer f16 デカップリング・#34190）** | **一切実装していない**。機械根拠: 計器 2 ブランチの diff 範囲が測定ドメインのみ（`p006-gdn-fuse..54dfcb425` = census v2 の 5 ファイル / `54dfcb425..7eca679bb` = ablate の 7 ファイル・いずれも ggml-sycl 計器ブロック＋p007_* 新規＋p007_census2/・p007_ablate/ ディレクトリ）。本結果 §4 の上界表はこれらに数値を与えない（§5） |
| merge | **なし**（`p007-census2`/`p007-ablate` は `merge-base --is-ancestor` で NOT-merged 機械確認・§11-g。本締手続直前にも再実行） |
| push | **なし**（認証問題で未達継続・オーナー側 — 地図 §オーナー待ち P-006。ローカル origin/* ref は過去 tip と一致の可能性があるが live origin 未検証） |
| 本番 restart / 本番 llama-server | **不接触**（全窓 guards: svc=inactive。W1/W2 `guards OK` 14+6 行・FAIL ゼロ、W3/W4 pre/post `fail=0`＋per-arm 再照合） |
| `P007_ABLATE` 残置 | **ゼロ**（W3 post: 「ablation never lingers」/ W4 post: env_check green・no P007_ABLATE left in any shell or script default。env は per-run server プロセス内のみ export） |
| R3（ablation 異常終了） | 退避宣言で続行・ハックなし（K3=LOAD 死 2/2、K5=mid-request 死。runs/<arm>/ablation_not_possible.txt）。退避クラスは上界表に「実測なし」と明示（§4） |
| 独立再導出（packet ゲート） | 1 回実施・**乖離 0・pass**（S7-08） |
| 成果物の git 証跡 | `campaign/` 配下に全 bundle コミット済。**`.workflow_doc/` は gitignore 済みで push に届かない**（Test 記録の git 外参照は §0 注記） |

## 8. 資産の処分

| 資産 | 処分 |
|---|---|
| `p007-census2` = `54dfcb425089ee7ff5104aa758c6c2d5db0596d3` | **保持・非 merge・削除はオーナーのみ**（MEASUREMENT ONLY — NEVER MERGE マーカー。p006-gdn-fuse の census に 1 commit で載る加算計器） |
| `p007-ablate` = `7eca679bb94f32ce10cc2a048a5bd41638aa1458` | **保持・非 merge・削除はオーナーのみ**（MEASUREMENT ONLY — NEVER MERGE — NEVER DEPLOY。`p007-census2` の上に 1 commit） |
| 証跡コミット列（`campaign-2026-12`） | `0e0161057`（packet）→ `ac8d511fc`（S7-01）→ `ab407e285`（S7-02）→ `81171249e`（S7-03）→ `75ca6a094`（S7-04）→ `44ced036a`（S7-05）→ `00290194b`（S7-06）→ `761ef3390`（S7-07）→ 本 result-007 の 1 件 |
| Arc 側残置物 | `.packet002/p007-run/s702|s703|s706|s707/`（生 server.log・batch.log）と `.packet002/repo/p007ablate/`（計器ビルド checkout・dirty 0）。読み取り参照先として**保持**（削除指示はオーナーのみ）。RAW-LOG-LOCATIONS.txt 各同梱 |
| 108k fixture | Arc 側（sha `a2324a90..ebcd02`・109,158 tok）。次 packet の再利用可 |

## 9. GPU 実使用合計（timeline.txt から再計算・§11-f コマンド実行済）

| 窓 | 見積（plan §6） | **実測 busy** | 最長無音（見積 / 実測） |
|---|---|---|---|
| W1（S7-02 short+40k census） | 15〜25 分 | **16.5 分** | ~6 分 / **302.3 s**（k40 ON prefill） |
| W2（S7-03 108k） | 40〜75 分 | **56.8 分**（batch 45.4 + OFF probe 区間 11.4。窓全体 span は 72.7 分 — 窓間の desk 休憩を含むので区別） | ~15 分 / **16.9 分**（verify_on wall 1012 s・計器行は生存: max epoch gap 2.53 s） |
| W3（S7-06 ablation short/40k） | 30〜45 分 | **37.6 分** | ~6 分 / **728 s ×2**（K3 R3 load ハング・720 s cap。超過 +2 分×2 を宣言済） |
| W4（S7-07 ablation 108k） | 15〜50 分 | **42.7 分** | ~15 分 / **16.8 分**（base request wall 1009 s・アラート非発火） |
| **合計** | 102〜198 分（1.7〜3.3 h） | **~153.7 分** | — |

- 「busy」= 各窓の BATCH_START→BATCH_DONE と、S7-03 の窓後に単独実行した OFF probe 走（budget 条項内）の
  合計。2026-12-18 12:29Z→12-19 00:37Z の総経過 12.1 時間は窓間 desk を含むので GPU 使用時間ではない。
- 最長無音の超過宣言は W3 のみ（R3 ハング cap・健康走の停滞ではない）。W4 の 16.8 分は 108k 前提
  （plan ~15 分）の範囲内読み。

## 10. Test 注記の運搬（S7-08・verdict=pass は不変。判定を変えない開示のみ）

- **(a)** 分解表 §3/§5 の span「mean」は**方法未開示の二次統計**（med・壁・busy/gap・share は再現済）。
  result-007 は §3 で引用時に分母注記を一行追記（本結果 §3 の注）。数値訂正不要の注記級。
- **(b)** C3 in-window 数えと §5/§7 の in-window 統計に**窓端の行選択差 ≤~0.2%**（元の開示「≤~9 行/腕」の
  範疇。whole-file 数えは全一致）。
- **(c)** C2 の CLS_DELTA/round（例 small +4.09）は **base 正規化窓未開示**による絶対値の窓依存。
  ただし核心（K2/K4/K6 で delta 同一 = accept→reject 路の共通項で ablation クラス非依存）は
  独立検証で成立。
- **所見 2 対応**: 日跨ぎ乖離の表現は §4-4 の対称的表現（±0.1% 級・前例帯 +0.05〜0.27% を含む）に修正済。
- **所見 3**: band 残留候補の境界根拠数（med−5 = fa **+0.148** / small **−0.103・−0.124** /
  gdn_conv **−1.291** pp）は ±0.5pp・band 横断の規則から生データで再導出可能。感度 line（第 1 span
  除去）でも median-primary の分類は不変（fa 5.12 / small 4.87・4.86 / gdn 3.68）。
  なお **gdn_conv の band 跨ぎは mean（warm-up 第 1 span）駆動**で、感度 pair では band 上端 3.92 と
  なる（small の感度 band 上端 5.13 は跨ぎ残存）。close 判定はいずれも不変。
- **所見 4 補足**: p10/p90 は exclusive（R type 6）で全値一致（開示用数値・ceiling 演算に関与せず）。

## 11. 再抽出コマンド（すべてオフライン・読み取り専用・本セッション実行済）

```bash
# (a) ceiling 主値（fa/gdn_conv/small・med/mean・感度 line）
grep -n 'ceiling_med=' campaign/packets/logs/packet-007/S7-06/analysis/ceiling_w3.txt \
                      campaign/packets/logs/packet-007/S7-07/analysis/ceiling_w4.txt

# (b) 5% 分類と band 残留（W3 §7 / W4 §7）
sed -n '126,137p' campaign/packets/logs/packet-007/S7-06/analysis/ceiling_w3.txt
sed -n '67,72p'   campaign/packets/logs/packet-007/S7-07/analysis/ceiling_w4.txt

# (c) fa trend 3 点と desk クロスチェック（W4 §8）、腕 p10/p90・acc（W3 §4 / W4 §4 の [] 内）
sed -n '74,86p' campaign/packets/logs/packet-007/S7-07/analysis/ceiling_w4.txt

# (d) FA slice wall share 8.8/35.8/54.0%（分解表 §4 の dev1 verify 行= F wall）と span med（§3）
grep -n 'n/R=15.9 wall' campaign/packets/logs/packet-007/S7-04/analysis/decomposition.txt
sed -n '34,46p'  campaign/packets/logs/packet-007/S7-04/analysis/decomposition.txt   # §3 span+busy/gap
sed -n '9,15p'   campaign/packets/logs/packet-007/S7-04/analysis/decomposition.txt   # §1 条件タグ+r 比

# (e) K1 排除（§6 lm_head MAX 行）と K3/K5 desk U_prod（§6 MAX 行）
grep -n 'MAX over ctx x device' campaign/packets/logs/packet-007/S7-04/analysis/decomposition.txt

# (f) GPU 実使用合計（timeline.txt から再計算）
python3 - <<'EOF'
import datetime as dt
P='campaign/packets/logs/packet-007/%s/timeline.txt'
ts=lambda l: dt.datetime.fromisoformat(l.split()[0].rstrip('Z')+'+00:00')
w2=open(P%'S7-03').read().splitlines()
w2b=(ts([l for l in w2 if 'BATCH_DONE' in l][0])-ts(w2[0])).total_seconds()/60
vo=[l for l in w2 if 'k108_verify_off start' in l][0]; ve=[l for l in w2 if 'k108_verify_off end' in l][-1]
w2o=(ts(ve)-ts(vo)).total_seconds()/60
for name,w,extra in [('W1','S7-02',0),('W3','S7-06',0),('W4','S7-07',0)]:
    L=open(P%w).read().splitlines()
    m=(ts([l for l in L if 'BATCH_DONE' in l][0])-ts([l for l in L if 'BATCH_START' in l][0])).total_seconds()/60
    print(name, round(m,2))
print('W2 batch',round(w2b,2),'+ off',round(w2o,2),'=',round(w2b+w2o,2))
EOF
# 実測出力: W1 16.54 / W3 37.61 / W4 42.7 / W2 batch 45.4 + off 11.42 = 56.82 → 合計 ~153.7 分

# (g) 資産・非 merge（本締手続直前再実行）
git rev-parse p007-census2 p007-ablate    # 54dfcb425… / 7eca679bb…
git merge-base --is-ancestor p007-census2 campaign-2026-12 || echo census2 NOT-merged
git merge-base --is-ancestor p007-ablate  campaign-2026-12 || echo ablate NOT-merged

# (h) 非包含ゼロ実装（diff 範囲が計器ドメインのみ: census 5 ファイル / ablate 7 ファイル）
git diff --stat p006-gdn-fuse p007-census2 | tail -1
git diff --stat p007-census2 p007-ablate  | tail -1

# (i) guards 全窓緑・P007_ABLATE 残置ゼロ
grep -c 'guards OK' campaign/packets/logs/packet-007/S7-02/batch-report.txt \
                    campaign/packets/logs/packet-007/S7-03/batch-report.txt
grep -n 'fail=0'    campaign/packets/logs/packet-007/S7-06/batch-report.txt \
                    campaign/packets/logs/packet-007/S7-07/batch-report.txt
grep -n 'never lingers\|env_check green\|unset in shell' \
    campaign/packets/logs/packet-007/S7-06/batch-report.txt \
    campaign/packets/logs/packet-007/S7-07/batch-report.txt

# (j) R3 退却（ablation 不能）と W4 の K3 不実施根拠
grep -n 'R3 retreat\|NOT MEASURABLE' campaign/packets/logs/packet-007/S7-06/analysis/ceiling_w3.txt | head
sed -n '8,9p' campaign/packets/logs/packet-007/S7-07/analysis/ceiling_w4.txt

# (k) Test 独立再導出 verdict（git 外・ワークフロードキュメント）
grep -n 'status: pass\|verdict=pass' .workflow_doc/35_test.md | head -2
```

## 12. 10行判定

1. **packet-007 は CLOSED**（オーナー裁定第 3・2026-12-19）。成果物は分解表・上界表・候補順位・
   10行判定（§2 対応表 = 全条項提出済）。速度成果（コード反映）は本 packet に含まれない:
   **merge なし・push なし（push はオーナー）・本番 restart なし**。
2. **分解の実測完遂**（census v2・W1/W2・短文/40k/108k × verify/plain-decode・round 再計数 12/12
   MATCH・被覆 cov_gap=0）: verify span med **144.6 / 231.6 / 390.2 ms**（両 dev 共通・同期床）。
   デバイス別 busy シェアは加算禁止（同時進行）。
3. **分解核: FA の long-context 経路だけが 5% ゲートに残る**。FA slice wall share（A770 verify）
   **8.8→35.8→54.0%**（short/40k/108k）が文脈とともにはげしく膨張し、verify round 内の最大可変成分になる。
4. **実測 ceiling（median-primary・matched census-ON・楽観上界）**: fa@short **5.15%**（keep・
   MARGINAL 縁 +0.148pp vs ノイズ ~±1pp）、fa@40k **37.71%**、fa@108k **60.19%**（clearly ABOVE）。
   トレンド +32.56/+22.49pp は desk 曲線と同調（ceiling_w4.txt §8）。
5. **close（measured <5%）**: gdn_conv@short **3.71%**・small@short **4.90/4.88%** は median 厳格で閉じる
   （裁定第 3）。band 上端 **9.66 / 10.78** の跨ぎ数値は §13 relay に保持（gdn の跨ぎは mean=warm-up
   駆動、small は感度 band 上端 5.13 で残存）。
6. **held（ceiling-unmeasured）**: K3 idx_topk・K5 copy（ablation 不能 R3・再現 2/2）。desk share を
   5% ゲート通過とみなさない（K3=co-slice 混在・K5=水増し screen）。**部材への NO-GO ではない**が
   識別 probe/部材分離まで次 packet 候補にしない。K5 の GDN replay copy 部分集合は packet-006 が
   **1.86%** で束縛済・K3 の TOP_K_MASK は fusion 済（残り indexer/top-k は packet-005 reopen 経路）。
7. **K1 lm_head は desk で close**（U_prod_max **2.8%** vs 5% ゲート・余裕 2.2pp・Test 再導出分母でも
   ≈2.5%・判定反転なし。owner 確認で未測）。2〜5% の例外条項は該当ゼロ。
8. **判定文の射程は楽観上界レベル**（result-006 §8 前例）: ceiling は成分丸ごと除去・実装 overhead
   不入れ・matched 残差は過小方向。**close は設計非依存の上界閉文**、**keep は「上界 screen 通過」まで**
   （FA 本体は消せず実装節約 ≤ ceiling）、held は測定の欠如。
9. **停止条件遵守**: 計器は opt-in（OFF 完全非干渉は content_sha256 で機械確認）・非包含（W8〔案D〕・
   indexer f16 decoupling・#34190）は**一切実装せず**（diff 範囲が計器ファイルのみ）・guards 全窓緑・
   本番 llama-server 全時点 inactive・`P007_ABLATE` 残置ゼロ・R3 退却はハックせず宣言。**GPU 実使用
   合計 ~153.7 分**（W1 16.5＋W2 56.8＋W3 37.6＋W4 42.7・timeline 再計算・見積 102〜198 分）。
10. **資産**: `p007-census2`=`54dfcb425`・`p007-ablate`=`7eca679bb` は**保持・非 merge・削除はオーナーのみ**
    （MEASUREMENT ONLY・§11-g で機械確認）。Test 独立再導出 **pass（乖離 0）**・注記 3 件は §10 に運搬。
    **次 packet への判断は §13 closing relay 単独で可能**。

## 13. Closing relay（独立ブロック — この block だけで次 packet が判断できる）

> ### relay @ packet-007 close（2026-12-19）
>
> **文脈**: 本番構成（premise-sheet §本番構成: Qwen3.8-27B-QSA UD-Q4_K_M・`-sm tensor -ts 6,4`
> B60+A770・KV q8_0/q4_0・DFlash n-max 3・env8・ctx 262144）。decode 床の再導出が終わり、
> **現行構成の実測 ceiling で 5% ゲートに残るのは FA の long-context 経路のみ**。
>
> **ceiling の定義と誤差向き**（引用値はすべてこれ）: `ceiling=(span_base−span_arm)/span_base`、
> span=round head→次 head、デバイス別（非加算）、median-primary・感度=両側第 1 span 除去。
> matched census-ON（水増し一次キャンセル・残差は**ceiling 過小**方向）・**実装 overhead 不入れ**
> （実節約 ≤ ceiling）・ablation 腕は出力無効（受容 0 の instrument 読み）・acceptance 路共通項が
> 絶対値に入る（クラス非依存）・日跨ぎノイズ ±0.1% 級（先例 +0.05〜0.27% を含む）。
> 生証跡: `campaign/packets/logs/packet-007/S7-06/analysis/ceiling_w3.txt`・
> `S7-07/analysis/ceiling_w4.txt`・分解表 `S7-04/analysis/decomposition.txt`。
>
> **ceiling 表 全候補×文脈（med/mean〔感度 med/mean〕%・B60 / A770）と 5% 分類**:
>
> | 候補 @ ctx | B60（感度） | A770（感度） | 分類 |
> |---|---|---|---|
> | fa @ short | **5.15** / 10.96〔5.12/5.31〕 | **5.15** / 10.95〔5.12/5.31〕 | **keep・MARGINAL 縁**（med−5=+0.148pp vs span ノイズ ~±1pp・base n=19） |
> | fa @ 40k | **37.71** / 41.35〔37.68/38.12〕 | **37.70** / 41.35〔37.68/38.12〕 | **keep**（clearly ABOVE） |
> | fa @ 108k | **60.19** / 60.21〔60.18/59.79〕 | **60.20** / 60.21〔60.18/59.79〕 | **keep**（clearly ABOVE） |
> | gdn_conv @ short | **3.71** / **9.66**〔3.68/3.92〕 | **3.71** / **9.66**〔3.68/3.92〕 | **close**（median 規則・裁定第 3）。band 上端 **9.66** は跨ぎ — 感度 pair では 3.92（跨ぎは第 1 span warm-up 駆動） |
> | small @ short | **4.90** / **10.78**〔4.87/5.13〕 | **4.88** / **10.78**〔4.86/5.13〕 | **close**（median 規則・裁定第 3）。band 上端 **10.78** は跨ぎ — 感度 band 上端 5.13 でも跨ぎ残存。target+drafter 合成皿 |
> | idx_topk @ short/40k/108k | NOT MEASURABLE（R3: LOAD 死 2/2。load は ctx スケーリング前なので 108k 再試行は無意味。W4 不実施） | 同左 | **held**（ceiling-unmeasured） |
> | copy @ short | NOT MEASURABLE（mid-request 死・リクエスト境界不定。完全 round が数個しか取れず） | — | **held**（ceiling-unmeasured） |
> | lm_head（K1） | desk band U_prod_max **2.8%**（5% ゲートに余裕 2.2pp・未測・desk 排除） | 同左 | **close（desk）** |
>
> **fa trend（keep 行の背景）**: 5.15→37.71→60.19%（short→40k→108k・+32.56/+22.49pp）は desk FA
> slice-wall share 8.8→35.8→54.0%（A770 verify）と同調単調増加。**FA の long-context 経路だけが
> 5% ゲートに残る**（ceiling レベルの結論。FA 本体は消せない — 実装節約 ≤ ceiling で、keep の射程は
> 「上界 screen 通過」まで）。
>
> **band 跨ぎ数値（close 済み・次 packet の判断材料として保持）**: gdn_conv band=[3.71, 9.66]
> （med−5=−1.291pp）、small band=[4.88, 10.78]（med−5=−0.103/−0.124pp）。規則（median-primary・
> ±0.5pp MARGINAL・band 横断）は感度 line でも再導出可能で分類不変。跨ぎを再評価する前提は
> 「別 round 形状・別 acceptance 体制」等で、その場合は ceiling_w3.txt §4/§7 を直接再読すること。
>
> **held 行の条件（昇格の前提）**: (1) **desk share を 5% ゲート通過とみなさない** — K3 の desk U は
> FA と co-slice（F slice 共有）で同一値 = FA の寄与が混在、K5 の desk U（81.6% screen）は水増し
> screen で実測 ceiling の代替不可。(2) 昇格には **ablation-safe な識別 probe か部材分離**が必要
> （K3: indexer と top-k/mask を FA なしで切り出す計器。K5: copy クラスの census split）。
> (3) K5 の部分集合（GDN replay copy）は packet-006 が **1.86% で束縛済**（NO-GO 裁定済・超える設計は
> 期待できない）。K3 の TOP_K_MASK は packet-002 で fusion 済 — 残り indexer/top-k 作業は
> **packet-005 の reopen 経路**（単独 packet にしない）。
>
> **非包含（packet-007 では実装も評価もゼロ・判断は残留）**: W8 展開（案D）・indexer f16 decoupling・
> #34190。本分解はこれらに上界を与えていない。
>
> **資産・制約**: `p007-census2`=`54dfcb425`（census v2）と `p007-ablate`=`7eca679bb`（ablation mask）は
> MEASUREMENT ONLY・保持・非 merge（削除はオーナーのみ）。計器の再使用は可能だが merge 済み製品コードは
> 存在しない（キャンペーンの速度成果は packet-002 TOP_K_MASK のまま）。push はオーナー側。
