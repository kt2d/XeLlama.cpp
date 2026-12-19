# 結果006: GDN replay 経路のコピー削減（inferzero #223 机上確認から）— NO-GO

- packet: `campaign/packets/packet-006-gdn-replay-fusion.md`（前提シート v1・基点 `79ab8b248`）。
- 判定: **NO-GO**。根拠はオーナー裁定（2026-12-18・セッション内）で**事前確定した判断ライン** —
  判別 probe の verify-round 節約 **1.86% < 2.0%** → 「packet-006 を NO-GO で閉じる」側の成立。
- **merge なし・push なし・tag なし・本番 restart なし**。作業ブランチ `p006-gdn-fuse` と計測専用ブランチ
  `p006-probe` は**保持**（§7）。GPU 窓2（正確性）・窓3（速度）は実行せず。
- 本文書は NO-GO 締手続（文書のみ・新規実測なし）。引用値はすべて bundle の生証跡から本セッションで
  再抽出・数え直して記載（§9。再抽出コマンド実行済・乖離 1 件を §3 に正直申告）。

## 1. 判定の経緯（手続の軌跡）

1. **S6-04 census（GPU 窓1）**: 本番形状のノード census・発火実測・D3 の 2% 上限算術。
   上限は 2% を明確には下回らず（§3）。
2. **S6-05（Test 独立再導出・GPU なし）**: 算術の再現は乖離ゼロだが **2% ゲートは band 残留**と裁定
   （正本読みで短文脈 ≥2%・40k×B60 <2%。最楽読みでは全組合せ <2%）。packet の NO-GO 停止条件
   「census で上限 <2%（両文脈）」は短文脈で不成立 → 判定はオーナー待ちへ（plan R2 の想定どおり）。
3. **オーナー裁定（2026-12-18）**: 続行、ただし S6-06 の前に判別 probe (b) を実施。計測専用変種
   （replay の 5 cpy をスキップ・**意味論を明示的に壊す・merge 禁止・本番使用禁止**）で本番形状の
   短文脈 DFlash verify を matched baseline と比較（acceptance/mean-len 併記）。
   **判断ライン事前確定: total verify-round 節約 ≥2.0% → S6-06 設計メモへ／<2.0% → packet-006 を
   NO-GO で閉じる**。静的分解 (a′) は并行デスク作業可・probe 代替不可。
4. **S6-05P probe（GPU ~1.7 分）**: **節約 1.86% < 2.0%** → NO-GO 側確定（§5）。
5. **S6-06〜S6-14 取消**（設計メモ・反証・実装・レビュー・正確性窓・速度窓・ゲート検証。取消判断は
   裁定の判断ラインの成立による）。本文書 = 締手続。

## 2. packet 成果物条項の対応表（census 表＋設計メモ＋diff＋実測ログ＋10行判定）

| 条項 | 状態 | 所在 |
|---|---|---|
| census 表 | 提出済 | 集計+算術: `logs/packet-006/S6-04/analysis/census_analysis.txt`。生 TSV 4 本（データ 45,288 行・§3 の乖離申告を併読）: `S6-04/arc_evidence/census/*.tsv`。microbench（launch 下限・copy_pipe 帯域）: `S6-04/arc_evidence/micro/`。走別生証跡（conditions/server.log(.gz)/requests.jsonl/census 証拠/assert scan）: `S6-04/arc_evidence/runs/`（6 腕）。guards・窓タイムライン: `S6-04/analysis/` |
| 設計メモ | **取消・存在しない**（作業2=旧 S6-06 は probe <2.0% により実行されなかった。必須 4 項目は未執筆。部分版・草稿も存在しない） | — |
| diff（replay 融合の実装） | **取消・存在しない**（作業3=旧 S6-09 の製品実装は行っていない）。存在するのは非製品 diff の 2 種のみ・いずれも未 merge: ①census 計器 patch（製品ファイル `ggml/src/ggml-sycl/ggml-sycl.cpp` +241/−0・計 +568 純加算・env `GGML_SYCL_GRAPH_CENSUS` 既定 OFF）= `p006-gdn-fuse`@`bba7cbd4e` ②計測専用 probe diff（`src/models/delta-net-base.cpp` +18/−3・MEASUREMENT ONLY）= `p006-probe`@`8e27b0df4`。②の diff 本文は `logs/packet-006/S6-05P/probe.diff` に証跡保存（プロダクトツリーへの適用なし） | ①② §7 |
| 実測ログ | 提出済 | 窓1: 上記 `S6-04/arc_evidence/`。probe: `S6-05P/runs/{base,probe}/`（conditions・server.log.gz・requests.jsonl・acceptance・発火 count）＋生 TSV `S6-05P/census/{base,probe}_verify.tsv`＋解析 `S6-05P/analysis/`（`savings_metrics.md`・`round_metrics_raw.txt`・bin 身元）＋ guards `S6-05P/arc_logs/` |
| 10行判定 | 提出済 | 本文書 §10 |

（補記: S6-05 の独立再導出の原文は `.workflow_doc/35_test.md` §S6-05（Row が逐語保存）。本文書はその
判定のみを運搬し、主要数値は S6-04 bundle の生 TSV から本セッションで独立に数え直している（§9）。）

## 3. 作業1 の結果: census・発火・2% 上限（本結果が継承する数値）

- **発火回数（生 TSV を再計数・本セッション実測）**: `n_gdn_replay>0` の verify 行数 = 短文脈 **2,112** /
  40k **3,072**（decode 腕 0・投機なしに replay なしは構造どおり）。融合カウンタ: alpha 2,112/3,072・
  convwin **0**・gdn_cache **0**（verify 腕）/ 6,432・5,184（nospec 腕でカウンタ生存確認）。
  **C-1 教訓: `fuse_gdn_cache=0` は「replay 融合不発の証拠」ではない**（早期 return が `src[6]` を見る
  ため後段到達不能は既知）。`n_gdn_replay>0` 行が replay 経路通過の証跡。
- **round 構造**: round = decode 窓内連続 48 verify 行（1 行 = 1 GDN アイランド・`n_gdn=1・n_cpy=6・
  n_get_rows=4`・gtm=4 = n_max3+1）。short 960=48×20・40k 528=48×11 行/dev。S6-05 が 4 の独立検査
  （48 整除・acceptance 導出 round 数 20/11 と一致・ギャップ周期検査・gtm 値）でデータ支持した。
  pre-window（pp 相）の replay 行は decode 窓外として分離（D3 対象外）。
- **D3 の 2% 上限（production-scaled・正本読み。分子=round 内全 CPY の上位包絡。C-3 の向きは Test で正しいと検証済）**:

| 形状×dev | prod-scaled med (min–max) | latency 非二重計上の参考値 | 2% に対し |
|---|---|---|---|
| 短文脈×B60 | **3.11 (1.09–3.56)%** | 1.38% | ≥2% |
| 短文脈×A770 | **4.99 (1.75–5.69)%** | 1.53% | ≥2% |
| 40k×B60 | **1.67 (0.71–1.89)%** | 0.74% | <2% |
| 40k×A770 | **2.68 (1.14–3.01)%** | 0.82% | ≥2% |

- **判定（S6-05 判定行）**: 2% ゲートは **band 残留** —「上界は 2% を超えるが現実推定は 2% を下回る」
  区間に census の分解能が届かない。NO-GO 停止条件（census 上限 <2%）は短文脈で不成立のため census
  では閉じられず、オーナー裁定 → 判別 probe (b) へ。
- 窓1 の遵守: guards 全緑（本番 llama-server inactive・L0 ~62 MB 基線・level_zero `:gpu`×2 = B60/A770
  を lspci BDF で判定）。C-4 の census env 既定 OFF probe PASS×2（OFF 時の出力ゼロ）、C-5 ビルドログの
  計器起源警告 0。実 GPU **19.5 分**（見積 40–60）・最長無音 **5.0 分**（見積 6–7）。
- **乖離申告（再抽出）**: S6-05 返答の「生 TSV 4 本 **39,288 行**」は本セッションの生計数と一致しない。
  同一 4 ファイルの実データ行数は **45,288**（ヘッダ除く）で、39,288 に落ちる決定的フィルタも存在しない。
  ただし S6-05 の実質的主張（ラベル再裁定 0 不一致）は 45,288 行で再実測し **不一致 0** を確認 —
  **判定・算術への影響なし**。転記する者は行数を 45,288 と読むこと。

## 4. 判別 probe (b)（オーナー裁定の手順どおり・計測専用）

- **変種**: `p006-probe` = `8e27b0df467477a2b922ce679ad51f6657f92976`（base `p006-gdn-fuse`@`bba7cbd4e`。
  workspace/Arc 両側に存在・push せず）。diff は `build_recurrent_attn_replay` の forward expansion
  2 箇所をコメント化し、**replay 経路の 5 cpy をスキップ**（new_state cpy ×1 + pending-store cpy ×4）。
  gather 3 本・gdn op・conv 経路は不変。**意味論は明示的に壊した**（state commit なし・pending store
  なし → 出力は全て不正。タイミング専用）。コード内 `MEASUREMENT ONLY — NEVER MERGE — NEVER DEPLOY`
  マーカー＋コミットメッセージ同文。
- **bin 身元**（常設実務 `--version`＋libllama.so sha）: probe 腕 = build **12988**@`8e27b0df4`
  （libllama.so `107d9b08…dc701`）／baseline 腕 = build **12987**@`bba7cbd4e`
  （libllama.so `062f6b6d…0769d4`・S6-02 申告と一致）。各走前に sha 再確認 MATCH。
- **matched baseline**: S6-04 `short_verify_on` の probe 直後の**同一窓再走**（同 build・同 fixture sha
  ・同 env8・同 flags。acceptance 0.77193 (44/57)・mean len 3.32・content sha `ae691a6e9137…`・
  TSV 行数 5,717 が S6-04 と一致。日跨ぎの census wall 差は B60 +0.27%/A770 +0.05% ≪ 効果量）。
  S6-04 オリジナル TSV は第 2 対照（span med 144.06 vs 再走 143.94）。
- 条件は本番構成の逐語（tensor split 6,4・q8_0/q4_0・DFlash n-max 3・JIT・greedy seed 1234・npred 64）。
  guards 窓前後＋各走前後で全緑。
- probe 腕の acceptance **0.55714 (39/70)**・mean len **2.62**（baseline 0.77193/3.32 に対し）は
  意味論破壊による**受容崩壊=想定内・本番値ではない**（併記のみ。この崩壊が §5 の拒否読みを生む）。

## 5. probe 実測と判断ライン判定

主指標 = **round 形状 matched な head-to-head span**（round 頭→次 round 頭。probe 24・base 19
ラウンド capture。窓頭丸め各 1 を除く）:

| 指標 | probe | baseline | 節約率 |
|---|---|---|---|
| **span 平均 (ms; n=23/18)** | **143.81** | **146.54** | **1.86%** ← 主指標 |
| span 中央値 (ms) | 141.75 | 143.94 | 1.52% |
| span 平均・各腕の ~166 ms ホストストール除外 | 142.80 | 145.38 | 1.78% |
| dev 列別 span 節約（B60 / A770） | — | — | 1.87% / 1.86% |

device slice 内訳（census wall・分母は device slice 時間で round 時間ではない）: B60 12.689→11.387 ms/round
（10.26%）・A770 22.447→21.419（4.58%）。両 dev 合計の絶対削減 2.33 ms/round は観測 span 削減 2.73 ms/round
と整合（tensor split のクリティカルパスは両 dev slice の逐次和）。

- **判定行: total verify-round 節約 = 1.86% < 判断ライン 2.0%** → packet-006 は **NO-GO**
  （オーナー事前確定の手続的実行）。defensible な読みは全値 1.5–1.9% で 2% 未満。probe 実測は D3 の
  物理的最適読み（1.38–1.53%）と上界（3.11–4.99%）の間に着地した。
- **probe は楽観上界**: 変種は cpy 除去そのもので、融合ロジック本体・env ゲート分岐などの**融合オーバーヘッドを
  含まない**。よって**実際に融合を実装しても節約は 1.86% を超えられない**（この上界性格により、ライン未達では
  測定誤差よりも設計側の余裕だけ厳しく、方向として強い）。
- **拒否する読み（開示）**: server `predicted_ms/rounds` = 152.30→147.80 ms = **2.95%**、
  decode 窓 total/(n−1) = **3.22%**。不採用 — probe の受容崩壊で最終ラウンド形状が非 matched
  （末尾 verify が小さく、最終ラウンド実測長 110.9 vs 126.4 ms）。主指標の ~1.6 倍に水増しされている
  （教訓として §6）。ラウンド数不一致（24 vs 19）の生 round 時間合計は比較不能（開示のみ）。
- **発火 signature（変種が意図どおり効いている実測証拠）**: decode 窓 verify 行の `n_cpy` が
  baseline **6 → probe 1**（probe 全 1,152 行・base 全 912 行/dev）、`n_get_rows` 4 不変。
- GPU 使用 **~1.7 分**（見積 25–30）・最長無音 **~30 s**（見積 ~3 分）。ビルド 243 s は非 GPU。

## 6. 副産物と教訓

- **removable 5 cpy = decode cpy バイトの 92.0%**（bytes/round: B60 96.26→7.65 MB・A770 74.87→5.95 MB。
  残り 1 cpy = conv-hist store）。**S6-05 (a′) 静的分解の未確定事項（removable のバイトシェア）が probe の
  副産物として実測確定**され、(a′) の実施は不要になった。判定の根拠は §5 の直接実測であり、
  シェアは band 解像の中間量的な位置づけ（D3 の上限は「全 CPY」上位包絡のまま §3 の表が正しい）。
- **verify round 構造**（将来の replay 経路作業へ移転可能な定義）: §3 の 48 行定義・発行数え
  （`n_gdn_replay>0` short 2,112/40k 3,072）・decode 窓 slice の指紋（cpy 6 / get_rows 4）。
- **probe 教訓（常設）**: 意味論を壊す計測変種の差は **round 形状 matched の span でしか語れない**。
  end-to-end の per-round 比（server `predicted_ms/rounds`・窓 total/(n−1)）は受容崩壊によるラウンド
  形状差で ~1.6 倍に水増しされる（2.95/3.22 vs 1.86）。`predicted_ms/rounds` 2.95% は形状不一致で
  拒否済 — 同一事象の拒否読みとして両方をここに記録する。
- probe のような意味論破壊ビルドは**精度の証明に一切使えない**（出力不正は織り込み。acceptance/mean-len は
  本番値でないことの併記のみ）。round 時間以外の副次効果（ラウンド数増・末尾形状差）は主指標から除外する。

## 7. 停止条件・制約遵守・資産の処分

| 項目 | 状態 |
|---|---|
| census NO-GO 停止条件（上限 <2%） | census 時点では**不成立**（band 残留）→ オーナー待ち発火 → 裁定で判別 probe → 判断ライン 1.86% < 2.0% が成立し、**裁定済みの手順として NO-GO 締**。packet レベルの結末は停止条件の経路と同一（NO-GO で閉じる） |
| 出力ずれ（速くても不採用） | **非発火**。製品コードは不変（計器 patch は env 既定 OFF・probe 変種は計測専用で本番使用禁止）。正確性腕は実行されずに取消（S6-11） |
| 前提ドリフト | **報告なし**（Plan・S6-01〜S6-05P いずれもドリフト申告なし。packet 基点 = 実測 tip `79ab8b248`） |
| 非包含条項 | #34190（案B）・W8 展開（案D）・indexer XMX 再開 = **持込みゼロ** |
| merge / push / tag / 本番 restart | **なし**（NO-GO により依頼自体が不発生。本番 llama-server は全時点 inactive 実測 — 不接触） |
| 作業ブランチ `p006-gdn-fuse`=`bba7cbd4e` | **保持**（census 計器 patch・env `GGML_SYCL_GRAPH_CENSUS` 既定 OFF・+568 純加算）。**merge しない・削除しない**（削除はオーナーのみ） |
| 計測専用 `p006-probe`=`8e27b0df4` | **保持**（MEASUREMENT ONLY・NEVER MERGE マーカー）。**merge しない**は機械確認（`git branch --merged campaign-2026-12` に p006 系ブランチなし・本締手続直前にも再実行）。**削除しない**（削除はオーナーのみ） |
| 証跡コミット列（`campaign-2026-12`） | `0375491d3`（packet 追跡）→ `b1eb3f93d`（S6-01）→ `950e2aef5`（S6-02）→ `013f6e7e6`（S6-04 窓1 bundle）→ `86edcebae`（S6-05P probe bundle）→ 本結果 1 件 |
| GPU 実使用 | 窓1 **19.5 分**（見積 40–60・最長無音 5.0 分）＋ probe **1.7 分**（見積 25–30・最長無音 ~30 s）。**窓2・窓3 は実行せず** |
| Arc 側残置物 | `/.packet002/p006-run/s605p/`・`/.packet002/repo/p006probe*`（ビルド・読み取り参照先）。nest 作業ブランチは `p006-gdn-fuse` に復元済 |

## 8. 再開条件の種（判定文の射程の明記・事実であり提案ではない）

result-005 §10 の non-firing 残余の書き方に倣い、判定文の射程を事実として固定する:

- probe が測った節約 1.86% は「replay の 5 cpy 除去そのもの」の**上界**である（融合オーバーヘッドゼロの
  楽観変種での実測）。この上界が判断ライン 2.0% を下回ったのだから、**replay 融合をいかに設計・実装しても
  本番形状（premise-sheet §本番構成）でこの実測を超える節約は期待できない**。本 NO-GO は設計選択に
  依存しない上界レベルの結果である。
- 継続の要否・どのような前提変更のもとで再開するかは**オーナーの判断**が残る。裁定は再開条件を含まなかった
  ため、本結果は具体的な再開条件を発明しない（result-005 §7/§10 のような再開条件リストは本 packet の裁定には
  存在しなかった、が事実）。

## 9. 再抽出コマンド（すべてオフライン・読み取り専用・本セッション実行済）

```bash
# 発火回数（生 TSV 数え直し）: 期待値 2112 / 3072（n_gdn_replay=9 列目）→ 実測一致
awk -F'\t' 'NR>1 && $9+0>0' campaign/packets/logs/packet-006/S6-04/arc_evidence/census/short_verify_on.tsv | wc -l
awk -F'\t' 'NR>1 && $9+0>0' campaign/packets/logs/packet-006/S6-04/arc_evidence/census/k40_verify_on.tsv | wc -l

# 生 TSV 行数（§3 乖離申告）: 4 本のデータ行合計 = 45288（S6-05 返答の 39288 は再現せず）
cat campaign/packets/logs/packet-006/S6-04/arc_evidence/census/*.tsv | grep -vc '^seq'

# D3 上限 4 セル（prod-scaled med: 3.11 / 4.99 / 1.67 / 2.68）
grep 'production-scaled' campaign/packets/logs/packet-006/S6-04/analysis/census_analysis.txt

# probe 主指標表（146.54→143.81 = 1.86%・med 1.52%・dev 別 1.87/1.86）と拒否読み（2.95/3.22%）
sed -n '7,33p' campaign/packets/logs/packet-006/S6-05P/analysis/savings_metrics.md

# 主指標の生 TSV 直再計算（本セッション: 窓=t0+prompt_ms 以降の n_gdn_replay>0 行を 48 行 round に分割し
# 先頭→次先頭 span。実測: probe 1152 行/dev・n_cpy=1・span_mean 143.81・7.65/5.95 MB/round |
# base 912 行/dev・n_cpy=6・span_mean 146.54・96.26/74.87 MB/round → 節約 1.86%・
# removable シェア 1-7.65/96.26 = 92.05%。スクリプトは savings_metrics.md と同定義）
python3 - <<'EOF'
import csv, json, statistics as st
for arm in ['probe','base']:
    rec=[json.loads(l) for l in open(f'campaign/packets/logs/packet-006/S6-05P/runs/{arm}/requests.jsonl')][-1]
    w0=(rec['t0']+rec['prompt_ms']/1000.0)*1e9; tot=[]; by=0; n=0
    for dev in ['0','1']:
        rows=[r for r in csv.DictReader(open(f'campaign/packets/logs/packet-006/S6-05P/census/{arm}_verify.tsv'),delimiter='\t')
              if int(r['n_gdn_replay'])>0 and float(r['epoch_ns'])>=w0 and r['dev_id']==dev]
        rows.sort(key=lambda r:int(r['epoch_ns'])); rnds=len(rows)//48
        heads=rows[:rnds*48:48]
        tot += [(b_c-a_c)/1e6 for a,b in zip(heads,heads[1:]) for a_c,b_c in [(int(a['epoch_ns']),int(b['epoch_ns']))]]
        by += sum(int(r['copy_bytes']) for r in rows)/rnds; n += 1
    print(arm, 'span_mean_ms=%.2f' % st.mean(tot), 'MB/round=%.2f' % (by/n))
EOF

# 拒否読みの算術（3695.009/25=147.80 vs 3046.054/20=152.30 → 2.95%）
python3 -c "print(1-3695.009/25/(3046.054/20))"   # ≈ 0.0295

# 資産・非 merge 確認
git rev-parse p006-gdn-fuse p006-probe             # bba7cbd4e… / 8e27b0df4…
git branch --merged campaign-2026-12 | grep p006 || echo 'not merged (期待どおり)'
git diff --stat bba7cbd4e 8e27b0df4                # 単一ファイル delta-net-base.cpp +18/−3
```

## 10. 10行判定

1. **判定: packet-006 は NO-GO**（オーナー裁定 2026-12-18 で事前確定した判断ライン「判別 probe の節約
   <2.0% → NO-GO」が実測 **1.86%** で成立）。**merge・push・tag・本番 restart なし**。S6-06〜S6-14
   （設計メモ・実装・正確性窓・速度窓）は取消。
2. **作業1 census: 2% ゲートは band 残留**（production-scaled 正本読み: 短文脈 B60 **3.11%**/A770 **4.99%**・
   40k B60 **1.67%**/A770 **2.68%**。NO-GO 停止条件「両文脈 <2%」は短文脈で不成立、最楽読みでは全 0.74–1.53%）。
   S6-05 の独立再導出（ラベル再裁定 0 不一致・算術 16 セル一致）を継承。行数「39,288」のみ生計数 45,288 に
   訂正（実質不影響・§3 申告）。
3. **判別 probe (b) を直接実測**（計測専用変種 `p006-probe`=`8e27b0df4` が replay の 5 cpy をスキップ・
   意味論明示破壊・merge 禁止。matched baseline=S6-04 `short_verify_on` の同一窓再走）:
   主指標 span 平均 **146.54→143.81 ms = 節約 1.86%**（med 1.52%・dev 別 B60 1.87/A770 1.86・
   全 defensible 読み 1.5–1.9%）。**< 判断ライン 2.0%**。
4. **probe は楽観上界**（cpy 除去そのもの・融合オーバーヘッドゼロ）。**実装融合の節約がこの実測を超えることは
   期待できない**ため、1.86% < 2.0% は設計選択に依存しない上界レベルの NO-GO 根拠である（射程の明記は §8。
   result-005 §10 の non-firing 残余の書き方の前例に倣う）。
5. **拒否読み（開示）**: `predicted_ms/rounds` **2.95%**・窓 total 3.22% は受容崩壊による形状不一致で不採用
   （probe acceptance 0.55714 vs baseline 0.77193・最終ラウンド 110.9 vs 126.4 ms）。主指標の ~1.6 倍に
   水増し — 教訓: 破壊計測の差は round 形状 matched span でしか語れない（§6）。
6. **副産物: removable 5 cpy = decode cpy バイトの 92.0%**（bytes/round B60 96.26→7.65・A770 74.87→5.95 MB・
   発火 signature n_cpy 6→1 全 1,152 行）。S6-05 (a′) の未確定バイトシェアを実測確定し、静的分解は不要に
   なった（判定根拠は §5 の直接実測）。
7. **replay 経路は本番形状で発火していることが census で確定**: `n_gdn_replay>0` verify 行 short **2,112** /
   40k **3,072**（decode 腕 0・C-1: `fuse_gdn_cache=0` は不発の証拠にならない）。round = decode 窓内 48 行と
   独立検証済。つまり NO-GO は「経路が通っていない」ではなく「通っているコピーの上界がゲート未満」である。
8. **停止条件**: 出力ずれ=非発火（製品コード不変。probe の出力不正は計測専用変種の設計どおりで証拠系に影響なし）。
   前提ドリフト=報告なし。非包含 #34190・W8・indexer XMX=持込みゼロ。guards 全緑・本番 llama-server
   全時点 inactive（不接触）。
9. **資産**: `p006-gdn-fuse`=`bba7cbd4e`（census 計器 patch・env `GGML_SYCL_GRAPH_CENSUS` 既定 OFF・+568 純加算）
   と `p006-probe`=`8e27b0df4`（MEASUREMENT ONLY）は**保持・非 merge**（`git branch --merged` 機械確認）で
   **削除しない**（削除はオーナーのみ）。証跡コミット列 `0375491d3`→`b1eb3f93d`→`950e2aef5`→`013f6e7e6`→
   `86edcebae`→本結果。GPU 実使用 窓1 **19.5 分**＋probe **1.7 分**（窓2/3 実行せず）。
10. **再開はオーナー判断のみ・再開条件は裁定に含まれず**（§8）: probe が測ったのは 5 cpy 除去そのものの
    upper-bound であり、これが <2.0% である限り replay 融合の実装ではそれ以上の節約は期待できない。
    この事実を変えない再開（同一前提での再試行）は判断ラインと矛盾する。次に動く判断はすべてオーナー。
