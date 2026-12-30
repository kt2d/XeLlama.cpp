# result-009 — packet-009 QMAX=4 本番化後の床の再導出: CLOSED — 結末 = **pause for production observation**（オーナー裁定 2026-12-21）

packet-009-post-qmax-floor を **オーナー裁定（2026-12-21・セッション内・結末二択）により result-009 で締結**する。
結末は「次の packet を 1 つ」ではなく **pause for production observation**（§11 に逐語趣旨を写す。次 packet は選ばない）。
判定の本質は一つ: **QMAX=4 本番形状で verify round 域の計測側 ≥5% レバーは fa 平台（実測取り込み済み）として閉じ、
≥5% の証拠線を通る次候補が 1 つも無い**。よって実セッション観測へ移るのが裁定された結末である。

- 本番身元（正典）: build **13015 @ `2badfc287`**・system_fingerprint **`b13015-2badfc287`**・
  `libggml-sycl.so` sha256 `c4319491505889aa2b3e647d1c784ae621d051a276f920db79d0aaa17fbaf6ed`
  （正本 = `campaign/packets/logs/packet-009/PREMISE-CORRECTION.md`。昇格記録 13014@`1d0d5c21d` との差は
  tip ビルドの期待差で drift ではない）。env 正典 = `packet-008/PROMOTION-RECORD.md` §3（env8 + `GGML_SYCL_SPARSE_FA_QMAX=4`）。
- 計器 bin: `p009-probe`=`2449a2a23`（W1–W3）・`p009-ablate`=`98dc8b9aed54…`（W4–W5・コード変更ゼロ/ラッパ運搬のみ）。
  両ブランチ **Arc 限定・MEASUREMENT ONLY — NEVER MERGE**（§15）。ablation 腕のモデル出力は設計上無効。
- 証跡の正本（git 上）: `campaign/packets/logs/packet-009/{S9-01..S9-12}/`。Test 独立再導出 =
  `.workflow_doc/35_test.md` §S9-11（verdict=**PASS**・110 項目 MATCH・乖離 0・git 外 — push に届かない注記）。
- **push はオーナー**（認証 publickey 未達継続・§14(b)）。本締 commit でローカル `campaign-2026-12` は
  origin より先行継続（締結後 ahead 17）。merge・tag・本番 restart なし（全 step でオーナーのみ）。
- 本番 llama-server: 窓シリーズ全期間 **inactive のまま非接触**（§8）。**pause 条項の実行前提 = オーナー restart**（§14(a)）。

## 1. 判定の経緯（手続の軌跡）

1. **S9-01（本番観測・読み取りのみ）**: 停止条件発火 — 前提「本番 QMAX=4 稼働中」に対し実測 inactive
   （05:55 UTC SIGTERM stop 签名）。その後オーナーが **swap 運用の一部**と確認し、身元を 13015@`2badfc287` に
   確定（PREMISE-CORRECTION §a/§d）。以後の窓は「本番 inactive・連続解放（オーナー裁定）・窓毎 guards 読み取り緑」で実施。
2. **S9-02〜S9-04（机＋計器）**: p007 資産の QMAX=4 系譜処理設計（D2 canon 3 点）→ `p009-probe`（sub ラベル
   ストリーム＋B1 skip ゲート。CR ゲート S9-04C PASS）＋PREMISE-CORRECTION。
3. **S9-05（W1）・S9-05FU**: D2 鎖締め（short/40k canon MATCH）。K3-A microbench → **K3 bracket [0.49, 6.21]%**
   （40k q49 端は busy 算術で物理排除）。K5-A copy-split → **unnamed 0.00%（部材分離成立）**。FU で
   **#35226 = ABSENT**（判定帯 100–1000 MiB/R に対し最大 bucket 63.5）。
4. **S9-06（W2）・S9-07（W3）**: 分解再計測 short/40k・108k。**D2 系譜は全 fixture 長で閉鎖**（canon 3 点
   ハード MATCH）。40k verify −27.2%・108k verify 2.17×高速・decode/prefill 不変。
5. **S9-08（机）**: 分解表 QMAX=4 確定＋差分表（D4 分母 x1.374/x2.176 実測確認）＋desk band 再計算→
   ablation 候補 = **fa@40k 発火**（W4）・fa@108k 条件充足（W5 保留）。
6. **S9-09a〜d**: ablate 計器（CR-S9-09C PASS）→ **W4: fa@40k 15.23%（GATE 明確超）**→ S9-09c: **W5 FIRE**
   （節 B 充足）→ **W5: fa@108k 13.47%（明確超）**。fa 勾配 QMAX=4 完結（5.04→15.23→13.47・40k 近傍飽和）。
7. **S9-10（机）**: 次候補順位付け（実装ゼロ）— **≥5% 証拠線通過候補ゼロ**。順位 1 W8→2 capacity→
   3 indexer-f16→4 commu_fast→5 #34190。結末推奨（材料）= pause。
8. **S9-11（Test・Row 正式 dispatch）**: 生 TSV/requests.jsonl から新規スクリプトで独立再導出 —
   **110 項目すべて MATCH・乖離 0・再現性 diff=0（PASS）**。result-009 締結ゲート充足。
9. **オーナー裁定（2026-12-21・結末二択）**: **結末 = pause for production observation**。S9-12 を起動して
   その結末で result-009 を閉じる。本番 restart タイミングと push 認証（4 refs）は締結で一緒に扱う。→ 本ドキュメント。

## 2. packet 成果物条項の対応表（受理条件充足一覧）

| packet 条項 | 提出先 | 状態 |
|---|---|---|
| 作業 1 本番観測（昇格直後）: environ / acceptance / needle / round 時間 | 記録索引 = `S9-01/README.md` ＋ `S9-01/raw/readonly_evidence_full.txt`（sha256 `005e8da8…`）。**実測は inactive 判明＝停止条件発火→オーナー確認（swap 運用・身元 13015 確定）で決着**。acceptance/needle/round の**実セッション値は未取得**（§11-3 の pause 理由に直結）| 提出済（不能の記録＋系譜決着） |
| 作業 2 床の再導出（QMAX=4 で分解・ablation は desk band ≥5% のみ・K3/K5 は判別先） | 分解表 = 本結果 §3（正本 `S9-08/analysis/decomposition_qmax4.md`）。ablation 実施 = fa@40k/fa@108k のみ（band ≥5% 準拠）。K3/K5 判別 = W1 probe（§4/§5）| **提出済** |
| 作業 3 次候補の順位付け（5% 通過のみ＋5 案並記・実装なし） | 本結果 §6（正本 `S9-10/analysis/next_candidates.md`）。実装ゼロは各 TASK の非接触宣言で機械担保 | **提出済** |
| 作業 4 判定（次 packet 1 つ or pause） | 本結果 §11（オーナー裁定 2026-12-21 = pause）＋§19 closing relay | **提出済（裁定写し）** |
| 停止条件（前提ドリフト/正確さ崩壊/本番形状変更計測・merge/restart オーナーのみ・生再抽出照合・窓毎 wall/無音申告） | 本結果 §8 遵守表（ドリフト 1 件=解決済・窓台帳 §9）| 充足 |
| 成果物: 本番観測記録 / 分解表 / ceiling 表 / 次候補順位と根拠 / 10行判定 | §1（索引）/ §3 / §4 / §6 / §10 | **全提出済** |
| plan §S9-12 内容必須（観測記録索引・分解表・ceiling 表＋band 跨ぎ保持・次候補・Test 運搬・遵守表・資産処分・GPU 実使用・射程名指し・10 行判定・closing relay・前提シート反映事項） | §1 / §3 / §4（band 跨ぎ保持注）/ §6 / §7 / §8 / §15 / §9 / §10 頭注・§7 / §10 / §19 / §17 | **全提出済** |

## 3. 主要成果 ① — 分解表 QMAX=4（転記。正本 = `S9-08/analysis/decomposition_qmax4.md`・両側生再計算）

算法 = s704 verbatim（span = round head→次 head・**median-primary**・デバイス別非加算・`U_prod = U × r`）。
入力は S9-05/06/07 のコミット済み生 census TSV/requests.jsonl。決定性 = 同一出力 3 連発 diff=0
（`S9-08/analysis/determinism_evidence.txt`・出力 sha `9dd38ae7…`）。Test S9-11 が独立再導出で SPAN/DEN 全行 MATCH。

**span med（QMAX=4）と D4 分母変化**（`analysis-out.txt` L95–100・plan D4 期待 ×1.37/×2.17 の実測確認）:

| ctx×pass | S7-era med → QMAX=4 med | 比 | rounds | 出典 |
|---|---|---|---|---|
| short verify | 144.6 → **144.6 ms** | x1.000 | 20 | `S9-08/analysis/analysis-out.txt` §diff・`decomposition_qmax4.md` §4 |
| short decode | 89.5 → **89.4 ms** | x1.002 | 64 | 同上 |
| 40k verify | 231.6 → **168.5 ms**（**−27.2%**） | **x1.374** ✅ | 12 | 同上 |
| 40k decode | 93.6 → **93.6 ms** | x1.000 | 32 | 同上 |
| 108k verify | 390.2 → **179.3 ms**（**−54.0%**） | **x2.176** ✅ | 12 | 同上 |
| 108k decode | 98.9 → **98.8 ms** | x1.001 | 32 | 同上 |

- **中心所見**: QMAX=4 の効率利得は multi-token verify 経路のみに集中（decode=q1・prefill は不変）。
  定義注記（R1）: W2/W3 レポート med（144.4 系）は最終部分ラウンドを含む定義差。**正典は s704 一致側（上表）**。
- 条件タグ（`decomposition_qmax4.md` §2・D2 系譜全閉）: acceptance **44/57（0.77193）・meanlen 3.32**（short）/
  **20/31（0.64516）・2.82**（40k）/ **20/30（0.66667）・3.00**（108k）。content sha = canon 3 点とバイト一致
  （`ae691a6e…`/`d17ff43c…`/`a2433232…` 全文字は §15）。
- 扰动比 r = tps_OFF/tps_ON（QMAX=4 実測）: **1.341 / 1.541 / 1.323 / 1.356**（decode legs PROXY 1.541）。
  S7-era 再計算 1.343/1.552/1.256/1.207（PROXY 1.552）と系譜連続。108k +12.4%/40k +5.3% は
  **絶対計装コスト不変（+346.0 vs +348.8 s）の分母効果**（`S9-07` §④・finding 記録・逸脱でない）。
- desk band（`decomposition_qmax4.md` §6・screen 専用）: fa U_prod max **24.7%**、gdn_conv 18.9%、
  copy 73.6%・small 76.5%（screen 水増し・gate 流用禁止は result-007 裁定第 3 のまま）。lm_head **2.8%** BELOW。
- FA 残存（K2′・mean-span）: A770 verify **8.76 / 17.67 / 18.25%**（short/40k/108k）。FA slice wall/R
  40k 92.19→**34.23**・108k 213.81→**36.68** ms（QMAX=4 で圧縮されるも全 108k/40k 腕で 5% 超）。

## 4. 主要成果 ② — ceiling 表（ablation 実施分。算法 = s706/s909b verbatim・median-primary・同一窓 matched）

正本 = `S9-09b/analysis/ceiling_w4.txt`（sha `7159fec2…`）・`S9-09d/analysis/ceiling_w5.txt`（sha `da74a08b…`）。
発火監査 = CR-S9-09C C1 AND 式（W5 は 2 回計算一致・PASS-FIRING: fire_rows 2,814・pre-B1 skip 0・cov_gap 0）。

| 候補 @ ctx | base med → arm med | **ceiling med**（両 dev） | 感度（drop-first）/ mean | 5% 分類 |
|---|---|---|---|---|
| fa @ short（REF・ゲートなし） | 144.48/144.49 → 137.21 ms | **5.04%** | 4.99 / 10.99% | 縁（MARGINAL・sens 4.99 は跨ぎ → **relay 注記のみ**。現行読みは移転 **5.15% keep**） |
| **fa @ 40k（GATE・W4）** | 170.09 → 144.18 ms | **15.23%** | 15.18/15.17 / 23.84% | **clearly ABOVE**（±0.5pp 帯非該当） |
| **fa @ 108k（GATE・W5）** | 178.85 → 154.75/154.76 ms | **13.47%** | 13.48 / 21.45% | **clearly ABOVE**（最小値 13.47 = 線の 2.7 倍・stop 該当なし） |

- **fa 勾配 QMAX=4 完結**: **5.04（short）→ 15.23（40k）→ 13.47（108k）**。40k→108k は**微減（飽和）**——
  ラウンドあたり fa 節約絶対値 **7.27 → 25.91 → 24.10 ms/R**（108k/40k = **0.9301**）・一方 QMAX=4 が
  long-ctx 分母を ×2.176 圧縮するため比は 40k 近傍で頭打ち（`S9-09d` §7・`S9-10` recount §1）。
  **QMAX=49 系譜の 37.71/60.19%（S7-06/07）とは分母経路が別（path-tagged・x1.374/x2.176）。歴史的 60% を
  現在の射程比較に転記してはならない**。
- over-attribution 補正比 **0.6509**（=15.23/23.4・40k 較正）が 108k でも実測的中:
  raw share 20.46×0.6509 = **13.32 vs 実測 13.47**（−0.15 pp。TASK-S9-09d は ×0.651 で 13.31/+0.16 pp と表記・
  同一積みの丸め差異）。S9-09c の規模見積り ~13–20% 帯の下iband 端に的中。
- 補助開測（**operational metric ではないと明示**）: W5 fa 腕 prompt_ms 811.4 s vs base 1004.6 s =
  **−19.23%**（108k prefill 壁の ~19% が fa dispatch。S7-07 前例 −19.0% と同機構）。
- **band 跨ぎ数値の保持（plan §S9-12 要求・result-007 系譜の close reading）**: gdn_conv@short med **3.71**
  （band 上端 **9.66**）・small@short med **4.90/4.88**（band 上端 **10.78**）は QMAX=49 実測で median 規則 close
  （裁定第 3）だが跨ぎ値は本 relay に保持（`S9-08` §④-4・§19）。fa@short sens **4.99** の跨ぎは現行 5.15 keep
  と両立（S9-09b §5・S9-09c §2「band 残留に該当しない」）。
- W5 発火手続き: 条件節 A（W4 band 残留）は不充足（GATE 15.23 明確超）、節 B（108k share 跨ぎ/増加）充足
  （med-span share **20.46% dev1 / 11.51% dev0**・108k 全 8 基準最小 **9.82%**）→ **FIRE**（`S9-09c/w5_decision.md`）。

## 5. 主要成果 ③ — 判別クローズ線（K3 / K5 / #35226）

- **K3 idx_topk = held-declared-low 維持**（昇格もクローズもしない）。bracket **[0.49%, 6.21%]**
  （`S9-05` §⑤ micro 実測ブラケット・`S9-08` §7 再計算一致・Test K3BR MATCH）。5% 交差の余地は
  short_decode q=49 上端のみで、その端は設計前提 decode q=1 と矛盾する端。補正後 **6.21×0.6509 = 4.04% < 5%**
  （全 feasible reading で線の下・`S9-10` recount §2）。**K3-B（in-situ op-bracket）は p009-probe 未実装のまま、
  次 packet に載せない**（§19・「他目的窓の同窓穴あけ」オプションのみ plan に残す）。
- **K5 copy = 部材分離成立（held 解除）**: C8 sub 監査 4 本全整合（chk bad 0・spill 0・orphan 0）、named占有率
  **93.26–99.49%・unnamed 0.00%**（5% ガード余裕で PASS・`S9-05` §⑥）。帰結: 残 named 部材（主体
  `' (transposed)'` CONT **47.6207 MiB/R**）は cited-BW 225.4 GB/s 換算 **222 µs/R = 0.131% span** ＋ launch floor
  L **1.21%** の **low-single-digit upper order**（bytes≠time 注記つき。「residual ceiling <5%」とは言わない）。
  gdn_state は **1.86% 束縛**（packet-006 NO-GO・F-11: **decode 分母でのみ引用可**）。速度への唯一の目線は
  capacity 候補の「CONT 除去」行（§6-2 と交差）。
- **#35226（DFlash feature-buffer full copy）= ABSENT → cheap-close**: 本番形状（tensor split 6,4・drafter SYCL0）の
  K5A 実測で判定帯 100–1000 MiB/R に対し最大 bucket **63.5 MiB/R**（sv_40k named superset・strict canon 51.2）=
  **6.3 倍下・帯外**。feature-buffer 系 src_name **0 行**・dflash 固有 47.99 MiB/R の主体は既知 KV CONT・
  構造的 upper bound（400 MiB/R ×1584 rounds = ストリーム総量の 6.3 倍）で不在を算術証明
  （`S9-05/addendum-b13538/bucket_rounds.txt` sha `7dd9ff9546…`・`TASK-S9-05.md` Addendum S9-05FU §③④）。

## 6. 主要成果 ④ — 次候補順位（S9-10・机上。正本 = `S9-10/analysis/next_candidates.md`）

判定基準（宣言）: 期待節約 × コスト × リスク × 検証可能性。通貨は A=verify round 床 / B=セッション壁秒 /
C=VRAM headroom（絶対規模 **B > A > C** を第一次。W1–W5 が A の ≥5% を実測で閉めたため）。desk band 単独の
候補化禁止・既決 NO-GO 再挑戦禁止は継続。

| 順位 | 候補 | 一行根拠（実測帰属） | 出典 |
|---|---|---|---|
| **1** | **W8 展開（案D）** | 唯一「秒」通貨: prefill = 108k ask 壁の **99.776%**（requests.jsonl 生）。prefill の 1% = 10.0 s = **fa verify ceiling 全一（289 ms）の 35 倍**。発火前提 2 ゲート未解決（262k 居住＝p005 記録で算術不成立／prefill 内 GEMM 帰属＝計器射程外・未帰属）→ **前段スコープ付きなら**唯一「次 packet にふさわしい」 | `next_candidates.md` §1-1・§3 |
| 2 | capacity（reserve ctx slice） | 通貨 C（床速度 0）。実測束 **[1072.6, 1249.3] MiB@262k**（[4.19,4.88] KiB/token ×262144・intercept 照合 1073.1 vs 記録 1073.12）・効果上限 ≤1.5 GiB@262k・1–2 週・正確性中立。**発火の鍵はコードでなく R7 オーナー裁定** | §1-2・`S9-10` recount §4 |
| 3 | indexer f16 分離 | 通貨 A。**6.21×0.6509 = 4.04% < 5%**（全 feasible reading）＋前提トリレンマ（本番 KV 型変更）＋「単独 packet 化禁止」reopen 制約 | §1-3 |
| 4 | commu_fast 無効化診断（b13491） | 速度期待 0（自認・「速度主張なし」）。tree HEAD に該当フラグ 0 ヒット（forward-sync 依存）。≥62k 非決定性への唯一の名指し診断（正確性線優先時のみ昇る） | §1-4 |
| 5 | #34190 | 本番形状で構造 0（q8_0 type_bit=0 ⇒ xmx_combo=−1・ESIMD_NW grep 0）・XMX intake NO-GO 済 | §1-5・result-005 |
| 残余 | K3-B / #35226 | K3-B **載せない**（解決可能最大の補正後上限 4.04% がゲート未満）。#35226 **cheap-close**（§5・スロット非消費） | §5・§1 残余行 |

- **感度**: 1 位（W8）は補正係数 (0,1]・分母基準（med/mean/drop-first）の全域で**不変**（W8 は screen 値を消費
  せず、通貨は requests.jsonl 直接の秒）。入れ替わり得る 2/3 位も indexer-f16 の復活に必要な係数 **≥0.805** >
  較正 0.651 で証拠内で発生しない。
- **収束**: ≥5% 証拠線通過候補ゼロ → 結末推奨（材料）= pause。決定は結末 step＋オーナー（plan §5 境界）。

## 7. Test  verdict 運搬（S9-11・Row 正式 dispatch・`35_test.md` §S9-11）

verdict=**PASS**（2026-12-21 回収・#106）。独立スクリプト 1 本（手順読のみ・コード写しゼロ）で
**110 項目すべて MATCH（逸脱 0）**・再現性 2 実行 diff=0。範囲: 分解表 12・分母 6・扰动比 5・FA 残存 3・
U_prod 2・share/trend 7・W4/W5 base/arm/ceiling 全点（**5.04・15.23・13.47** と感度・mean）・rounds==completion−accepted 6・
指紋 6・micro 4・K3 bracket **[0.49, 6.21]**・unnamed 0.00・named・S9-10 算術（飽和 **0.9301**・比 **0.6509**・
**4.04**・**99.776%**・**2.29 GiB**・CONT 47.6207→222 µs）。開示運搬: K3 k40_decode q49 排除端 64.27 vs 記載 64.24
（**どちらでも排除・bracket 無影響**）、raw saturation 0.9302、B60 min free 3.18 GiB、MOD 205 一致。
**「result-009 へのゲート条件は満たされている」**（Test 判定文）。

## 8. 停止条件・制約遵守表

| 項目 | 状態 |
|---|---|
| 前提ドリフト | **1 件（解決済）**: S9-01 で本番稼働前提と実測 inactive の矛盾 → 即停止→オーナー確認（swap 運用・身元 13015@`2badfc287` 確定・PREMISE-CORRECTION）。以後の窓にドリフト申告ゼロ |
| 正確さ崩壊 | ゼロ（D2 canon 3 点全窓 MATCH・acceptance 3 基準点 S7 系譜一致）。ablation 腕の受容 0 は instrument 読み（設計上無効と宣言） |
| 本番形状を変える計器 | 非発火（census/probe/ablate env 既定 OFF・計測専用ブランチのみ・OFF inertness 各窓機械確認: ヘッダ byte-match・banner 0・greedy canon 値） |
| 本番 llama-server | **全窓・全時点 inactive & 非接触**（guards 読み取りのみ全緑。stop 依頼不要＝オーナー連続解放裁定。窓後は inactive のまま＝§14(a)） |
| merge / tag / branch 削除 / push | **なし（オーナーのみ継続）**。計測分岐 NOT-merged を `merge-base --is-ancestor` で機械確認（§15・p008-fa のみ D6 昇格で merge 済） |
| 数行数・件数の生再抽出照合 | 全窓 coverage recount MATCH（cov_gap Σ=0・rounds==completion−accepted 全腕×dev MATCH）＋Test S9-11 独立再導出 110 MATCH |
| 窓毎の予想 wall/最長無音申告 | 全窓 PRE_DECLARATION 先書（§9 台帳）。超過なし（W4 は下振れ正直申告） |
| band 跨ぎ（GATE ±0.5pp） | 発火ゼロ（W4 15.23/W5 13.47 明確超。fa@short sens 4.99 は reference 腕・relay 注記のみ） |
| R3 系退避 | 発火ゼロ（LOAD 死 0・cap ヒット 0・r3_retreats=[]。試行予算 UNUSED） |
| `P009_*` env 残置 | export ゼロ（per-command `env VAR=` のみ・C7。ENVU tripwire） |
| GPU 総量エンベロープ | **181.8 / 115–200 分**（§9。255 承認は不要だった） |
| 台帳規律 | `90_next_actions.md`/`00_project_state.md`/`launches.md` は読取りのみ（全 step 遵守・転記行は各 TASK に供出） |
| 証跡の git 証跡性 | `campaign/` 配下に全 bundle コミット済。**`.workflow_doc/` は gitignore 済みで push に届かない**（Test 記録の git 外参照は §0 注記） |

## 9. GPU 実使用合計（窓台帳・実測 vs 見積り）

| 窓 | plan 見積 | 実占有（宣言→実測） | 最長無音（実測） | 累計 / エンベロープ |
|---|---|---|---|---|
| W1（S9-05・W 分解+probe short/40k） | 30–50 分 | **~46 分**（GPU 実測部 40.3・うち ~18 分は stdout インシデント） | **302 s**（40k ask） | ~46 |
| W2（S9-06・分解 short/40k） | 15–30 分 | **18m23s**（ページキャッシュ温存で下振れ） | **301.7 s** | ~64.4 |
| W3（S9-07・分解 108k） | 45–70 分 | **62m12s**（band 内） | **1006.9 s = 16m47s**（cap 17.5 内） | ~126.6 |
| W4（S9-09b・ablation short/40k） | 25–50 分 | **16.2 分**（宣言 22–35 の下＝favorable 正直申告） | **302 s** | ~142.8 |
| W5（S9-09d・ablation 108k・条件発火） | 35–55 分 | **39.0 分**（実 GPU 部 31.2・机手順 ~7.7 を含む） | **1007 s = 16m47s** | **~181.8** |

- 承認エンベロープ: 固定 W1–W4 = 115–200 分＋W5 条件部 +35–55（最大 255）。**実測 181.8/115–200・超過なし・
  255 承認は不使用**。中断機構（census-stall/silence/hard）発火ゼロ。
- 教訓系譜の資産（W1 stdout→stdbuf・Arc では常にスクリプト化 bash・server.log sha 保存後除外・tar/tee 教訓）は
  各 TASK に記録済みで次世代に再利用可。

## 10. 10行判定（頭注 = 判定文の射程名指し・result-006/007 §8 前例）

> **射程**: ceiling（§4）は**楽観上界レベル**（成分丸ごと除去・matched census-ON 残差は過小方向・実装 overhead
> 不入れ → **実節約 ≤ ceiling**）。「keep」は上界 screen 通過まで、「close」は設計非依存の上界閉文。
> 分解表・D2 系譜・acceptance・Test 再導出（§3/§7）は**実測確定**。desk U_prod と補正比 0.651 は**screen/規模
> 見積り専用**（実測検証は fa 2 点のみ）。fa@short の keep 読み（5.15）は移転値。prefill 内 GEMM 帰属は**未帰属**。

1. **packet-009 は CLOSED**。結末 = **pause for production observation**（オーナー裁定 2026-12-21・§11）。
   成果物は packet 全条項提出済（§2 対応表）。速度成果（コード反映）は本 packet に含まれない: merge なし・
   push なし（オーナー事項）・本番 restart なし。
2. **分解の実測完遂**（QMAX=4・W2/W3・round 再計数 12/12 MATCH・cov_gap=0・**D2 系譜全閉**）:
   verify span med **144.6 / 168.5 / 179.3 ms**、decode **89.4 / 93.6 / 98.8 ms**（short/40k/108k・s704 算法）。
   vs S7-era 分母 **x1.374 @40k / x2.176 @108k**（plan D4 実測確認・decode leg x1.000–1.002 不変）。
3. **fa 残存は実測取り込み済み平台**: ceiling **5.04 → 15.23 → 13.47%**（short/40k/108k・med 両 dev・
   GATE 2 本は明確超・band 跨ぎなし）。絶対節約 7.27→25.91→**24.10 ms/R**・108k/40k=**0.9301** =
   **40k 近傍で飽和**。**long-ctx に「特に大きい fa」は無い**（49 系譜 60.19% とは分母経路別・転記禁止）。
4. **K3 = held-declared-low 維持**（bracket [0.49, 6.21]%・唯一の交差点は q=49 非現実端・補正後 **4.04% < 5%**・
   **K3-B 載せない**）。**K5 = 部材分離成立で held 解除**（unnamed 0.00%・残 named upper order 低桁 %・
   gdn_state 1.86% は decode 分母限定引用）。**#35226 = ABSENT（63.5 vs 100–1000 MiB/R）・cheap-close**。
5. **≥5% 証拠線を通る次候補が 1 つもない**（§6）。順位は 1 **W8**（セッション壁通貨のみ・前段 2 ゲート）→
   2 capacity（R7 オーナー裁定先行）→ 3 indexer-f16 → 4 commu_fast 診断 → 5 #34190。**1 位は感度全域で不変**。
6. **Test 独立再導出 PASS**（S9-11・新規スクリプト・**110/110 MATCH・乖離 0・再現性 diff=0**）。
7. **停止条件遵守**: ドリフト 1 件（解決済）/正確さ崩壊ゼロ/本番形状非変更・本番 llama-server 全時点 inactive
   非接触・band 跨ぎ stop ゼロ・R3 退避ゼロ・`P009_*` 残置ゼロ・merge/tag/削除/push なし（オーナーのみ）。
8. **GPU 実使用 181.8 分 / 承認 115–200**（W5 発火含む・最大 255 不使用・最長無音 16m47s×2 は宣言内・
   中断機構発火ゼロ）。
9. **結末の根拠（事実）**: ① ≥5% 候補ゼロ ② 1 位 W8 の発火前提は机上前作業で先に解ける（実測確定利得ゼロ）
   ③ **実セッション系列がまだ 1 件もない**（canon は全 fixture）→ 本番観測が先（packet 作業 1 の設計意図）。
10. **資産**: `p009-probe`=`2449a2a23`・`p009-ablate`=`98dc8b9aed54…` は **Arc 限定・保持・非 merge・削除はオーナーのみ**
    （§15）。p007/p008 資産の処分かかわりなし。次世代への判断は §19 closing relay 単独で可能。

## 11. 結末 = pause for production observation（オーナー裁定の写し）

裁定（2026-12-21・セッション内・結末二択。地図 §オーナー待ち行に記録された逐語趣旨）:

> 「**結末 = pause for production observation**。S9-12 を起動してその結末で result-009 を閉じよ。
> **本番 restart タイミングと push 認証（4 refs）は締結で一緒に扱え**。**観測指標 = 実セッション round time by ctx
> （144.6/168.5/179.3 ms 比）・acceptance drift・needle・A770 min-free 2.29 GiB 帯**。
> **今、次 packet は選ばない。W8 は観測後に再開する場合のみ第一候補**」

これにより: (a) 次 packet は**選ばない**（本 result でキャンペーンは一旦停止・pause）;(b) 観測の主体は本番
QMAX=4（13015@`2badfc287`）で、**観測開始にはオーナーの restart が必要**（§14(a)・pause 条項の実行前提）;
(c) 再開（次 packet 発火）は §13 の条件に従う。（地図・`00_project_state.md` への台帳反映は Row。）

## 12. pause 中の観測計画（オーナー裁定の 4 指標）

**共通注記**: 基準値はいずれも**単一 fixture（greedy seed 1234）・census-ON の canonical 計測**である。
実セッションは census-OFF（扰动比 r=1.32–1.36 が計装コスト）かつ ctx 混合・実対話負荷であり、**直接の同一比較は
適用不能**——以下は「帯と順序の基準」であって一致目標ではない（dispatch 指示の注記 = 144.6/168.5/179.3 は
**fixture ベース基準**）。異常時は packet 停止条件どおり**即停止して報告**（rollback は **QMAX=1** で可能・
packet 原文。判定はオーナー）。

| # | 指標 | 基準値（出典） | 判定帯 | 異常時の再開トリガ |
|---|---|---|---|---|
| 1 | 実セッション round time by ctx | span med **144.6 / 168.5 / 179.3 ms**（short/40k/108k verify・`S9-08` §4。**fixture＋census-ON**） | 同一 ctx 帯の verify round 中央値は**基準値を大きく下回る**のが正常（本番は計装コスト無し）。窓間ノイズは ±0.1–0.3% 級（日跨ぎ実測 −0.254/−0.255%・先例帯 +0.05–0.27%） | 同一 ctx 帯で census-ON 基準値に**到達・超過**、または verify>decode の順序関係の崩れ＝QMAX 発火退化の疑い → 本番形状 premise drift（R10）として停止報告→オーナー（QMAX=1 rollback 判断） |
| 2 | acceptance drift | **44/57・3.32**（short 帯）/ **20/31・2.82**（40k 帯）/ **20/30・3.00**（108k 帯）（`S9-08` §2・S7 系譜と完全一致の canon） | 同一 fixture・同条件では**完全一致**（世代不変が実測事象）。セッション負荷では帯としての漂移は許容 | 同一負荷の反復で有意に低下（受容崩壊寄り＝計器腕の 0.000 が実化）＝正確さ/品質イベント → 停止報告→オーナー。drift 継続時は分解表の射程が失効する旨を添える |
| 3 | needle | 既知の未解決事象: **≥62k の run-to-run 非決定性は baseline 側既存**（result-003 L93「3/3 別値 = MOVES」）・**≥62k の sha 器は出力回帰検出能力ゼロ**（result-004 L114–115）・34k–62k 未測定（result-003） | ≥62k の非決定性＝**既知（新規イベントではない）**。<62k（決定帯）の needle は再現が正常 | **決定帯（<62k）で新規の非決定性**＝正確性線イベント → 順位 4 の commu_fast 診断（b13491・診断 packet 材料）が昇る。速度キャンペーンの再開トリガではない |
| 4 | A770 min-free headroom | **2.29 GiB** = S8-04 帯（2.29–2.35 GiB）**下限**（W3 verify・W5 base 実測。B60 3.18 GiB。`S9-07` §③・`S9-10` recount §4・W5 vram_poll 205 MOD samples/drv） | 帯内（≥2.29 GiB）= 正常（毎窓再観測の圧力はあるが**一度も gate でなく・逼止事故ゼロ**） | **2.29 GiB 割れ**または VRAM 逼止/OOM イベント ＝ headroom が実制約に昇格 → capacity 候補（順位 2）の**R7 オーナー裁定を前倒し**。緊急時は本番負荷のowner判断 |

## 13. 再開条件と、再開するなら

- **いまは再開しない**（裁定）。再開の検討は §12 の観測で異常が出た場合、または観測が安定し速度線を
  再開する場合のいずれか。**異常時は上記トリガ→オーナー裁定が先**であり、 packet 自動発火は存在しない（plan §5）。
- **観測後に再開する場合のみ第一候補 = W8（案D）**（裁定明記）。ただし**前段スコープ付きの大型 packet**で:
  1. **262k 居住ゲート**: p005 記録の算術（A770 8-wide=xehpg 実体化・代替腕 `-c 65536 -ts 3,7` ≈14.0 GiB で
     **262k 算術不成立）を机で解消してから**。
  2. **prefill 内 GEMM 帰属**: p009 計器は round 用で**未帰属**。前段の机/計器作業で名指ししてから。
  3. decode 退行検出は実測基底あり（x1.000–1.002 不変）で測定可能。検証器（ask 壁/prompt_ms）は既設。
- **capacity（順位 2）は R7 オーナー裁定先行**（QSA kpool 再スキャン意味論。コード着手よりオーナー gate）。
  観測指標 4 が悪化すれば**受動的に昇格**する（§12-4）。
- **載せない**: K3-B（判別可能最大の補正後上限 4.04% < 5。他目的窓の同窓穴あけオプションのみ plan に残置）、
  #35226（cheap-close 済）。commu_fast は正確性線（§12-3 トリガ）を優先する場合のみ小診断 packet の材料。

## 14. ops 節（締結で一緒に扱う 2 件・オーナー裁定）

### (a) 本番 llama-server: inactive 継続 → restart はオーナーのみ（pause の実行前提）

- 現状: 窓シリーズ全期間 **inactive**（S9-01 で確認した 05:55 UTC SIGTERM stop は swap 運用の一部とオーナー確認済・
  PREMISE-CORRECTION §d）。**restart・merge・push・tag は全 step でオーナーのみ**（plan §5）。
- **runbook**: `campaign/packets/logs/packet-008/PROMOTION-RECORD.md` **§4**（owner/root 手順・権限壁の実測record 含む）。
  env 正典 = 同 §3（env8 + **`GGML_SYCL_SPARSE_FA_QMAX=4`**・`GGML_SYCL_SPARSE_FA_DEBUG` を入れない・
  不正値は fail-CLOSED（起動時 GGML_ABORT）。**値 4 のみ**。
- **発効条件**: ① `systemctl is-active` = active ② `/health` パス ＋ 短い completion 1 本のスモーク
  ③ **system_fingerprint `b13015-2badfc287`**（13015@`2badfc287` の身元照合・PREMISE-CORRECTION §c。
  本番は env 自己証跡を外部に出さない〔Δ3: unit が stdout/stderr を捨てる〕ため**env 実値はファイル側で証跡化**する
  ——runbook 手順 3）。
- **発効後は §12 の観測（pause 条項）がこの restart を前提に始まる**。QMAX=4 の稼働証跡等級（S9-01 §3: 直接証拠は
  構造上ファイル側のみ）に留意。

### (b) push 4 refs（認証解決後に一発）

- 未達継続: **`campaign-2026-12` / `p008-probe` / `p008-fa` / `p008-fa-meas`** が publickey 拒否継続
  （P-006 来。2026-12-20 02:34 UTC 再実測・`PROMOTION-RECORD.md` §6。認証解決はオーナー側 driver）。
- 認証解決後は一発: **`git push origin campaign-2026-12 p008-probe p008-fa p008-fa-meas`**
  （campaign の push 対象頭部 = 本締 commit を含む現 local tip。p009 計器 2 本は**Arc 限定ブランチで push 対象外**——
  移管・削除はオーナー）。
- **local-only の間も全証跡はコミット済み**（W1–W5 全 bundle・分解表・ceiling・next_candidates・本 result。
  `git log`/`git show` で読める。Test 記録のみ gitignore 配下で git 外——§0 注記）。goal 進行への影響なし（地図 §オーナー待ちは
  「非影響」）。

## 15. アセット台帳

| 資産 | 身元・所在 | 処分 |
|---|---|---|
| `p009-probe` | = **`2449a2a23`**（`p008-fa-meas`@`d29ab46d5` から切断系譜・rebase しない・D1）。census v2＋sub ラベル流＋B1 skip ゲート。**Arc 限定**（local 0 refs・実測 2026-12-21）。計器 5-sha（W1–W3 全点一致）: `7950c058`/`1dca5740`/`6e0e9609`/`4694aba6`/`3b28d033` | **保持・非 merge・NEVER MERGE・削除はオーナーのみ** |
| `p009-ablate` | = **`98dc8b9aed54…`**（`p009-probe`@`2449a2a23` の上・P009_ABLATE fa-only マスク・CR-S9-09C PASS）。**Arc 限定**。bin 5-sha（W4=W5 同一・頭尾一致）: llama-server `3a4266ff19c1…`・libllama `c5a7e9eb…`・libllama-common `c7b7508a…`・libggml `e9e8ebd4…`・libggml-sycl `f7cc82b0…62e85` | 同上（NEVER MERGE・**Arc のみ**） |
| 計測 branches（旧世代） | `p007-census2`=`54dfcb425`・`p007-ablate`=`7eca679bb`・`p008-probe`=`9d4a7a986`・`p008-fa-meas`=`d29ab46d5` — **NOT-merged 機械確認済**（`merge-base --is-ancestor`・2026-12-21 実測）。`p008-fa`=`fa6f0e67f` のみ **merge 済**（D6 昇格・オーナー裁定 2026-12-20） | 保持（処分かかわりなし・削除オーナーのみ） |
| **D2 canon 3 点**（greedy content_sha256） | short `ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630`・40k `d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8`・108k `a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72` | 以後の窓/観測の即座身元検査に再利用可 |
| 正典アナライザ出力 sha | s908 出力 `9dd38ae7…`・s909b `7159fec2…`・s909d `da74a08b…`・s910 recount `c5d694f3…`・S9-05FU bucket_rounds `7dd9ff954603c390db0108ad5fe72ab84eccf4c8aeb3995b8b1e64087f127e54`（再現スクリプトは各 bundle 同梱・再実行 diff=0 実測系譜） | 保持 |
| 108k fixture | Arc 側 `s701-108k.txt` sha `a2324a90…ebcd02`（109,158 tok）。canon53 ヘッダ `6c45b1f2…04737` | 再利用可 |
| 本番身元 | build **13015 @ `2badfc287`**・fingerprint **`b13015-2badfc287`**・`libggml-sycl.so` `c4319491505889aa…`（PREMISE-CORRECTION。昇格記録 13014 との差は期待差） | 現行本番（inactive 中） |
| Arc 側作業残置物 | `.packet002/p009-run/s90{5,6,7}/`・同 s909b/s909d run 群・`xfer-s90*/`（生 server.log の原文所在は RAW-LOG-LOCATIONS 系・server.log 本体はコミット外・sha 保存済） | 読み取り参照先として**保持**（削除オーナーのみ） |
| packet-009 コミット列 | `ddd2bb2bd`（packet）→ `86b78a932`（S9-01）→ `8382f07d6`（S9-02）→ `86a388cf8`（S9-03）→ `b9c1cd322`（S9-04）→ `fd73ee230`（S9-04 文書）→ `1a1cb5790`（S9-05/W1）→ `6b4f0a600`（S9-06/W2）→ `67e02c76a`（S9-07/W3）→ `84af0aa93`（S9-08）→ `e1036934a`（S9-09a）→ `0ca739b67`（S9-09b/W4）→ `f25719c01`（S9-09c）→ `841a4e3be`（S9-05FU）→ `34ef5df24`（S9-09d/W5）→ `1a8cfb900`（S9-10）→ **本 result-009 締 commit**。S9-11（Test）は書き込み禁止 dispatch（返答逐語は `35_test.md`・git 外） | 全コミット local（push は §14(b)） |
| working-tree の dirty packet | `campaign/packets/packet-009-post-qmax-floor.md` の変更は**旧事前訂正ドラフト**（S9-05 ⑧-3 で判定済）。全コミットで対象外継続 | 不接触（撤去はオーナー/Row） |

## 16. 矛盾監査（結果: 差し戻しなし）

result-009 転記値を地図（`90_next_actions.md` の最終確認値）と TASK・コミット済み生解析から読み取り専用再抽出で
突合した（実行ログ = `S9-12/audit_reconciliation.txt`）。**再抽出一致**: ceiling 5.04/4.99・15.23/15.18/15.17・
13.47/13.48 と mean 群（ceiling_w4/w5.txt 直接）・分解表 6 値と分母 x1.374/x2.176（s908 analysis-out L95–100）・
K3 4 腕 bracket 全端点（desk_audit L34–37）・#35226 の 63.5151/51.2330/47.9870 MiB/R と 0 行（bucket_rounds.txt）・
S9-10 算術（0.9301・0.6509・99.776%・2.29 GiB・222 µs・[1072.6,1249.3]）（recount-out.txt）・Test 110/0
（35_test.md）・ブランチ系譜（p008-fa のみ MERGED・他 NOT-merged・local p009 refs ゼロ＝Arc 限定確認）。
**定義差として説明済みの 3 件（矛盾ではない）**: R1 = W2/W3 レポート med（144.4/93.5 系）vs 正典 s704 med
（144.6/93.6 系）——最終部分ラウンド定義差として S9-08 §⑤ に開示・Test が正典側で MATCH。R2 = S9-07 の
389.9（S7-03 レポート値・−54%）vs 正典 390.2（s704 再計算・x2.176）——同一読み。result-008 の 389.48→179.32
（matched ゲート計測・+53.96%）は**別の計器基礎**であり混用しない。R3 = 108k クロスチェックの 13.31/+0.16 pp
（S9-09d・×0.651）vs 13.32/−0.15 pp（recount・×0.6509）——同一積みの丸め表記。ほかに Test 運搬済みの
64.24 vs 64.27（排除判定不変）。**Row への差し戻しを要する相違はゼロ**。

## 17. 前提シート反映事項（実体更新は Row/オーナー側・本 packet は記録のみ）

- premise-sheet §本番構成は**env8 のまま未追随**（オーナー/Jolly 側編集）。本 packet の前提正典は
  **「env8 + `GGML_SYCL_SPARSE_FA_QMAX=4`」**であり env 正本は `PROMOTION-RECORD.md` §3（plan §1 注記）。
- 本番 bin 身元参照はすべて **13015@`2badfc287`（fingerprint `b13015-2badfc287`）** に読み替え
  （`PREMISE-CORRECTION.md` §c の帰属宣言）。
- plan §1-1/D5 の「本番 QMAX=4 常時稼働」前提文は現状実測（inactive 継続）と状態を要更新（S9-01 教訓。
  restart まで「停止中・restart オーナーのみ」が実態）。

## 18. 再抽出コマンド（すべてオフライン・読み取り専用・本セッション実行済）

```bash
# (a) ceiling 主値＋感度（W4/W5）
grep -n 'ceiling_med' campaign/packets/logs/packet-009/S9-09b/analysis/ceiling_w4.txt \
                      campaign/packets/logs/packet-009/S9-09d/analysis/ceiling_w5.txt
# (b) 分解表 span med + D4 分母（両側生再計算の機械生出力）
sed -n '95,100p' campaign/packets/logs/packet-009/S9-08/analysis/analysis-out.txt
# (c) K3 bracket 4 腕（生再計数・物理排除の 2 行を含む）
sed -n '34,37p' campaign/packets/logs/packet-009/S9-05/arc_evidence/desk_audit.txt
# (d) #35226 bucket（ABSENT 判定行・47.99 MiB/R 差分）
grep -n 'ABSENT\|51.2330\|63.5151\|47.9870' campaign/packets/logs/packet-009/S9-05/addendum-b13538/bucket_rounds.txt
# (e) S9-10 算術（飽和・補正比・prefill 占有・VRAM・CONT）
grep -n '0.9301\|0.6509\|99.776\|min free\|222 us/R\|1072.6' campaign/packets/logs/packet-009/S9-10/analysis/recount-out.txt
# (f) Test verdict（git 外・ワークフロードキュメント）
grep -n 'rows=110\|mismatches=0' .workflow_doc/35_test.md
# (g) 資産・非 merge 機械確認（2026-12-21 実測）
for b in p007-census2 p007-ablate p008-probe p008-fa p008-fa-meas; do
  git merge-base --is-ancestor "$b" campaign-2026-12 && echo "$b MERGED" || echo "$b NOT-merged"; done
git branch --list 'p009*'   # 0 行 = p009 計器は Arc 限定
# (h) 監査ログ全文（本書 §16 の実行記録）
cat campaign/packets/logs/packet-009/S9-12/audit_reconciliation.txt
```

再現を要する場合の正本スクリプト（再実行 diff=0 系譜・CPU のみ・GPU/Arc 不要）:
`S9-08/analysis/s908_analyze.py`（出力 sha `9dd38ae7…`）・`S9-09b/analysis/s909b_ceiling.py`（`7159fec2…`）・
`S9-09d/analysis/s909d_ceiling.py`（`da74a08b…`）・`S9-10/scripts/s910_recount.py`（`c5d694f3…`）・
`S9-05/addendum-b13538/s905fu_b13538.py`（`7dd9ff95…`）。新規計算は不要（本 result は転記正典）。

## 19. Closing relay（独立ブロック — この block だけで次世代の結末判断ができる）

> ### relay @ packet-009 close（2026-12-21）
>
> **状態**: `campaign-2026-12` tip = 本締 commit（local・ahead 17・**push 不可継続**〔publickey・§14(b)〕）。
> **本番 llama-server = inactive（restart はオーナーのみ・§14(a)）**。計測分岐非 merge（p009 の 2 本は Arc 限定）。
> **結末 = pause for production observation（オーナー裁定 2026-12-21・次 packet は選ばない）**。
>
> **この packet が閉じたもの**（全て QMAX=4 本番形状・生実測・Test 独立再導出 110 項目 MATCH/乖離 0）:
> 分解表 **verify span med 144.6 / 168.5 / 179.3 ms・decode 89.4 / 93.6 / 98.8 ms**（short/40k/108k・
> fixture+census-ON・median-primary）で D4 分母 **x1.374/x2.176** を実測確認（decode/prefill 不変）。
> fa 残存 ceiling **5.04→15.23→13.47%**（40k 近傍飽和・save 24.10 ms/R@108k）= **round 域の ≥5% レバーは
> fa 平台として実測取り込み済み・これ以上のレバー未発見**。K3 **held-declared-low**（bracket [0.49,6.21]%・
> 補正後 4.04%・K3-B 載せず）、K5 **部材分離**（残 low-single-digit・CONT 除去は capacity 経由のみ）、
> **#35226 ABSENT**（cheap-close）。**≥5% 証拠線通過の次候補ゼロ**。
>
> **pause 条項の実際**: 観測は**オーナーの restart で始まる**（runbook `packet-008/PROMOTION-RECORD.md` §4・
> env 正本同 §3・発効 = health ＋ fingerprint **`b13015-2badfc287`**）。観測指標 4 =
> ① ctx 別実セッション round time（基準 144.6/168.5/179.3 ms＝**fixture ベース**注つき・下振れ正常）
> ② acceptance drift（44/57・3.32｜20/31・2.82｜20/30・3.00）③ needle（≥62k 非決定性は既知・**<62k の非決定性＝新規イベント**）
> ④ A770 min-free（**2.29 GiB = 帯下限**・割れで capacity/R7 前倒し）。異常時は即停止→オーナー
> （rollback QMAX=1 可）。判定帯とトリガの詳細は本 result §12。
>
> **再開するなら**: 第一候補 = **W8（案D）**（観測後に再開する場合のみ・裁定明記）で**前段 2 ゲート**
> （262k 居住の算術＝p005 記録で不成立／prefill 内 GEMM 帰属＝未帰属）を机で解消した大型 packet。
> 2 位 capacity は **R7 オーナー裁定先行**。K3-B・#35226 は載せない。commu_fast 診断は needle 線でのみ材料。
>
> **資産**（削除はオーナーのみ）: `p009-probe`=`2449a2a23`・`p009-ablate`=`98dc8b9aed54…`（**Arc のみ・NEVER MERGE**）。
> D2 canon 3 点（§15 全文字）で即身元検査可。再現アナライザ 5 本の sha（§15）で決定性担保。窓見積・エンベロープ
> 運用（実 **181.8/115–200** 分・最長無音 16m47s 級×2）と教訓系譜（stdbuf/dash/cap/server.log sha）は再利用可能。
> push は認証解決後に `git push origin campaign-2026-12 p008-probe p008-fa p008-fa-meas` 一発（local-only の間も
> 全証跡はコミット済み）。台帳・premise-sheet・地図への反映は Row（§17 の反映事項）。

---

実施: 2026-12-21 / Implement Agent（dispatch: Row・goal packet-009-post-qmax-floor / S9-12・#107）/
**デスクのみ**（GPU・ビルド・Arc・Web 接触ゼロ）。台帳 3 点（`90_next_actions.md`/`00_project_state.md`/`launches.md`）は
読み取りのみ（転記行は応答に供出）。dirty packet ドラフト・merge・push・tag・branch 削除なし。
