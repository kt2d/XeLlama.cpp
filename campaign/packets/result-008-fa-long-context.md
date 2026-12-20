# result-008 — packet-008 FA long-context 経路の削減: CLOSED

- 締手: 2026-12-20 · S8-11（dispatch #86・Implement）· 上流 = plan §S8-11（内容必須・受理条件）+ packet-008 条項 + Test 正式 verdict（S8-10・verdict=pass・乖離 0）。
- commit 連鎖（`campaign-2026-12`・push 無）: 証跡 9 件 `9225e9dff`(S8-01) → `d85644ed3`(S8-02) → `fe25f3451`(S8-03) → `3e6aeee4e`(S8-04) → `234fc555b`(S8-05) → `6b470bb6e`(S8-06) → `a50d1ed5c`(S8-07) → `8d7feed43`(S8-08) → `c03ae3045`(S8-09)。本ドキュメントと再抽出 bundle（`logs/packet-008/S8-11/`）と packet ファイルの追跡化は本締 commit（git log 参照。自己_hash は書かない）。tip 直前再確認 = `c03ae30458588c8da5edcdfc1820000f205c84bf`。
- **git 外の正本の明示**（result-007 §0 と同じ開示）: `35_test.md`（S8-10 正式検証）・`10_plan.md`・`20_challenge.md`・`40_code_review.md`・`90_next_actions.md` は git 管理外のワークフロードキュメント。本文からの引用は作業ツリーの該当ファイルに原本がある。
- 引用数値は**すべて本セッションで生証拠から再抽出**（§12 の bundle `reextract.sh`/`reextract_out.txt`・rc=0・読み取り専用）。表示丸め（例「+27.28」）ではなく生値（+27.274/+27.275）を正文とする。

## 1. 判定の経緯（手続の軌跡）

dispatch #73〜#86（S8-01〜S8-11・うち CR/Challenge ゲートが S8-02C #75 / S8-06C #80 / S8-07C #82・Test 正式検証 S8-10 #85）。

1. **S8-01（桌面 #73）**: FA 発火選択条件の file:line 表 + 12 胞発火仮説（gather=decode のみ・`n_kv≥5120` で 2560 行読・prefill ゲート閾値 132,096 が ≤108k の verify を dense full-n_kv に残す・A770 verify=TILE+F16）。env 訂正 1 件（`SPARSE_FA` default=0。env8 は `=1`+`PREFILL=32`）。
2. **S8-02（#74）+ CR ゲート #75【PASS】**: `p008-probe@9d4a7a986`（census v2 の純加算 col 54–64・env `GGML_SYCL_FA_PROBE` default OFF・fail-CLOSED rc=134・新規 SYCL kernel ゼロ）。CR 独立再測定で受理条件①〜⑥充足・deviation 申告 4 点承認・軽微な数値不正確 1 件は F-07 として運搬（+1016 → 実測 +1065）。
3. **S8-03（GPU 窓 W1・#76）**: short/40k の decode/verify + censoff + L2 再走。ここで **R1 裁定発火**（C1 の anom 判定は FA 行（`fa_q_rows≠−1`）に読む、Row 追認・S8-04 以降のゲート読み正典）。
4. **S8-04（GPU 窓 W2・108k・#77）**: 108k canon 確立（rounds 12/12・sha `a2433232ff18…f3df72`・acceptance 20/30・meanlen 3.00）。
5. **S8-05（桌面・#78）**: 作業 1 成果物 = 発火・読み量正典表（§3）。再実行可能スクリプト付き（本締で再実行し byte-identical 確認）。
6. **S8-06（#79）**: 4 案比較設計メモ → **案③（既存 sparse FA 経路の decode 側発火条件修正）選定**。S8-06C Challenge（#80）は**反証不成立＝選定維持**、ただし F-01〜F-09 の是正・付記（§4）。
7. **S8-07（#81）+ CR ゲート #82**: `p008-fa@fa6f0e67f` 実装（env `GGML_SYCL_SPARSE_FA_QMAX`・default 1=現行ゲート厳密一致・strict parse・cap 8・fail-CLOSED）。unit 62,500 checks / 0 failures。
8. **S8-08（GPU 窓 W3・40k・#83）**: warm 腕で**継承 S8-04 FATAL `sparse∧{7,8,9}` が 192 行発火・計測前停止（fail-safe 正常）**。源码裁定 = relaxed gate の設計経路（q==1 のみ時代の旧前提）。**Δ1** として `s808_c1_gate.sh` dual mode（base=S8-04 canon byte-exact／gate=合法ペア表）に修正・実 TSV で回帰双向証明。W3 完走・40k ゲート PASS。返答末尾に **D6 昇格向け数値の申し出**（事実として留置）。
9. **S8-09（GPU 窓 W4・108k・PRIMARY・#84）**: **PRIMARY GATE PASS +53.96%/+53.96%**（§5）。S8-06 モデル band 上限超過 → 判定語は「実測確定」とする裁定が dispatch で確約済。
10. **S8-10（Test 正式検証・#85）**: 生 census TSV から新規スクリプトで独立再導出（既存 analyzer 不開封）・**verdict=pass・乖離 0**（表示レベル注記 2 件のみ・§11）。結論文推奨文言を確定。

## 2. packet 成果物条項の対応表

packet 条項（逐語: 「発火・読み量表 + 設計メモ + diff + 測定ログ + 10行判定。各 GPU 窓の予想所要時間と最長無音区間を明記すること」＋作業 1〜3・停止条件）。

| 条項 | 充足先（生証跡） | 本締での再抽出検証 |
|---|---|---|
| 発火・読み量表（作業 1: 発火カーネルと選択条件／top-k 行数・mask 密度・実読 KV バイト／無駄読み倍率／デバイス別 FA 時間と片側待ち） | S8-05 `analysis/fa_reads.md`（commit `234fc555b`）＋選択条件表 S8-01（`9225e9dff`） | bundle (i): `fa_reads.py` 再実行 rc=0・FAIL COUNT=0・committed 証跡と **byte-identical** |
| 設計メモ（作業 2: 4 案比較・各案に期待削減/正確性リスク/実装量・1 案に絞る） | S8-06 `analysis/design_memo.md`（`6b470bb6e`）＋ Challenge 反証記録 `20_challenge.md §S8-06`（git 外） | bundle (j): 物差し・band・閾値・到達条件の锚文を行番号付き抽出。§4 要約 |
| diff（作業 3） | `p008-fa@fa6f0e67f`（本番 ggml/ 3 files **174+/9−**）＋計器層 `p008-probe@9d4a7a986`（12 files 1065+/2−）。CR 二門 PASS（#75/#82） | bundle (l): `git diff --shortstat` 再計数一致 |
| 測定ログ（作業 3） | `logs/packet-008/{S8-03,S8-04,S8-08,S8-09}/arc_evidence/`（timeline・requests.jsonl・census TSV・batch.out・guards・JIT・VRAM）＋`analysis/analysis-out.txt` | bundle (a)(c)(e)〜(h)(m)(n): ゲート値・行数・発火・正体・guards を生ファイルから再抽出。analyzer FAIL summary 両窓 none |
| 10行判定 | 本 §13 | §13 の各値が §5〜§10 経由で生値に接続 |
| 各 GPU 窓の予想所要時間・最長無音区間の明記 | plan §5-6 の事前見積（エンベロープ 130–210 分・窓別無音見込み）を各 dispatch が運搬。実績との対照は本 §10 | bundle (k): timeline.txt から再計算（173.6 分・窓別最長 in-request 無音） |
| 作業 3 受理: 速度ゲート（108k ≥10%／40k ≥5%。届かなければ理由と実測上界で閉じる） | 本 §5 — **両ゲート PASS**。未達分岐（上界記録でクローズ）は不使用 | bundle (a) 生値。Test 独立再導出 乖離 0（§11） |
| 作業 3 受理: 正確性（greedy 一致・needle（異常帯含む）・top-k 選択の不変・許容範囲事前宣言） | 本 §6 — greedy sha 完全一致（宣言不要だった。F-01 リスク記録は保持）・needle 3/3・選択不変は複合証拠として宣言済み射程 | bundle (d)(g)(h) |
| 作業 3 受理: acceptance / mean len 併記・round 時間で判定 | 本 §5（median round-time primary）＋§6（acceptance identity） | bundle (a)(h) |
| 作業 3 受理: opt-in env・default off・本番形状不変 | env 2 つ default OFF（`GGML_SYCL_FA_PROBE`/`GGML_SYCL_SPARSE_FA_QMAX`=1）・JIT 398 files/731,680 kB 全窓不変・census col 純加算 | bundle (m) |
| 停止条件（ドリフト・正確性崩れ・計器が本番形状を変える場合は止める／行数・ノード数は生ファイルで再計数） | 本 §8 — 停止は 2 回（R1・Δ1）とも計測前 fail-safe で、裁定後に再開・完走。再計数の実例: 192 行の再数え（§8） | bundle (f): abort TSV を再展開して 192 を再確認 |
| 停止条件（merge・本番 restart は owner のみ。計測資産は保持・非 merge） | 本 §9 — 3 分岐とも NOT-merged・remote-contains ゼロを実測。restart 無し。push 無し | bundle (l) |

## 3. 発火・読み量表（作業 1 正典の要約。正本 = S8-05 `fa_reads.md`・値は生 TSV 再抽出）

**修正前の発火（本番形状・B60+A770 split 6,4・UD-Q4_K_M・QSA・KV q8_0/q4_0・DFlash n-max 3）:**

| 系統 | 発火 kernel | 読み | 無駄読み倍率 `[実測]` |
|---|---|---|---|
| decode（q=1・`n_kv≥5120`） | 既存 sparse gather（A770 q=2 VEC / q≥3 TILE の級は decode に無関係） | eff 2560 行（実要 2051 行） | **1.248×**（40k・108k 同値） |
| verify q=2〜4 @40k | dense TILE（full n_kv 40,192 行。prefill ゲート閾値 132,096 以下） | 639,723 行・1,015.2 MiB/dev | **19.60×** |
| verify q=2〜4 @108k | 同上（full n_kv 109,312 行） | 1,606,443 行・2,549.3 MiB/dev | **53.30×**（top-k 実要 52.08 MiB 比） |

- MEASURED-CORRECTION-2（正典尾部）: 108k verify で 15/191 prod 行は q=1 full-reject 丸の sparse 行（dispatch は q_rows キー）。
- FA slice wall share: short 8.8% → 40k 35.7% → 108k **54.2%**（S8-05 再確認・packet-007 分解表 35.8/54.0 と整合）。
- **片側待ち**: 108k verify span（同期共通 ~390 ms/round）で A770 busy 68.5% / B60 busy 21.1% → **B60 gap 78.9% が片側待ち**（A770 律速）。その A770 側の実体が FA 皿 54.2%（dense full 読み）。40k も同型（B60 gap 73.4% / A770 F share 35.7%）。decode は両デバイス busy 43〜49% で片側待ちなし。
- **修正後の発火（ゲート ON・W3/W4 実測）**: 読み幅 q=1/2/3/4 = **2560/4608/6656/8704**・発火閾値 5120/9216/13312/17408（q=3 行は F-04 追記・unit のみ）。@40k gate: **q4×352 / q2×32**。@108k gate: **q4×352（dev0 br1 / dev1 br9・eff 8704 厳密）+ q1×32 legacy leg（base↔gate 同一）**。base 腕に leak ゼロ。DEBUG h_cnt q4 [2350..5620] > cap 2051（union 実作動）・OVERFLOW 0/384・境界違反 0。

## 4. 設計メモ要約（S8-06・案③選定）と Challenge（S8-06C）

- 物差し（memo §1）: ゲート必要削減 = **38.97 ms/round @108k・11.63 ms/round @40k** `[論理]`。
- 4 案比較（memo §3）から**案③「既存 sparse FA 経路の decode 側発火条件修正」選定**。期待削減 = 上界 **45.3%@108k（176.7 ms）／保守 1/3 で 15.1%**・上界 **25.1%@40k（58.4 ms）／保守 8.4%**。ゲート到達条件 = naive 節約の **22%@108k・20%@40k** 実現。実装量 50〜150 行級の見込み（実測 174+/9−・超過はコメント密度で S8-07 が軽微 deviation 申告）。
- 非採用 3 案の棄却理由（数値/明文）: ①row-list/gather 新設＝案③比限界利得 0.65% span で実装量・リスクに被支配。②block-sparse＝中性モデルでゲート未達（40k ≈0%・108k 0.43%・64 粒度でも 40k 1.4%）。④split-K/デバイス分割＝読みバイト不変＋reduction 順変更見返りなし／`-ts` は premise 固定 config（オーナー裁定事项）。
- **Challenge §S8-06**: 選定自体は**反証不成立（維持）**。織り込み採用: **F-01**（「設計上 bit-identical・宣言不要」の論拠は不成立 → 結論は採用、ただし no-tolerance 維持＋宣言不要は実測命題＝リスク記録として残す。オーナー拘束 F-01）、**F-02**（≥62k の greedy sha 計器既知非信頼 → README §5-1 の base 再現 control を手順化。非発火で終了）、**F-03**（緩和ゲートの欠落条件 3 点 → S8-07 仕様必須追記＝strict parse/fail-CLOSED/cap 8）、**F-04** 注意点（級同一でも形状新しさ残る → JIT desk 点検）、**F-06**（算術再現一致・モデル未定量 1 件名指し）、**F-07**（JIT・ウォームアップは窓内取り込み）。F-05/F-08 は所見成立＝反証不成立。F-09 は plan §D6 の読み方明確化（Info）。オーナー拘束 = F-01/F-02/F-03/F-06/F-07。
- **band の射程**（Test 注記 2・§11）: 15.1–45.3% は線形タイル A1+gather-cap A2 の**advisory 予測**。108k 実測 +53.96% は上限を **+8.6pp 超過**（モデル過小評価・ゲート下限到達判定には無影響）。**45.3% を実現値の上限であるかのような引用は不可。**

## 5. ゲート結果（作業 3 主判定・median round-time primary）

生値は `analysis-out.txt §8`（bundle (a)）。Test 独立再導出で乖離 0（§11）。

| 窓 | matched | base med→gate med (ms/round) | 削減 med（生） | 感度 line | mean | ゲート | 判定 |
|---|---|---|---|---|---|---|---|
| W4 108k（PRIMARY） | n=11/デバイス（rounds 12/12=S8-04 canon） | 389.48→**179.32**（−210.2 ms） | **+53.959%/+53.958%** | +53.956%/+53.955% | +49.946%/+49.945% | ≥10% | **PASS（5.4 倍の余白）** |
| W3 40k | n=11/デバイス | 232.27→**168.92** | **+27.274%/+27.275%** | +27.325%/+27.324% | +24.363%/+24.361% | ≥5% | **PASS（5.5 倍の余白）** |
| W3 short（退行ガード） | n=19/デバイス | 145.09→144.78 | +0.218%/+0.215% | 同値 | −0.11% | 悪化 ≥2% で計上 | ok（退行なし） |

- 判定は**round 時間**（span 同期床を含む）。acceptance / mean len の併記は §6。
- 40k headline は表示二段丸め「+27.28」ではなく**生値 +27.274/+27.275 を正文**とする（Test 注記 1 対応）。
- クロス窓整合: W4 base 1011.1 s vs S8-04 w2 1009.3 s = ×1.0018（R6 day-drift・informational）。W1 摂動: probe-L1 ON 302.3 vs OFF 302.1 s = ratio 1.0006。

## 6. 正確性と身元（packet 作業 3「正確性」条項の充足）

- **greedy content sha 完全一致**（base・gate・warm 全腕 × 全コンテキスト、S7-03 系譜と）: 40k `d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8`、108k `a2433232ff18aa7c…f3df72`（=S8-04 canon・D6 担保連鎖 S7-03 まで保持）、short `ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630`。**F-02 由来の base 再現 control（README §5-1）は非発火**（`sha_arbitration*`/`base_replay*` 証跡ゼロを実測確認）。数値差が出た場合の許容範囲宣言は不发動で正当（差ゼロ）。
- **acceptance / mean len identity（base↔gate）**: 108k **20/30・3.00**（=S8-04 canon）、40k **20/31・2.82**、short **44/57・3.32** — すべて IDENTICAL。
- **needle（異常帯含む）**: W3 で 3/3 found（early-short 32.0 s / late-long 265.7 s / early-long 311.8 s・gate 腕）。W4 再走なし（窓節約・速度数値に非算入）。
- **top-k 選択の不変**: 独立 digest 計器は無い。選択不変性は**複合証拠**（eff=PAD 厳密・OVERFLOW 0・sha/acceptance 完全一致・q1 脚逐次一致・Δ1 合法ペア表の実 TSV 保持）として宣言射程（§7 射程 1）。
- unit: `TEST_S807_GATE_OK: 62,500 checks, 0 failures`（combined firing table 含む）。

## 7. 判定文の射程（事実であり提案ではない）

判定語は**実測確定**（§13）。ただし以下は結論文に名指しで随行する射程である（Test S8-10 が result-008 結論文に名指し推奨した 7 項目・逐語評価は `35_test.md §S8-10`）:

1. 選択不変性は複合証拠（per-row selected-id digest 計器なし。W4 で h_cnt 跨腕 DEBUG 突合未実施）。
2. byte-identity は単一コーパス実測（seed 1234）。F-01 のとおり bit-identical は設計保証外＝実測であり証明でない。no-tolerance 維持が正しい射程。
3. q=3 級は GPU 未走行（コーパス q∈{1,2,4}・unit 62,500 表のみ・Δ1 表の q3 行は未実踏）。
4. needle は W3 のみ（W4 再走なし・速度数値に非算入で一貫）。
5. 1 窓 1 matched ペア（窓内リピートなし。日跨ぎ drift は R6 informational〔×1.0018 等〕で 5.4 倍マージンに比小）。
6. q=1 脚は 40k で vacuous（seed 1234 で q1 verify ラウンド発生せず。q1 レガシー同一性の実証は 108k が担う）。
7. モデル band との乖離方向: 実測は band 上限を +8.6pp 超過（過小評価方向）。band は advisory 予測で、判定（下限到達）に無影響。

## 8. 停止条件・制約遵守表

| 条件 | 遵守 | 実測根拠 |
|---|---|---|
| 前提ドリフト／正確性／計器が本番形状を変える場合は止めて報告 | 停止 2 回とも**計測前 fail-safe**で裁定後完走。早期 exit 分岐（ゲート未達・上界記録）は不使用 | R1（S8-03・anom 判定は FA 行に読む／v2 ゲートで arm1 再ゲート PASS）と Δ1（S8-08・下記）|
| 同: 具体例 Δ1 | warm 腕で継承 S8-04 FATAL `sparse∧{7,8,9}` が** 192 行**発火し事前停止（rc=41）。源码裁定=relaxed gate の設計経路。修正=`s808_c1_gate.sh` dual mode（base=S8-04 canon byte-exact／gate=合法ペア表 `{q1:{1,2},q2:{1,8},q3:{1,9},q4:{1,9}}` ∧ sparse+{4..7} FATAL ∧ sparse∧4<q<32 FATAL）・回帰双向証明。**192 を abort TSV から再数え確認**（bundle (f)） | `census-aborted1/` 保持＋再数え |
| 行数・ノード数の生ファイル再計数 | 遵守 | 192 行再数え・発火 q4×352 等の ride 表再抽出（(e)）・fa_reads 再実行 byte-identical（(i)） |
| 計器が本番形状を変えない | census col 54–64 は host-only・**新規 SYCL kernel ゼロ**（JIT cache **398 files / 731,680 kB** が build〜全窓で不変・両窓） | (m) `jit_steady.txt` |
| env default OFF・fail-CLOSED | `GGML_SYCL_FA_PROBE` 未設定/0=OFF（不正値 rc=134）・`GGML_SYCL_SPARSE_FA_QMAX` default 1=現行 Q==1 ゲート厳密一致（strict parse・不正値は起動拒否・cap 8） | S8-02 CR #75 / S8-07 CR #82 |
| guards・身元 | W3 guards OK 15（batch 14＋phase0 1）・bin re-check MATCH 7。W4 guards OK 8（batch 6＋phase0 1＋postwindow 1）・身元 5 種（batch.out 3＋phase0_bin 1＋postwindow 1）。計測 bin は **p008-fa-meas build 12990@`d29ab46d5`**（probe＋fa cherry-pick・MEASUREMENT ONLY）。p008-fa 13008・probe 12989 の sha 混入ゼロ | (m)・各 TASK-S8-08/09 |
| VRAM | W4 全腕 min_free: B60 3.18 GiB / A770 2.29 GiB・max_used 20.73/13.61 GiB（n=200/腕） | (m) |
| merge・本番 restart・push は owner のみ |  restart 無し（全 arm は窓専用起動）。push 無し（tip は origin より 9 commit ahead のまま・remote-contains ゼロ実測）。merge 無し（§9） | (l) |
| analyzer 判定 | 両窓 FAIL summary **none** | (n) |

## 9. 資産の処分

- **`p008-probe@9d4a7a986`**（build 12989・col 54–64 計器層・MEASUREMENT ONLY/NEVER MERGE）: 保持・非 merge。
- **`p008-fa@fa6f0e67f`**（本番変更候補・ggml/ 3 files 174+/9−・commit タグに「promotion is OWNER-ONLY per plan D6」）: 保持・非 merge。**昇格可否の判定は OWNER のみ（D6）。本文書は判定しない。**
- **`p008-fa-meas@d29ab46d5`**（build 12990・probe への cherry-pick・測定専用）: 保持・非 merge（将来も NEVER MERGE）。
-  ancestry/remote 実測: 3 分岐＋`p007-census2` すべて `campaign-2026-12` に **NOT-merged**・`git branch -r --contains` ゼロ（bundle (l)）。
- 証跡 commit: §0 の 9 件＋本締 commit（packet ファイル追跡化・result-008・`logs/packet-008/S8-11/` bundle）。packet-008 ファイル自体は生成時から untracked だったが本締で追跡化（packet-007 の追跡化前例 `0e0161057` と同手）。作業 scratch `.packet-s808/` は untracked のまま据え置き。
- **D6 昇格申し出（事実の留置のみ・解釈せず）**: S8-08 返答末尾「+27.3%≈5.5 倍・精度 3/3」（40k 段階）→ S8-09 で 108k **+53.96%≈5.4 倍**（sha/acceptance 完全一致）が加算。オーナー裁定（昇格・merge・本番 restart）への入力はこれで揃う。**判定はオーナーのみ。**

## 10. GPU 実使用合計（timeline.txt から再計算・bundle (k) 実行済）

| 窓 | span（分） | 最長 in-request 無音 | 備考 |
|---|---|---|---|
| W1 (S8-03) | 36.81 | **302.3 s**（k40 verify・census-ON 40k prefill） | 1116 s の上限ギャップは R1 裁定停止区間＝GPU 空（無音に不算入） |
| W2 (S8-04) | 51.64 | **1009.4 s**（16.8 分・108k prefill） | 計画 ~17 分内 |
| W3 (S8-08) | 33.48（完走 batch） | **609.7 s**（10.2 分・needle gate 腕） | 中断 2 試行含む占有 70.6 分（エンベロープ計上は完走 span） |
| W4 (S8-09) | 51.65 | **1011.1 s**（16.9 分・base 108k prefill） | |
| **合計** | **173.6 分** | — | **承認エンベロープ 130–210 分内** |

## 11. Test 注記の運搬（S8-10・verdict=pass・乖離 0 は不変。判定を変えない開示のみ）

1. **40k headline の二段丸め**: TASK-S8-08 の表示「+27.28」は +27.275 の再丸め。→ 本文書は生値 +27.274/+27.275 を正文とし、§13 推奨文言も Test 指定の「+27.27%/+27.28%（生値 …）」表記を保持。
2. **band 超過のラベリング**: +53.96% vs band 上限 45.3%（+8.6pp 超過）はモデル過小評価。band を実現値上限として引用しない。→ §4・§7-7・§13 に反映。

## 12. 再抽出コマンド（bundle・すべてオフライン/読み取り専用・本セッション実行済 rc=0）

- `campaign/packets/logs/packet-008/S8-11/reextract.sh`（コマンド本体・(a)〜(n)）
- `campaign/packets/logs/packet-008/S8-11/reextract_out.txt`（全出力の逐語保存・209 行）

節対応: (a) ゲート生値両窓 (b) Test 正式 verdict と推奨文言（git 外） (c) 行数×列数・rounds (d) sha 系譜＋control 非発火 (e) ride/発火表両窓 (f) Δ1 の 192 行再数え (g) OVERFLOW/h_cnt (h) 腕別 facts・acceptance identity (i) S8-05 canon 再実行（byte-identical 判定含む） (j) 設計メモ锚 (k) GPU 実使用合計 (l) 資産・非 merge・非 push・diff (m) JIT/VRAM/guards/身元/unit (n) analyzer FAIL none。

## 13. 10行判定

1. **ゲート到達は実測確定**。108k verify matched round-time 削減 **+53.96%/+53.96%**（median primary・B60/A770・389.48→179.32 ms/round。感度 line +53.96/+53.96・mean +49.9）で ≥10% ゲート **PASS**。
2. 40k は **+27.27%/+27.28%**（生値 +27.274/+27.275・感度 +27.32/+27.32・mean +24.36）で ≥5% **PASS**。short +0.218/+0.215%（計上線 2% 未満＝退行なし）。
3. Test 独立再導出（S8-10・生 census TSV から新規スクリプト・既存 analyzer 不開封）**乖離 0**。
4. greedy content sha は全腕 S7-03 系譜と**完全一致**（base 再現 control 非発火・D6 連鎖保持）。
5. acceptance identity base↔gate 完全一致（108k 20/30・3.00=S8-04 canon／40k 20/31・2.82／short 44/57・3.32）・needle 3/3（W3・異常帯含む）。
6. 判定語はいずれも**実測確定**（モデル band 15.1–45.3% は advisory 予測で、108k 実測は上限を +8.6pp 超過＝モデル過小評価。band 引用時は上限として使わない）。
7. 射程: 選択不変は複合証拠（digest 計器なし）／byte-identity は単一コーパス（seed 1234）実測・保証でない／q=3 級は unit のみ・GPU 未走行／needle は W3 のみ／1 窓 1 matched ペア（drift は R6 informational・マージン比無視可能）／q=1 脚は 40k で vacuous（108k が担う）。
8. 設計修正は **Δ1**（relaxed-gate 合法ペア表・dual-mode ゲート・回帰双向証明）の 1 件のみ。R1 読み（anom 判定は FA 行）が正典。停止は 2 回とも計測前 fail-safe で完走。
9. GPU 実使用 **173.6 分**（承認エンベロープ 130–210 内）。「無駄読み 53.30×/19.60×」は verify dense full 読みの実測として確定し、ゲート ON で eff 8704 厳密・sha 差ゼロに解消。
10. **packet-008 CLOSED**。計測資産（`p008-probe`/`p008-fa`/`p008-fa-meas`）は保持・非 merge・非 push 実測。D6 昇格申し出数値（40k +27.3%≈5.5 倍・精度 3/3＋108k +53.96%≈5.4 倍・完全一致）は**事実として留置**、裁定はオーナーのみ。

## 14. Closing relay（独立ブロック — この block だけで次 packet が判断できる）

> **状態（2026-12-20・`campaign-2026-12` tip=`c03ae3045`＋本締 commit・push 不可は継続〔オーナー側認証待ち P-006〕・全分岐非 merge・本番 restart 無し）。**
> packet-008 は FA long-context 経路の無駄読みを閉じる目的で開始し、**両ゲート実測到達で CLOSED**。機構は `GGML_SYCL_SPARSE_FA_QMAX`（default 1=本番不変）で既存 sparse FA gather に verify(Q=2..4) を通す**発火条件緩和のみ**（本番 diff 174+/9−・`p008-fa@fa6f0e67f`・CR 二門 PASS・unit 62,500/0）。実測（matched・median primary・B60/A770）: **108k verify 389.48→179.32 ms/round（+53.96%）、40k 232.27→168.92（+27.27%）、short 不変（+0.22%）**。正確性差ゼロ（greedy sha 全腕 S7-03 系譜 exact・acceptance identity 完全・needle 3/3）。無駄読みの正体は dense full-n_kv verify の **53.30×@108k／19.60×@40k** で、A770 律速の片側待ち（B60 gap 78.9%）が床の内訳。Test 独立再導出 乖離 0。既知の残り物（次 packet の入力）: (a) **D6 昇格申し出が未裁定**（40k +27.3%≈5.5 倍・108k +53.96%≈5.4 倍・精度 3/3。昇格/merge/本番 restart はオーナーのみ。昇格時の本番形状での再実測は本 packet の射程外）、(b) **ゲート ON 状態の床の分解表は未作成**（残存 floor の次のレバーは未知。FA 以外の分解は packet-007 時点の dense 前提）、(c) q=3 級は unit のみで GPU 未走行、(d) per-row selection digest 計器は存在せず、(e) 窓見積・エンベロープ運用（実 173.6/130–210）と R1/Δ1 正典（dual-mode ゲート）は再利用可能。計器資産（probe col 54–64・analyzer・sha 系譜・JIT 398 files 定常）は保持済。
