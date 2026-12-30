# next_candidates — S9-10 次候補の机上順位付け（正本・デスク）

packet-009 S9-10（dispatch #105）。**実装ゼロ・GPU/ビルド/Arc/Web 接触ゼロ**。
物差し = p009 の QMAX=4 分解表（`S9-08/analysis/decomposition_qmax4.md`）と ceiling 実測
（fa 5.04/15.23/13.47%・`S9-09b/…/ceiling_w4.txt` sha `7159fec2…`・`S9-09d/…/ceiling_w5.txt` sha `da74a08b…`）。
本 step の生再計算 = `recount-out.txt`（sha256 `c5d694f3…`・3 実行 diff=0・`determinism_evidence.txt`）
＋正典アナライザ 3 本再実行 diff=0。数値の出典は全てコミット済みファイル（パス付き）。

## 0. 判定基準の宣言

1. **主軸（期待節約）**: 候補ごとに**名指しの通貨**での補正後期待値。通貨は 3 種 —
   **A = verify round 床**（µs/R・span med 比）、**B = セッション壁**（prefill 秒・
   108k で壁の 99.776% が prefill と実測〔recount §3〕）、**C = VRAM headroom**（GiB）。
   W1–W5 の実測が round 域の ≥5% レバーを閉じたため（§2）、順位判定は通貨の絶対規模
   （B > A > C の順でセッション秒に効く）を第一次とする。
2. **補正則**: desk screen（U_prod）由来の値には over-attribution 補正比 **0.651**
   （実測 2 点で較正: 40k 15.23/23.4=0.6509・108k raw share 20.46×0.651=13.31→実測 13.47
  的中〔recount §2・TASK-S9-09d §5〕）を当てる。**実測確定値には補正しない**
   （S9-09c 正本裁定: 生実測が正典・補正は規模見積り用）。
3. **副軸**: 実装コスト（記録された見積り）→ リスク（正確性/退行/未解決ゲート）→
   検証可能性（既存計器で測れるか）。
4. **規律**（plan L114・result-007 裁定第 3）: desk band 単独での候補化禁止・
   既決 NO-GO（p005 XMX・p006 GDN copy）の再挑戦禁止・K3/K5 昇格条件 =
   「ablation-safe な識別 probe か部材分離」のまま。

## 1. 候補台（1 候補 1 行＋残余 2 行）

### 参照行 — fa 残存平台（候補ではなく実測確定・物差し）

QMAX=4 実測勾配 **short 5.04 → 40k 15.23 → 108k 13.47%（med・両 dev）**、絶対節約
**7.27 → 25.91 → 24.10 ms/R**（再計算一致〔recount §1〕）、108k/40k = **0.9301**（−6.99%）
= **40k 近傍で飽和**（TASK-S9-09d §7 の機構読みを算術確認）。→ **long-ctx の「fa 由来の
特に大きい節約」期待は W4/W5 で実測取り込み済み・平台であり増加ではない**（反証済み事実）。

| 候補 | 通貨・期待射程（分解表のどの腿か・µs/R 規模） | 根拠の実測値（出典） | 補正後レンジ（~0.65 適用後） | 机上のコスト/リスク（源码・記録から言える範囲） | W1–W5 で反証/支持済み事実 | 次 packet にふさわしいか（一文） |
|---|---|---|---|---|---|---|
| **1. W8 展開（案D）** | **B（セッション壁）**。分解表の round 腿は**突かない**（round 脚は 108k で prefill の 0.214%〔recount §3〕）。prefill 壁 = 108k ask 壁の 99.776%・40k 99.332%（requests.jsonl 生再計算）。µs/R ではなく秒通貨: 108k prefill の 1% = 10.0 s = fa verify ceiling 全一の **35 倍**〔recount §3〕 | plan §S9-10.1「prefill 本命・工数大・decode 退行と 262k 居住がゲート」/ `S9-05` FU・p005 design-memo（A770 8-wide=xehpg 実体化・代替腕 `-c 65536 -ts 3,7` ≈14.0 GiB で **262k 算術不成立**）/ fa ablate prompt_ms −19.23% 再導出（recount §3・S9-09d §7 開示=非 operational） | **N/A（screen 値を消費しない＝補正不発**・感度で 1 位不変の理由）。prefill 内 GEMM share は**未帰属**（p009 計器は round 用。開示） | 工数大（plan 宣言）。ゲート 2 つ: ①decode 退行 — W1–W5 で decode leg x1.000–1.002 不変の実測基底あり（退行検出は測定可能）②262k 居住 — p005 記録で算術不成立（未解決）。tree HEAD に #34190 系 `ESIMD_NW` 0 件（grep 実測・p005 非包含系譜の状態確認のみ） | 支持: round 域の残レバーが fa 平台のみで飽和＝セッション通貨は prefill 側に残る。反証: fa 由来 long-ctx 期待は取り込み済み（上） | **ふさわしいが前段あり**: ゲート解消（262k 居住の算術＋prefill 帰属測定）を先に置くスコープなら唯一「秒」を掲げる候補 |
| **2. 容量削減（reserve ctx slice・packet-004 残件）** | **C（headroom）**。床速度 µs/R = **0**（速度レバーではない）。括弧 [4.19, 4.88] KiB/token × 262144 = **[1072.6, 1249.3] MiB@262k**（intercept 照合 1073.1 vs 記録 1073.12〔recount §4〕）・記録上効果上限 **≤1.5 GiB@262k（ctx 線形）**（result-004 L223） | 括弧・見積り: result-004 §3 Gate1 幅更新（L71）＋§6-2（L221–224: 名指し対象=QSA sel/pool ctx 次元中間テンソル・n_pool 連鎖分割＋top-k 逐次マージ／f32 中間の f16 化・CONT 除去・feasibility 中・1–2 開発週）。headroom 再観測: A770 min free **2.29 GiB**（W5 base vram_poll 生再計数〔recount §4〕= S8-04 帯下限） | **実測束なので補正しない**（§0-2）。スクリーニング水増しなし | 概ね 1–2 開発週（記録）。**R7（QSA kpool 全キャッシュ再スキャン）意味論に触る＝オーナー裁定なしに着手不可**（result-004 §6-2）。数値締結はオーナーが現状射程でclosure 済（同 §6-1③・463 MiB 残余は「追及しない」先送り）。正確性中立（メモリレイアウト） | 反証寄り: 窓運用では capacity は一度も gate でなく（VRAM watch 非 gate・逼止事故ゼロ・S9-09d §8-5）。支持: 帯下限 2.29 GiB は毎窓再観測＝圧力は実在。交差: **CONT 除去は K5 named 本体（' (transposed)' 47.62 MiB/R）への唯一の速度目線**（§3-K5） | ふさわしい（低速・低リスク・高検証性）だが、**発火の鍵はコードでなくオーナー裁定（R7）** |
| **3. indexer f16 分離（packet-005 再開条件）** | **A（K3 腿）**。bracket [0.49, 6.21]%（held-declared-low）。唯一の 5% 交差点 short_decode q=49 上端は**設計前提 decode q=1 と矛盾する端**（S9-05 §⑤）。規模: 上端でも 6.21%×89.5 ms ≈ **5.6 ms/R**、in-situ host L は 1.52–2.90%（host launch 会計・量の種類が異なる別量〔S9-05 §⑤〕） | K3 bracket 再計算一致（S9-08 §7・recount 前提）/ micro chain3 40.2–2226.9 µs（S9-05 §④）/ **q8_0 は type_bit=0 ⇒ xmx_combo=−1 で不発火**（result-005 L30〔recount §8〕） | **6.21 × 0.6509 = 4.04% < 5%**（recount §2）。K3 が 5% 以上に留まるのに必要な補正比 **>0.805**（観測 0.651 より 24% 乖離が必要・K4/K6 前例の過大帰属幅では到達不能） | 前提トリレンマ（result-005 relay L141: f16 デカップリング／q8_0→f16 cast 腕／q8_0 XMX サポート実装のいずれか）＝**本番前提変更を要す**。正確性リスク大（indexer top-k 選択ずれ→acceptance/greedy ゲート）。**reopen 制約「単独 packet にしない」**（plan L114）。XMX は現行前提で NO-GO 済（result-005 §1） | 支持: K3 micro 実測で 40k q49 端は物理排除（feasible 端 1.7–2.6%）＝f16 分離が突く verify 側余地は小さい。反証: 補正後すべて 5% 線の下 | **単独ではふさわしくない**（reopen 経路＋オーナーの前提変更が先行条件） |
| **4. commu_fast 無効化診断（b13491）** | **速度期待 = 0（packet 原文「速度主張なし」）**。通貨は診断（needle/≥62k 切り分け）。µs/R: なし | 対象事実: **≥62k run-to-run 非決定性は baseline 側に存在**（result-003 L93「3/3 別値 = MOVES」〔recount §7〕・#33697 と無関係）・≥62k の sha 器は出力回帰検出能力ゼロ（result-004 L114–115）・区間 34k–62k 未測定（result-003） | N/A（数値期待を発明しない） | **tree HEAD に commu_fast/b13491 系は 0 ヒット**（grep 実測）＝実施は upstream b13491 世代との forward-sync 依存。上流状況は**当時の記録ベースのみ**（p002「論点 A/C の判断が先」→ p005 で非包含継続。外部検索禁止により現状不明と宣言） | 無接触（floor 分解と直交）。decode 不変・fa 平台のいずれとも無関係 | 速度キャンペーンとしては**ふさわしくない**。正確性線（≥62k 再現性）を優先するなら小診断 packet の材料 |
| **5. #34190（配置連動）** | **本番形状で 0**（構造的）。XMX 領域は q8_0 で不発火（recount §8）・「現配置では後回し」（plan §S9-10.5） | result-005 §1-3 静的鎖／design-memo「#34190 の arch 毎 1 TU 分割」「`GGML_SYCL_GROUPED_GEMM_ESIMD_NW`（#34190 専用）への誤同期禁止＝論点 C 決着」／tree HEAD `ESIMD_NW` 0 件（grep 実測・p005 D9 非包含の状態継続確認） | N/A（期待 0。上流状況=当時記録ベース・外部検索禁止） | XMX intake は現行前提で **NO-GO 済**（result-005）で plan L114 が再挑戦を禁止。単独benefit は現配置（tensor split 6,4）で測定不能 | 反証: 本番 KV 型 q8_0 下で当該経路は起動し得ない。p005 は #34190 非依存で正しさを閉じた（TASK-S5-02 §⑨） | **ふさわしくない**（plan の「後回し」を p009 実測も支持） |
| 残余 **K3-B**（probe 実装） | A（K3 の識別のみ）。節約そのものは生まない | 実装条件 = 先頭 round 限定 skip ＋ 4 条件単一ゲート（①class∈{LIGHTNING_INDEXER,TOP_K,TOP_K_MASK}∧csv ②`rows_opened>0`（R3 LOAD 死回避）③matcher slot 非所属（拒否 majority→NOT MEASURABLE）④probe round 限定=先頭 round 穴あけ・第 2 head で kill）＋bracket 段（host 会計のみ）〔probe_design §3.3〕。窓コスト 0–24 分・cap 12 分/試行×retry 1・R3 再来歴 | 解決できる最大事象 = 6.21% 上端の真偽。**補正後 4.04% < 5%**（recount §2）なら判別に賭ける値がない | 実装＝skip 段＋監査（新規 kernel ゼロは可）。窓リスク: R3 系ハング・round 2 前の死で span 不開じ（probe_design §11 リスク宣言） | S9-05 で K3-A が解決済みの範囲が現行・K3-B は p009-probe 未実装（S9-08 §7 宣言） | 速度アジェンダでは**不要**（§3-K3 の扱い）|
| 残余 **#35226**（DFlash feature-buffer full copy） | — | **S9-05FU 判定の写し**: 本番形状で **ABSENT**（判定帯 100–1000 MiB/R に対し最大 bucket **63.5 MiB/R**・dflash 固有 47.99 MiB/R の主体は既知 KV CONT・feature-buffer 系 src_name **0 行**・構造的 upper bound 6.3 倍〔`bucket_rounds.txt` sha `7dd9ff95…`〕） | N/A | — | 同上 | **cheap-close 推奨**（S9-05FU §④ のまま。次 packet スロットを消費しない） |

## 2. W1–W5 が閉じた床（順位付けの前提）

- **verify round 床（通貨 A）は実測側でほぼ閉じた**: fa 平台 13–15%（これ以上の削減は
  レバー未発見・QMAX 変更は正確さゲート必須のパケット外判断）、gdn_conv measured 3.71 /
  small 4.90 close 移転、lm_head 2.8% desk-close、idx_topk held-declared-low（補正後 4.04）、
  copy 部材分離済み・残 named の upper order は低桁 %（§3-K5）。
- **セッション通貨（B）は prefill 側**（108k 壁の 99.776%）。round 脚は prefill の 0.214%。
- **headroom（C）は圧力実在・非逼着**（A770 2.29 GiB 帯下限の毎窓再観測）。

## 3. 順位（1 位〜）と感度

| 順位 | 候補 | 一行理由（期待×コスト×リスク×検証可能性） |
|---|---|---|
| **1** | **W8（案D）** | 唯一「秒」通貨の記録済み期待（prefill 本命）。ただし発火前提（262k 居住ゲート・prefill GEMM 帰属）が未解決で、解くなら前段スコープの packet。検証可能性は高い（ask 壁/prompt_ms 計器既設） |
| 2 | capacity（reserve ctx slice） | 自通貨で実測束 [1.05,1.22] GiB@262k・1–2 週・正確性中立・VRAM 計器既設。ただし R7 オーナー裁定が先行（code より owner gate） |
| 3 | indexer f16 分離 | 補正後 4.04%<5%（全 feasible reading）＋前提トリレンマ（本番 KV 型変更）＋「単独 packet 化禁止」 reopen 制約。5% 線を通過する速度候補が**存在しない**ことを数字で示した行 |
| 4 | commu_fast 診断 | 速度 0（自認）・tree 不在（forward-sync 依存）だが、≥62k 非決定性という**実在の未解決事象**への唯一の名指し診断。正確性線を優先するなら昇る |
| 5 | #34190 | 本番形状で構造 0・NO-GO 系譜・現配置後回し。記録どおり最後 |

### 感度（1 位は不変か）

- **補正係数**: W8 は screen 値を消費しないので係数 (0,1] の全域で 1 位不変。
  入れ替わり得るのは 2/3 位のみで、indexer-f16 が 5% 線の上に復活するには係数 **≥0.805**
  が必要（実測較正 0.651・108k 実測的中〔recount §2〕・drop-first 感度 15.18/23.4=0.649 で
  同一・ceiling_w4 §5 の感度行）。証拠内の係数帯では起きない。
- **分母基準**: ceiling 系は med-primary（drop-first 感度で med に収束・TASK-S9-09b §5 の
  mean 膨張は両側対称）。補正比は mean 基準（drop-first 15.22）でも 0.650 と不変。
  1 位の通貨（prefill 秒）は分母定義と独立（requests.jsonl 直接）。**1 位不変**。
- **通貨の重み**（alternative 判定）: 「確度 100% の節約のみを置く」基準を採ると候補ゼロとなり、
  その帰結は §4 の pause 推奨にそのまま接続する（順位表と矛盾しない）。

## 4. 結末の推奨（材料・決定はオーナー/S9-12）

**推奨: 本番観測のため pause**（結末二択のうち pause 側）。

1. 速度キャンペーンとして **≥5% の証拠線を通過する候補が 1 つもない**（§2 — fa 平台は実測
   確定済みでこれ以上のレバー未知、K3 補正後 4.04%、K5 残部材 upper order 低桁 %、
   #35226 ABSENT、XMX 系は構造 0）。
2. 1 位 W8 の発火前提（262k 居住の算術・prefill 内 GEMM 帰属）はいずれも**次の窓を
   必要としない机上前作業で先に解ける**が、実測確定済みの利得はゼロ。発火するなら
   ゲート解消前段付きの大型 packet で、**実セッションの round time 実地データ（packet-009
   作業 1 の後続）を 1 回見てからで遅くない**。
3. 本番は QMAX=4 昇格直後で、canon 値（acceptance 44/57・3.32 / 20/31・2.82 / 20/30・3.00、
   span med 144.6/168.5/179.3 ms）がすべて fixture ベース。**実セッション系列がまだ 1 件も
   無い**状態で大型 packet を fire するのは packet 自身の設計（本番観測を最初に）に反する。

pause を採る場合の本番観測指標（1 行）: **ctx 別実セッション round time（span med
144.6/168.5/179.3 ms と比較）・acceptance/meanlen ドリフト（44/57・3.32｜20/31・2.82｜
20/30・3.00 と比較）・needle・A770 min-free headroom（S8-04 帯下限 2.29 GiB に近付かないか）**。

## 5. K3 / K5 の扱い（表）

| クラス | 現状態 | 扱いの宣言 | 理由（実測） |
|---|---|---|---|
| **K3 idx_topk** | **held-declared-low 維持**（bracket [0.49, 6.21]%・S9-05/08 再計算一致） | **K3-B を次 packet に載せない**。held のまま宣言継続し、**「他の目的で開く窓があれば同窓で K3-B を穴あけする」オプションのみ plan に残す** | 判別できる最大事象（short_decode q49 上端 6.21%）が補正後 4.04%<5%（recount §2）で、その端自体が設計前提 decode q=1 に依存。K3-B は 4 条件単一ゲート＋先頭 round skip の実装窓コスト（0–24 分・R3 再来歴）を賭ける値がない。昇格条件（識別 probe）への適合は形式的にあるが、**解決できる事象の上限がゲート未満** |
| **K5 copy** | **部材分離成立**（unnamed 0.00%・named 93.26–99.49%・gdn_state 0.51–6.74%。S9-05 C8 → S9-08 再計算） | **held 解除・速度候補にしない**。残 named 部材（主体 `' (transposed)'` CONT 47.62 MiB/R・conv_hist GET_ROWS）は **cited-BW 換算 222 µs/R ≈ 0.13% span ＋ launch floor L 1.21%（40k dev1）の low-single-digit upper order** と宣言（bytes≠time の射程注記つき・「residual ceiling <5%」とは言わない）。速度への唯一の目線は **capacity 候補の「CONT 除去」行**（§1-2・交差リンク）。gdn_state は 1.86% 束縛（F-11: decode 分母でのみ引用） | 昇格条件の後者（部材分離）が充足済み（result-007 held 規則）。クラス ablation 不能（R3）は不変だが、判別は終わったので held の意味は「分離済み・残部材は低桁」に変わる |

## 6. 射程・開示

- 期待レンジは**机上帝定**（実装・ビルド・窓なし）。数値は全てコミット済み生ファイル由来
  （recount-out.txt §0 に sha 一覧）。W8 の prefill 内 GEMM share 未帰属・補正係数 0.651 の
  検証は fa 実測 2 点のみ — の 2 点が主要な不確かさ（順位 1 位の感度には非影響、§3）。
- 「上流状況」は全て**当時の記録ベース**（外部検索禁止。#34190/b13491 系の上流現状は不明と宣言）。
- 本分析は次 packet を発火しない。結末の裁定はオーナー/S9-12（plan §5）。
