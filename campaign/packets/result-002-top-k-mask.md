# パケット002 結果: fused TOP_K_MASK（#33697）単独取り込みと実測

- 実行: 2026-12-15（S-08 確定）/ 前提シート v1（版一致。packet-002 v1 / シート v1。gate 1 通過）
- 対象: 作業ブランチ `top-k-mask` @ `9b26302a8570023403c1d3b02c1ae82ff4026c6f`
  （= `campaign-2026-12` @ `714a139ec` への `git cherry-pick -x fd214da4e`、`#33697`）
- 方法: S-08 は GPU 作業なし。引用する実測値は全て `campaign/packets/logs/packet-002/` の
  pinned bundle から**本ステップで再抽出**（コマンド付き）し、S-06（Test・ゲート検証）と
  S-07（Challenge・反証）の指摘を織り込んで確定させた。S-05 bundle には一切触れていない
  （append-only。`logs/packet-002/` 以下の証跡は元のまま）。
- **ビルドモード（必須注記）: 両腕 JIT の明示假定**（`GGML_SYCL_DEVICE_ARCH` 未設定）。
  S-01 の本番 AOT/JIT 確認は 2 連続 `ECONNREFUSED` でブロック中のため D3 許可で JIT 既定。
  腕間比較は同一ビルドモードなので有効。本番絶対値は R3 で保留
  （S-02-build-evidence.md §0、S-06-gate-verification.md:164-166）。
- merge はしていない（D6。G-B は owner 判断）。

---

## 1. 差分

`git diff --name-status 714a139ec..top-k-mask` = 3 ファイル、**+201/−0（追加のみ）**。
新設 `top-k-mask.{cpp,hpp}` は upstream `fd214da4e` と**バイト同一**、
`ggml-sycl.cpp` は 3 hunk（include 1 / compute_forward case / supports_op return）のみ。
追加 6 行は upstream の追加 6 行とバイト一致で、配置文脈だけ削除済み hunk の除去由来
（S-03-code-review.md:11 PASS、F-00 :110-121、D2 逸脱なし）。

```diff
@@ ggml/src/ggml-sycl/ggml-sycl.cpp @@
+#include "ggml-sycl/top-k-mask.hpp"                 （生存 gated_delta_net.hpp の隣）
+        case GGML_OP_TOP_K_MASK:                    （compute_forward: 生存 TOP_K の直後）
+            ggml_sycl_op_top_k_mask(ctx, dst);
+            break;
+        case GGML_OP_TOP_K_MASK:                    （supports_op: TOP_K の直後・ACC の前）
+            return op->type == GGML_TYPE_F16 || op->type == GGML_TYPE_F32;
```

- 削除済み op の case（`TIMESTEP_EMBEDDING`/`RWKV_WKV6`/`RWKV_WKV7`/`GATED_LINEAR_ATTN`/
  `POOL_2D`/`POOL_1D`/`CROSS_ENTROPY_LOSS`）と `pool.hpp`/`xmx-compat.hpp`/
  `cross_entropy_loss.hpp` include の**復活 0 件**（機械 grep、S-02 §1・S-03 ①）。
- シンボル（Arc `nm` 実測、S-02 §2）: baseline 0 件 / after は op 1 + f32 15 + f16 15。
  両腕フルビルド error 0・`top-k-mask.*` 由来警告 0・JIT。
- 腕同一性は `bin_sha`（baseline `3047c467…` / after `d9874b05…`）で持つ。
  `conditions.txt` の `git=` 行は stale な branch ラベルなので**引用しない**（S-07 F-05、:206-211）。

## 2. 実測ログの所在

`campaign/packets/logs/packet-002/`（本コミットに同梱）:

| 文件 | 中身 |
|---|---|
| `S-02-build-evidence.md` | ブランチ・cherry-pick・両腕ビルド（JIT 注記） |
| `S-03-code-review.md` | diff レビュー PASS（①〜④） |
| `S-04-harness-validation.txt` | ハーネス静的検証（pinned sha `84104ed0…`） |
| `S-05-run/` | GPU 実測窓 bundle（README が索引。単一停止窓 11:13:18Z→12:34:31Z=81m13s、直列1系列） |
| `S-06-gate-verification.md` | Test による採用ゲート3項目検証（3/3 PASS 判定） |
| `S-07-challenge-findings.md` | Challenge 反証（F-01〜F-06。助言） |

## 3. 採用ゲート判定（packet-002 の3項目 + 容量の補足）

### Gate 1 正確性一致 — **PASS（実行済みスコープ ≤34k に限る）**

- greedy 3 + needle 3腕（early-short 4,119 / late-long 33,989 / early-long 33,989＝異常域）が
  全 ID 両腕一致（content sha256 全長一致、needle code は `KX-7391-QZ` 両腕発見）。
  異常域腕は must-PASS でなく**両腕一致判定**（R1 準拠。一致したが前提 §既知事実どおり「異常解消」とは扱わない）。
  証拠: `S-05-run/run/compare/verdict.txt:1-11`、`S-05-run/window.out:42-43`
  （`CHECK n_ids=6 diverging=0` → `ACCURACY CHECKPOINT PASS`）、S-06 §Gate 1（:24-48）。
- **スコープ限定が必須**: セッション長（61,961 / 108,438 tokens）では greedy 出力が
  両腕で**割れる**（下記 F-01）。S-06 は「PASS」（:24）、S-07 は「PASS as executed…
  scope-bounded. Session-length greedy output DIVERGES at ≥62k」（:25、F-01 :37-83）。
  本結果は S-07 のスコープ表記を採用し、F-01 を未解決反証として §5 に残す。

### Gate 2 CPU フォールバック消滅 — **PASS**（数値は S-07 補正版）

本ステップでの再抽出（`cd S-05-run/run` で実行、出力は baseline / after）:

```sh
for a in baseline after; do
  zgrep -c 'op->op=TOP_K_MASK.*-> false'              $a/fallback/server.log.gz  # 320 / 0
  zgrep -c 'call ggml_sycl_op_top_k_mask:'            $a/fallback/server.log.gz  #   0 / 832
  zgrep -c 'compute_forward: dst=indexer_sel.*op=CONT$' $a/fallback/server.log.gz # 832 / 0
  zgrep -c 'resolve_fused_ops'                        $a/fallback/server.log.gz  #   2 / 0
done
```

- ゲート文言どおり **before>0 → after=0**: CPU 実行決定行 320→0、ロード時
  `resolve_fused_ops … disabled` 警告 2→0、**fused SYCL 実行 0→832**。
  baseline の `indexer_sel-N` が `op=CONT` で 832 ノード = cross-backend（CPU→SYCL）の同期コピーで、
  消えた同期の実体そのもの（S-07 F-02、:98-100）。
- **1664 / 3328 は伝播しない**: `S-05-run/run/mechanism_evidence.md:8` と
  `S-05-run/README.md:41-45` の「executions 1664」は 1 実行 4 行形状
  （supports-true / compute_forward / call / done）×832 のダブルカウント。真の
  実行・ノード数は **832**（S-07 F-02、:84-127「the write-up's numbers must not be
  propagated」。上記 colon 形 grep で独立確認済み）。元証跡ファイルは append-only のまま非変更。
  同様に「aux-op reductions が 1664 の整数倍」も見かけの算術（本来 832 基準、S-07:117-118）。
- **compare.py の mechanism FAIL は計測にしない**（既知の壊れた proxy）:
  predicate `hits1 == 0`（`run/tools/compare.py:91`）は hits パターンが
  `top_k_mask|TOP_K_MASK`（`run-topk-mask-v3.sh:71`）で、正常な baseline でも
  `GGML_SYCL_DEBUG=1` の `-> false` 決定行を必ず拾うため**原理的に成立し得ない**
  （S-06 §Gate 2 裁定、:82-104。S-07 F-02、:120-127。`verdict.txt:12` の FAIL 表示自体は
  proxy 由来）。S-06 Note 1 の方針で**正本ハーネスは v3.1 に修正済み**（§7）。

### Gate 3 セッション総時間非悪化 — **PASS**。読みは二つ并存

- `TOTAL_SESSION` **739.639 s → 718.780 s = −2.82%**（限度 +2.0%。`verdict.txt:15`、
  `run/<arm>/session/session_summary.txt`）。初期 prefill（61,961 tok、cache_n=0）+
  追記 prefill 3 回（cache_n 59,909/75,426/90,906 = 増分 prefill の証拠）+ decode を含む。
  acceptance / mean len は両腕 raw 記録（前提シート硬ゲート3。baseline 0.59259〜0.79167・
  合計 accepted/generated 134/213、after 0.61654〜0.95238・139/205、
  `run/<arm>/session/acceptance_lines.txt`）。
- **読み 1（S-06、:121-148）**: ゲートは片側（悪化しなければよい）で、acceptance が after に
  有利な交絡を全て無視しても prefill 支配の step0 単体（351.3→342.8 s）が −20.9 s 中 −8.4 s を
  稼いでおり「improvement, not regression」として PASS。
- **読み 2（S-07、F-03 :129-147・routing :252-254）**: acceptance 交絡の上限は ≤~1.1 s
  （decode はセッションの 2.51%）で判定は持つが、両腕の生成 draft が同量でなく
  （135/27/24/27 vs 133/27/21/24）且つ draft 路径自体が step0/2/3 で割れているため、
  **−2.82% は便益の精密値ではなく headline**。non-regression として報告せよ。
- **本結果の表記**: 両読みを上記で併記したうえで、判定文は「**非悪化（PASS）**。
  −2.82% の便益確定はしない」（S-07 F-03「headline, not a precise benefit」:143-147 に従う。
  F-01 が (a) に決着した場合は step0/step3 の prefill 利得の解釈も変わるため、数値の過大計上を避ける）。

### 容量（補足。採用ゲート外）

slope（KiB/token、ub2048/1024/512）= 17.07/10.81/1.03 で**両腕一致・不変**。
最大 |Δ| = **0.0005**（ub512。`README.md:52` の「≤ 0.0002」は under-report で実値はこれ、
S-07 F-04、:188-190。S-06 :150-157 とは実値で一致）。ただし計器が弱い
（n=3・r²≈0.675-0.681・probe 飽和。検出力は「大きく動いたか」程度。S-07 F-04）で、
腕間の**ロードレベルずらし −2.6 GB（ub2048）は未説明**（外部割り当てが混入する合計計測のため
「傾き一致」以外の引用不可）。「傾き不変が予想」は満たされ、sel-mask 切り分け報告は発火しない。
前提シート 42.6/39.7/37.4 との絶対値比較は不可（2-GPU 計上の別計器。README.md:53-55）。

## 4. 停止条件の判定

| 停止条件 | 該当 | 根拠 |
|---|---|---|
| 正確性がずれる | **実行済みスコープ（≤34k）ではなし**。セッション長 ≥62k の両腕 sha 割れは**未解決**（F-01。機序 (a)(b) の判別に control run が必要で、黙って発火も握りつぶしもしない） | §3 Gate 1・§5 |
| 前提ドリフトを見つけた | **新規なし**。env 7変数一致・両腕条件ヘッダ 12/12・JIT 注記済み（S-06 §Supplementary、S-07 F-03 sub-confounders） | 同上 |
| （premise）版一致 | はい（v1） | 冒頭 |

## 5. F-01 — G-B 宛ての未解決反証行（これ1本）

セッション greedy（temp 0・seed 1234 同一）で step0（61,961 tok）と step3（108,438 tok）の
content sha が両腕で異なる。本ステップ再抽出: `window.out:71` `521e718fd2f5` vs `:88`
`bbdc4739fcc6`、`:77` `bbcb3832e70c` vs `:94` `f95bc86d61fc`（step1/2 は一致:
`4da1cb1772ae`・`24aa68069837`）。step2 は最終トークン一致なのに draft 統計が
19/24→20/21 で、CPU フォールバックと fused kernel がビット同一でないことは最低確認済み
（S-07、:43-53）。bundle には **run-to-run control が無い**（baseline が session を1回しか走っていない）ため、

- (a) fused kernel が長文脈で mask cutoff 付近の選択を変える、か
- (b) QSA/DPAS-FA 系がそもそも run-to-run 非決定で、腕間差は既存ノイズか

を区別できない（S-07 F-01、:54-59）。**決着させるのは S-07 指名の control run**:
同一セッション fixture に対して**baseline バイナリを2回**走らせ step0/step3 sha を比較
（S-07、:74-83。追加 GPU run だが窓圧なしの安価なもの）—
sha が動けば (b)=スタックが ≥62k で非決定（long context の腕間 sha 主張全般が無効になり
正確性ゲートの方法論そのものを変える話）、安定なら (a)=after 腕の正確性反証で
#33697 の採用の妥当性そのものを疑う。S-07 routing（:258-260）はこれを
「G-B の merge 判断の前に解消すべき1本の open line」として owner へ送っている。

## 6. ハンドオフ対応（S-06・S-07 から S-08 宛ての明示分）

| 指示 | 対応 |
|---|---|
| S-06: 10行判定にビルドモード明記（両腕 JIT 假定・S-01 blocked・ARCH 未設定） | 冒頭・10行判定 2 行目 |
| S-06: compare.py の FAIL を計測として引用しない。raw counters + re-grep コマンド | §3 Gate 2（コマンド付き。FAIL は proxy 由来と明記） |
| S-07: 1664/3328 を伝播しない。832 を使い元証跡は触らない | §3 Gate 2（自前 zgrep で 832 確認。元ファイル非変更） |
| S-07: F-01 を未解決として保持、control run を名指し。−2.82% は両読み併記 | §5・§3 Gate 3・10行判定 4,5,8 行目 |
| S-06 Note 1: 正本ハーネスの mechanism predicate 修正は「S-08 時に」 | §7 に実施して記載 |
| S-06 Note 2 / S-07 F-05: `git=` stale 行を引用しない | §1 に方針記載・本全文で引用なし |

## 7. 成果物状態（差分・ログ・コミット・ハーネス）

- 本ファイル + `campaign/packets/packet-002-top-k-mask.md` +
  `campaign/packets/logs/packet-002/`（S-02〜S-07、`S-05-run/` bundle 含む）を
  **`campaign-2026-12` にコミット**（本コミット）。
- **GitHub origin への push は実行環境に認証情報がなく不能**（S-02 §1 の事情のまま）。
  owner 手順: 鍵のあるマシンで `git push origin campaign-2026-12 top-k-mask`
  （`campaign-2026-12` の既存未 push 3 コミットと一括が自然）。
- 正本 `campaign/run-topk-mask-v3.sh` を **v3.1 に修正**（S-06 Note 1 の「S-08 時に」を履行）:
  mechanism gate を壊れた `hits1 == 0` proxy から
  `topk_fallback >0→0` + `topk_exec 0→>0` の述語へ（fallback phase が counters を追加収集、
  旧出力 bundle への compare は「判定不能＋再抽出コマンド」表示に）。
  sha256 `84104ed0…` → `b1fea5823ac42571857f7ba26f7f140f16d021953ec98d195890944967f51359`。
  検証は `sh -n`・`bash -n`・埋め込み compare.py の `py_compile`・書式文字列の実行確認まで
  （S-08 の dispatch 制約「ハーネスを実行しない」により `selftest` コマンドは**未実行**。
  次利用の前に GPU なしの `selftest` 実行を推奨）。**S-05 bundle 内コピーは pinned のまま
  （`84104ed0…` 不変。S-04 検証記録との対応はこれで保たれる）**。
- 実測 bundle の在りか（Arc）: `/mnt/nvme/XeLlama.cpp/.packet002/`
  （`repo/bbase` @ `714a139ec`・`repo/bafter` @ `9b26302a8`・`s05-window/` の生ログ）。
  `.packet001/` は非変更。共有作業ツリーで git の書き込みなし。
- **本番 llama-server は停止中のまま**（窓後に restart 証跡なし。owner の判断・実行、
  S-06:189-191）。

## 8. 残作業（G-B 前後。本パケットのスコープ外）

1. **F-01 control run**（baseline ×2・session fixture・追加窓ほぼ不要）→ G-B で結果添付。
2. **S-01 の回収**（本番 environ の `GGML_SYCL_DEVICE_ARCH` 1 行）。AOT 判明時は R3 に従い
   両腕同一 arch で再 configure→実測し直さないと**絶対値**は本番と別モード。
   腕間比（本結果）は有効なまま。XMX 論点 A/C の入力でもある（result-001 §4）。
3. owner: 本番 restart、`top-k-mask`→統合ブランチ merge（D6）、GitHub push。
4. ハーネス再利用時: v3.1 であること確認 + `selftest`（事前、GPU なし）。
   候補2（未説明 5.9 KiB/token）・候補3（session replay）への流用は plan §Planning Notes 準拠。

---

## 9. 10行判定

1. **差分**: #33697（`fd214da4e`）単独 cherry-pick → `top-k-mask` @ `9b26302a8`（基点 `714a139ec`）。
   3 ファイル +201/−0、新設 2 ファイルは upstream とバイト同一、削除 op case・include 復活 0、
   追加 6 行のみで挙動変更は TOP_K_MASK 経路に閉じる（S-03-code-review.md:11,:110-121 PASS・F-00）。
2. **ビルドモード**: 両腕 **JIT の明示假定**（`GGML_SYCL_DEVICE_ARCH` 未設定。S-01 の本番 AOT/JIT 確認は
   2 連続 `ECONNREFUSED` でブロック中のため D3 許可で JIT 既定。S-02 §0・S-06:164-166）。
   腕間比較は有効、本番絶対値は R3 で保留。
3. **ゲート1 正確性: PASS — ただし実行済みスコープ（≤34k）に限定**。greedy 3+needle 3腕の 6 ID が
   全長 sha256 両腕一致・needle code 全腕発見（`S-05-run/run/compare/verdict.txt:1-11`、
   `window.out:42-43`。S-06 §Gate 1 :24-48「PASS」）。異常域腕（early-long 33,989）は両腕一致で
   異常解消とは扱わない（前提 §既知事実）。S-07 はこれを「scope-bounded」と条件付ける（S-07:25）。
4. **セッション長（≥62k）はスコープ外: step0/step3 の greedy sha が両腕で割れる**
   （本ステップ再抽出 `window.out:71` `521e718fd2f5` vs `:88` `bbdc4739fcc6`、
   `:77` `bbcb3832e70c` vs `:94` `f95bc86d61fc`。S-07 F-01 :37-83 High）。run-to-run control が
   無く、カーネル選択のずれか、既存の非決定かも区別不能。
5. **F-01 が G-B 宛ての未解決反証行で、決着させるのは S-07 指名の control run**
   （同一 session fixture に baseline バイナリを2回。sha が動けば≥62k でスタック非決定＝
   長文脈の腕間 sha 主張が全般に無効、安定なら after 腕の正確性反証。S-07 :74-83,:258-260）。
   merge 判断はこの control を先に。
6. **ゲート2 機序: PASS（before>0→after=0・S-07 補正 counter）**。自前再抽出
   （`cd S-05-run/run` で `zgrep -c 'op->op=TOP_K_MASK.*-> false'`=320→**0**、
   `zgrep -c 'call ggml_sycl_op_top_k_mask:'`=0→**832**、
   `zgrep -c 'compute_forward: dst=indexer_sel.*op=CONT$'`=832→**0**、`resolve_fused_ops` 警告=2→**0**。
   パターン出典 S-07:265-271）。CPU→SYCL の CONT 同期コピー 832 ノードが消える＝削除された同期の実体。
7. **1664/3328 は伝播禁止の実行回数**（mechanism_evidence.md:8・README.md:41-45 の 1664 は
   4 行形状×832 のダブルカウント、真値 832。S-07 F-02 :84-127。元証跡は append-only で非変更）。
   compare.py の mechanism FAIL（`verdict.txt:12`）は正常 baseline でも成立し得ない壊れた proxy
   述語 `hits1==0` の裁定済み artifact（S-06:82-104,:177-182・S-07:120-127）で、計測には使わない。
   正本ハーネスは v3.1 に修正済み（`84104ed0…`→`b1fea582…`。bundle 内 pinned コピー不変）。
8. **ゲート3 総時間: 非悪化 PASS**（739.639→718.780 s=−2.82%、限度 +2.0%、増分 prefill 3 回込み、
   acceptance/mean len 両腕 raw 併記。`verdict.txt:15`）。**読みは両説併記**: S-06 は片側ゲートとして
   余裕の PASS かつ acceptance 運を全除外しても prefill 支配 step0 だけで −8.4 s 寄与と判定
   （S-06:121-148）、S-07 は交絡 ≤~1.1 s・draft 路径割れを理由に「−2.82% は headline で
   benefit ではない。non-regression として報告せよ」（S-07:129-147,:252-254）。本判定は
   後者に寄り「非悪化」までを主張し、−2.82% の便益確定は保留する（保留の直接の根拠は
   S-07 F-03「not strictly the same work… a headline, not a precise benefit」:143-147・
   routing :254。F-01 が (a) 決着なら step0/step3 の step 帰属も再論）。
9. **容量（補足）**: 傾き 17.07/10.81/1.03 KiB/token 両腕一致、最大 |Δ|=**0.0005**（ub512。
   README.md:52「≤0.0002」は under-report（実値の方が大きい）で実値採用。S-07 F-04 :188-190）。n=3・r²≈0.68・飽和の
   弱計器ゆえ結論は「動かず」まで。腕間 −2.6 GB のレベルずらしは未説明（外部割り当て混入の合計計器）で、
   傾き一致以外の引用はしない。
10. **結論**: 採用ゲート3項目は上記証拠で PASS。ただし **F-01 を未解決として G-B へ送る**
    （黙って merge 可にしない。escalation 順: ①F-01 control run → merge 判断、
    ②S-01 本番 AOT/JIT 回収（R3 絶対値の再確認。XMX 論点の前提事実）、
    ③本番 restart と GitHub push は owner。merge は実行せず D6 遵守）。
