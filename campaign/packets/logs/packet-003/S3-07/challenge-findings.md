# S3-07 反証 findings — packet-003（交絡チェック・助言のみ・実行なし）

- 実施: 2026-12-16 / Challenge（Row dispatch）。S3-06（Test）と並行で、**S3-06 の結論は論拠にしていない**
  （全数自分で再抽出）。作業の途中で S3-06 が回収されたため、S3-08 向けの突合のみを末尾 §S3-06 追補に書く。
- 受理条件の正本: `.workflow_doc/10_plan.md` v2 §Task Breakdown **S3-07 行**
  （交絡候補: acceptance 変動 / cache / env・ビルドモード / 単一デバイスの配置効果 /
  サンプル数 n=2 の弱さ / STABLE 腕の一致が偶然である確感 → 各判定に当てて持つか崩れるかを
  証拠行付きで返す。計画再スコープ禁止）。
- 方法: **読み取りのみ**（GPU なし・Arc 機非接触・スクリプト改修要求なし・run 再開要求なし）。
  引用した数値はすべて本セッションで自分で再抽出したもの。既存証跡は 1 ファイルも変更していない。
- 外部調査: 不要（論拠はすべて repo 内のソースとバンドル内のログ。Web Research は使っていない）。
- 証跡バンドルの健全性（読み取りの前提確認として実測）:
  `sha256sum -c EVIDENCE_SHA256.txt` → S3-04 **28/28 OK**・S3-05 **55/55 OK**。

---

## 0. 総括 — 何が持ち、どこが言いすぎか

| 申告された判定 | 反証後の評価 | Severity |
|---|---|---|
| S3-04 腕内 run-to-run 安定（bbase 6/6・after 6/6）・腕間 6/6 AGREE・GATE-REVIEW ゼロ | **事実として保持**（24 行の sha を自前で再抽出し全一致を確認。`phase1_verdict.txt` とも一致） | — |
| S3-04「S-09 §6 の留保が解消」 | **射程を限定して保持**（解消されるのは「対照を実施した」という方法論的留保。≤34k の決定論の証明にはなっていない → F-06・F-07） | Medium |
| S3-05 3 腕の判定（dfoff n=2 STABLE → n=3 MOVES／sdev MOVES／spfa0 MOVES） | **事実として保持**（sha・conditions・guards・単一逸脱を自前で再確認。dfoff r1 vs r3 の conditions 差は arm/date/rep マーカーのみを実測） | — |
| S3-05「3 候補すべての仮説に対する**陰性**」 | **言いすぎの恐れ**（陰性が意味するのは「その層は必要条件ではない」まで。関与・十分性・複数 source は除外していない → F-01） | High（文言） |
| S3-05 §1「値のアトラクター化」「bbdc4739 が S-05 after と一致」 | **観察としては可、解釈は時期尚早**（支持サイズが 11 サンプルから推定できず、選択効果も残る → F-09。result-003 では計数の記述に留めるべき） | Medium |
| 「≤34k 安定／≥62k 不安定」という対比 | **対比自体は保持**（≥62k の発散率 ≈80%（11 サンプル）vs ≤34k は 0 観測）。ただし「長さが効いた」単独の帰属は不可（デコード深度と instrument が交絡 → F-05） | Medium |

判定は崩れていない。崩れるのは *判定から先へ読んだ文* のほうで、それは主に result-003 の
文言で回収できる（§R を参照）。

---

## F-01 「全陰性」が意味するのは「必要条件でない」だけ（High・文言／解釈）

3 腕の各 MOVES は「**その設定を外しても非決定性は残る**」の証明で、これは正しい。
だが同じ文は次の 3 点を含まない:

1. **複数 source の可能性**。ある因子を外しても残る、は「その因子が source でない」を
   含意しない（A と B の独立な source がある世界で、A を外しても B が残る＝A の腕は陰性）。
2. **spfa0 の陰性は sparse FA の関与を降格しない**。`GGML_SYCL_SPARSE_FA=0` は sparse FA を
   **切る**（MKL の dense FA に切り替わる）ので、sparse FA が本番で持つはずの寄与を
   「ない」ではなく「置き換えた」状態で見ている。
   実際のコードには到達順非決定の箇所がある:
   `ggml/src/ggml-sycl/fattn-sparse.cpp:55-62`（`sparse_fa_compact_mask` が
   `atomic_ref … fetch_add` で gathered スロット番号を割り当てる）で、その 36 行目のコメントは
   「Unordered output is fine: softmax over the selected set is permutation invariant」。
   これは数学的には真だが**ビット単位では伪**（収集順が変われば FA 内の総和順が変わり、
   丸めがずれる）。しかも発火条件は長さ依存（`sparse_fa_applicable` /
   `sparse_fa_prefill_applicable` の ratio gate: `n_kv_g*2 ≤ K->ne[1]`、prefill gather は
   `n_kv/(2*n_kv_max) ≥ chunk(=32)`。`GGML_SYCL_SPARSE_FA_PREFILL=32` は本番値）。
   **本系列には発火の有無を示すログが無い**（全 run `debug=plain`・
   `GGML_SYCL_SPARSE_FA_DEBUG=0`。`run/*/session0/server.log.gz` に `sparse` 該当 0 行）ので、
   「sparse FA は本番で効いているか」は未測定である。
3. **層の同定には届いていない**（packet 作業3 の目的は「粗い切り分け」なのでスコープ内だが、
   result-003 が「層は絞れた」と読ませるのは不可）。

**保持される文**: 「DFlash off / 単一デバイス / sparse FA off のいずれを外しても ≥62k の
run-to-run 非決定性は消えない（3 候補はいずれも**必要条件ではない**）」。

再抽出: `grep -n "Unordered output is fine" ggml/src/ggml-sycl/fattn-sparse.cpp` ほか上記行番号。

## F-02 3 腕は等価な再現ではない。target 側に帰属できるのは dfoff のみ（Medium）

DFlash-on の 2 腕（sdev・spfa0）では drafter 経路が run ごとに動く。受容数が違うだけで
検証バッチングが変わり、**target の forward が決定論でも**出力 sha は割り得る。
実測（同一 fixture・同一バイナリ・20 秒間隔）:

| run | draft acceptance / mean len |
|---|---|
| sdev_r1 | 0.63846（83/130）/ 2.89 |
| sdev_r2 | 0.70492（86/122）/ 3.10 |
| spfa0_r1 | 0.72269（86/119）/ 3.15 |
| spfa0_r2 | 0.63846（83/130）/ 2.89 |
| dfoff_r1..r3 | 空（概念消滅＝R5） |

→ **非決定性が target 側の forward にある**と主張できるのは dfoff の MOVES だけ。
sdev/spfa0 の MOVES は「target か drafter か」を区別していない。3 腕を「同じ事実の 3 回の再現」と
書くと診断内容を過大評価させる。前提シートの規則（acceptance 併記）は守られており、
副産物として「同一入力で acceptance が 0.638〜0.723 に振れる」自体が長文脈の非再現性として
報告 value を持つ（S-09 の ctrl1/ctrl2 変動と同方向）。

出典: `S3-05/run/{sdev_r1,sdev_r2,spfa0_r1,spfa0_r2}/session0/acceptance_lines.txt`。

## F-03 sdev 腕は「単一逸脱」の実測で、実際には 3 条件（Medium）

conditions は正直（`-sm none -dev SYCL0`・`-c 98304` を名指し。rep 間で条件差なしも実測）。
ただし sdev run では次の 2 つが**追加で**成り立っている:

- **ctx 98304**（B60 24 GB の容量帰結。`run/sdev_r1_loadfail_ctx{262144,131072}/` に OOM 証拠）。
  → 参照 3 サンプル（ctx 262144）との絶対比較は 2 要因開き。S3-05 §4 の注意（腕内比較のみが証拠）は
  正しいので判定は無傷。
- **メモリフィッティングが有効**になる: テンソル分割の腕では
  `common_fit_params: … llama_params_fit is not implemented for SPLIT_MODE_TENSOR, abort`（dfoff・spfa0）で
  fit が走るが、`-sm none` の sdev では fit が進み、しかも
  `failed to measure the memory of the extra model, fitting without it`（drafter を測らずに採寸）が
  **sdev の 2 run にのみ**出ている。この路径は free device memory の照会値を入力に採寸を決めるので、
  sdev の実効設定は「固定値」ではなく「計算値」である。rep1/rep2 は同一 ctx に収まり
  conditions も同一なので本次元の判定は汚れないが、単一デバイスの本番形状（262144）は
  24 GB では表現できず、**配置の隔離实验は原理的に本番形状では出来ない**というのが R1 の本当の含み。

**助言**: result-003 の sdev 行は「単一デバイス（ctx 98304・fit 込み）でも MOVES」と条件付きで書く。
「デバイス間通信が原因でないと分かった」とは書かない（F-01 の 1 とも同じ方向）。

## F-04 phase2 bin=bbase により after 腕の ≥62k は未測のままだが、恐怖の根拠も見つからなかった（Medium）

S3-03 §B-5 の裁定（参照 3 サンプルと同一バイナリが要る／after を混ぜるな）は正しい。
帰結として ≥62k の after のデータは S-05 の 1 回（n=1）だけで、**result-003 は after の ≥62k 判定を
書けない**（「baseline と同じ分布の内側に収まる」という限定的表現のみ可）。

一方で「#33697 が新しい順序非決定の箇所を持ち込むのでは」という疑いについては、
静的・観測の両面で**支持する証拠が見つからなかった**:

- `ggml/src/ggml-sycl/top-k-mask.cpp`（after で新規有効化）にアトミックなし。
  `lightning-indexer.cpp`（両腕で 1664 実行）にもなし。
- op 総括が存在する唯一の workload（packet-002 S-05 fallback、両腕）で
  `ggml_sycl_op_top_k`（radix 側・アトミック 18 箇所）の実行は baseline 0 / after 0
  （`S-05-run/run/*/fallback/op_histogram.txt`。after に出るのは `ggml_sycl_op_top_k_mask` 1664）。
- ggml-sycl 全体でアトミックを持つのは `count-equal.cpp`（整数加算なので順序不変＝無害）、
  `fattn-sparse.cpp`（F-01）、`fused-gemm.cpp`、`topk-radix.cpp`。

注: この op 総括は 3.8k/11.3k の fallback workload のもので、62k session0 のものではない
（session0 は debug=plain で総括なし）。つまり「after が 62k で何かを加えるか」は**動的には未測定**。
気になるなら代替案 C（§A）が安い。

## F-05 ≤34k と ≥62k は horizon も instrument も違う（Medium）

自分で再抽出した出力長の事実:

- ≤34k（accuracy）: completion_tokens = 56 / 59 / 58（greedy 3 本）と **10 token**（needle 3 本）。
  needle 3 本は同一 sha を共有するので、**6 ID は実質 4 個の独立な出力**。
  全 24 リクエストで `logprob_sha256 = null` → トークン反転より下位の丸め漂移はこの計器では見えない
  （前世代 S-07 F-06 と同じ限界が本世代にも適用される）。
- ≥62k: completion_tokens = 128。かつ **11 サンプル（本世代 7 run ＋ S-05/S-09 の参照 4 行）全件の
  先頭 120 文字が同一**（`content_head` を突き合わせて実測 → distinct heads = 1）。
  → 発散は「先頭 120 文字より後」で起きる late flip。prefill の先頭トークン決めは壊れていない。
  なお全文は保存されていないので**正確な発散位置は本系列では測れない**（案 B の対象）。

含み:

1. **「長さが効いた」と「デコード深度が効いた」が分離されていない**。≤34k の計測 horizon は
   56〜59 token、≥62k の発散点は先頭 120 文字より後（目安で数十 token 相当）なので重なりは
   あるが、「34k 以下は安全」とは言えない（区間 34k〜62k は未測定）。
2. ≤34k の計器は sub-token drift に盲目、≥62k の計器（全文 sha）は 1 トークンの差でも MOVES に
   する。**2 つのゲートは感度が 1〜2 桁違う**ので、「≤34k 安定／≥62k 不安定」は同一尺度での
   比較になっていない。result-003 はこの非対称を 1 行でよいから明記すべき。
3. ≥62k の発散は**出力の破損ではなく near-tie の反転**（11 サンプル→6 値・先頭は全一致）。
   これは機構手がかりとして有用なので、アトラクター語よりこの事実を書く（F-09）。
4. 参考（owner 向けの事実・#33697 とは無関係）: 108k の step3 では同じ baseline バイナリが
   回答中の**数値そのもの**を変える — S-05 baseline と S-09 ctrl1 の head は
   "…all 1,536 entries mention pallets."、S-05 after と S-09 ctrl2 は "…all 1,516 entries …"
   （`packet-002/S-09-control/run/ctrl{1,2}/session/requests.jsonl` ほか）。
   sha が動く、より本番効能に効く文なので G3-B に渡す価値がある。

## F-06 サンプル数の弱さの定量（Medium）

- **≤34k**: バイナリあたり実質 3 サンプル/ID（S-05 の 1 回 12-15 ＋ S3-04 の 2 回 12-16）。
  greedy 3 ID × 2 回の一致 = 6 比較として、95% で
  `p ≤ 1 − 0.05^(1/6) ≈ 0.39`。
  つまり**「run を重ねるたびに最大 4 割の確率で割れる」可能性を排除できていない**。
  （各 run は 15 秒間隔の連続実行で相関寄りのため、この上界は楽観側。
  `matrix_phase1.out` L56-132 で間隔 15 秒を実測。）
  ≤34k の主張を実際に支えているのは n ではなく**世代間一致**（別日・別バイナリで同一 sha → F-08）
  であり、その旨に分けて書くのが正確。
- **≥62k**: `sha_matrix.tsv` の 11 サンプル（run 7 ＋ 参照 4 行）の値分布 5/2/1/1/1/1 から、
  ランダムな 2 サンプルが一致する確率の粗い推定は `(5·4 + 2·1)/(11·10) = 0.20` → 発散率 ≈80%。
  本世代 7 run だけなら 4/2/1 で `(4·3 + 2·1)/(7·6) ≈ 0.33` → 発散率 ≈67%
  （7 run は腕を混在させるため、この 67% は保存的側面の大きい数）。いずれにせよ band の対比は本物。
- **dfoff の n の含み**: r1/r2 は 20 秒間隔で一致、r3 は r2 終了 37 分後
  （`matrix_phase2.out` L66-68 と `r3_dfoff.out`）に別値。「同一条件の run-to-run」の証拠としては
  間隔の違う比較を混ぜている。判定（MOVES）は崩れない（conditions 同一を実測済み・
  guards も 8/8 で競合なし）が、**「n=2 では見えなかった」の説明は『時間スケール感応』の余地を残す**。
  sdev/spfa0 が 20 秒間隔で割れているので「非決定性が存在する」ことは別経路で確定済み。
  → 「STABLE は n に依存し MOVES は存在証明」という S3-05 §0 の非対称記述は正しいので維持のこと。

## F-07 「S-09 §6 の留保が解消」の正しい射程（Low・文言）

S-09 §6 の原文は「≤34k の決定論は本実行で検証していない／run-to-run 対照を伴わない一致として弱い」。
S3-04 は**対照を走らせた**（両腕 repeat・停止条件コード・exit 0）。よって
「対照がないので一致を証拠に使えない」という留保は解消でよい。
解消されないのは「≤34k は決定論的」という命題（F-06）。
推奨文言: **「≤34k の 6/6 一致は run-to-run 対照（両腕 2 回・別日 2 系列・計 3 バイナリ）を伴う
ようになった。決定論の証明ではない（逸脱未観測・上界 p≲0.4）が、方法論的なweakness は解消」**。

## F-08 世代間 sha 一致の解釈範囲（Low〜Medium）

自分で再抽出して確認した範囲: 6 ID × 4 run の content_sha256 が完全一致し、かつ packet-002 S-05 の
baseline・after 両方の accuracy sha と一致（`s05_baseline_same`/`s05_after_same` 全 True を
`requests.jsonl` から再計算して確認）。これは **#33697 が ≤34k の出力を変えていない**
という主張のいちばん強い根拠で、保持してよい。

ただし次の 3 つは書けない/直すべき:

1. **「3 日連続」は誤り**。accuracy の世代は S-05 が `date=2026-12-15T11:13:18Z`・
   S3-04 が `date=2026-12-16T02:27:45Z` の**2 暦日**。S-09 は session のみで accuracy を走らせていない。
   正しい記述は「2 暦日・3 バイナリ（bbase@714a139ec / after@9b26302a8 / after-p003@431b7ccf4）・6 run」。
2. **一致の射程は ≤34k の token 級だけ**（F-05）。≥62k の再現性については何も言わない。
3. 3 needle が同一 sha を共有することは一致の証拠力を 6 から 4 に落とす（S3-04 §3 の観察が正しい）。

## F-09 最頻 sha の「アトラクター」解釈は時期尚早（Medium・S3-05 の解釈行）

実測の計数はこれ: 11 サンプル（本世代 run 7 ＋ 参照 4 行）で 6 値、最大出現は `bbdc4739…` の
**5 回（本世代 4 回 ＋ 12-15 の S-05 after 参照 1 行）**。判定はこれを根拠にしていないので
無傷だが、「少数のアトラクターに収束する傾向」という読みはまだ支持されない:

- 支持サイズ（取り得る出力値の数）が未知のままでは**循環論証**になる。参考値として
  「一様で支持 6 値」を仮定すると `P(最大出現回数 ≥ 5 | n=11) ≈ 0.15`、8 値で 0.06、10 値で 0.03
  （2×10^5 のモンテカルロ）。つまり 5/11 は「小支持・一様」では珍しくない範囲で、
  支持が大きい仮説とは整合しにくい。**が、11 サンプルから支持は推定できない**
  （11 抽様で既観測 6 値は支持の下限でしかない）。したがって「アトラクター」も
  「アトラクターではない」も、まだどちらも書けない。
- 「S-05 after と同値だった」も選択効果。既知 4 値（521e/bbdc/126c/ca3e）に対して
  新しい 7 run が 4 回以上既知値を踏む確率は、支持 6〜8 値で **0.83〜0.50**。事件ではない。
- 同様に「本番形状 3 参照（521e/126c/ca3e）が本次元 7 run と 1 値も共有しない」 observation も
  **日の効果・バイナリ効果の証拠にはできない**。一様 S 値の下で P(7 抽様が 3 特定値を全て避ける) は
  S=6 で 0.008・S=8 で 0.037・S=10 で 0.08・S=12 で 0.13 — 支持が小さければ珍しいが、
  **支持未知のままでは評価不能**である。しかも bbdc が日（12-15→12-16）とバイナリ
  （after の値が bbase run に 4 回出現する）を横断する反例そのもので、day/binary/context が
  この系列では分離できない。未解決の問いとして扱い、証拠行にはしない。

**情報として価値がある言い換え**（result-003 に移すならこちら）:
「11 サンプルで値は 6 個・先頭 120 文字は全一致 → ≥62k の逸脱は**出力の破損ではなく、
候補が数本に絞られたあとの late な near-tie 反転**」。
これは機構の方向づけになる（F-05・F-12）し、判定ロジックにも触れない。
なお S3-05 が「腕をまたいだ同値は判定ロジックに不使用」と明記した扱い（§1 注記・§7-2）は正しい。

## F-10 ZES_ENABLE_SYSMAN: 比較には効かない、一般化には効く可能性がある（Low）

S3-03 §C の裁定（全 run 共通なので腕間・rep 間の結論に影響ゼロ）は正しい。
ただし「機構はフリーメモリ照会のサポートのみ」という根拠は**API の有無**の話で、
**照会値が決定に効く経路**は別にある: `sycl_get_mem_info()`/`ggml_backend_sycl_get_device_memory()`
（`ggml-sycl.cpp:6491-6516`・既定 API は Level Zero）を使い、`-sm none` の sdev 腕では
`llama_params_fit` が実際に走っている（F-03）。本番は `ZES_ENABLE_SYSMAN=1`（前提シートに記録済）で
**計測系列は全て off**。非決定性が割り当て圧に感応する性質なら、この差は本番の発散率に効き得る。
→ PROD-DIFF 情報行（S3-03 F-02）は正しい運用として維持したうえで、result-003 の注記を 1 句強める:
「本番は free-memory 照会が有効・計測系列は無効。割り当て圧の寄与は本系列では除外されていない」。

## F-11 簿記・文言の指摘（Low・S3-06/S3-08 向け）

1. 「assert/UR error lines 全 run 0」は**成功 7 run** が 0。
   `run/sdev_r1_loadfail_ctx131072/session0/server.log.gz` には
   `UR_RESULT_ERROR_OUT_OF_DEVICE_MEMORY` が 1 行あるが、これは R1 の証拠そのもの。
   ゲート照合は「成功 run 7/7 と loadfail 証拠 2 本」の形で。
2. n の基準が 3 つ混在している。S3-05 §1 L58「6 値 / 10 run」は r3 追加前の数値が残ったまま
   （r3 後は 11 サンプルで 6 値。10 = run 6 + 参照 4 だった）。同 §10 L220「n=7 run・6 値」は
   run 集合と全体集合を混ぜており、**run 7 本だけで見ると値は 3 個**（bbdc/998/84b）。
   正しい書き分けは「run 7（3 値）＋参照 4 行＝11 サンプル 6 値」。
   `sha_matrix.tsv` 自体は 11 行（run 7 ＋ 参照 4、うち 1 行は bbdc と同値）で整合している。
3. `run/phase2_verdict.txt` の dfoff=STABLE と報告 §0 の n=3 MOVES の並存は §10 で説明済み。
   result-003 の判定の最終形は**報告（r3 込み）**とし、契約成果物は参照扱いで書く。
4. dfoff r3 は orch 外の驱动（`s305_dfoff_r3.sh`）で、prep の fixture-check/verify_bins ゲートを
   通っていない（bin sha は手実測・guards OK・conditions 差は rep マーカーのみを自分で再確認、
   prompt_n=61961 も一致）。証跡の完全性だけなら r3 時点の fixture sha が 1 行足りない。
   再 run は不要（条件同一は条件ファイル側で示せている）が、S3-06 が「r3 の比較可能性の根拠は
   conditions diff と bin sha 実測」と明記しておくと追認が速い。

## F-12 未測定で残る層（情報・次の一手は §A）

- **checkpoint 経路**（`--ctx-checkpoints 4 --checkpoint-min-step 8192` は全 run の conditions に載る）は
  session0 では一度も走っていない（`S3-05/run/*/session0/server.log.gz` の checkpoint 行数 0。
  対して S-09 のフルセッションには `erasing old context checkpoint` がある）。
  本番の形状（増分 prefill＋セッション継続＋checkpoint 世代入替）は ≥62k 系列で未測定。
  step0 の発散が checkpoint に起因しないことは cache_n=0 とログで確認できるが、
  本番効能の再現という意味では空白。
- **MKL FA の内部**（`GGML_SYCL_FA_ONEDNN=0` の本番経路）は外部ライブラリで、この系列では
  非決定性の有無に結論できない。spfa0 が MOVES である以上、source はどこかに残る。
- **JIT のコールド/ウォーム**: 全 run は同一ホストの永続 JIT cache の上で走っている
  （`GGML_SYCL_DEVICE_ARCH` 未設定=JIT は owner 確認済みで確定）。冷状態での kernel 選択差は未測定。
  ただし bbase rep1（相対的に冷）と rep2 が全一致したことは、≤34k では効いていないことの弱い旁証。

---

## §A 代替案（採否は Row/オーナー/Jolly。私は実行しない・計画の再スコープはしない）

| 案 | 内容 | 利点 | 欠点 | 适した状況 |
|---|---|---|---|---|
| A. ≤34k のサンプル増 or logprob 級計器 | accuracy をもう 1 往復（各腕 +2）、または `ask.py` の logprobs を有効化して `logprob_sha256` を埋める | F-06 の上界 p が比較数で単調に下がる（6 比較→0.39、12→0.22、24→0.12）。sub-token drift が可視化され F-05 の計器非対称が消える | GPU 窓が要る（accuracy 1 本 ~9.5 分）。packet 作業2 の範囲内の追加 run | ≤34k 安定を昇格ゲートの柱にしたい場合 |
| B. 発散位置の記録 | 出力全文を保存し、rep 間の**最初の相違位置**を報告 | 追加計器なし。機構解像度が段違い（late flip の分布が見える） | 次回 run からの話。ログ容量 | ≥62k の機構を続けるなら最安 |
| C. after×2 を 62k（**別質問**） | 「after は非決定性を加えるか」は腕内比較なので 2 変数化しない。約 12 分 | F-04 の空白を埋める。bbase 固定裁定（参照比較）とは無関係 | packet 作業3 の範囲外＝承認が必要。GPU 窓 | after の ≥62k を G3-B で明示したい場合のみ |
| D. sparse FA の発火確認 | `GGML_SYCL_SPARSE_FA_DEBUG=1` で 1 run（~6 分）して gather の発火と count の run 間差を見る | F-01/F-09 の推定を事実化。spfa0 陰性の解釈が確定する | debug 出力の量。1 run では片側のみ | sparse FA を疑う価値があると Jolly が判断した場合 |

## §R ルーティング

- **S3-06（Test・並行）**: ゲート①は実行済みどおり PASS でよい（判定は自前再抽出で一致）。
  ただし照合文には F-05/F-07/F-08 の射程（≤34k 限定・実質 4 出力・token 級の計器）を添える。
  ゲート②（≥62k が腕ごとに判定できている）は充足。dfoff は契約成果物と報告の並存を §F-11-3 どおり扱う。
  ゲート③（実測条件）は独立に確認済み（env 7 変数・build_mode `JIT (owner-confirmed 2026-12-16)` 
  7/7・単一逸脱・PROD-DIFF 情報行・cache_n=0）。F-11 の 1・2・4 をチェック項目に足すこと。
- **S3-08（result-003・10 行判定）**: 上記 F-01/F-02/F-03/F-04/F-07/F-08/F-09 を反映すると、
  ≥62k の判定文は少なくとも次の 4 条件を含む:
  (i) 「3 候補はいずれも**必要条件ではない**（関与は除外していない）」、
  (ii) 「target 側の非決定と言えるのは dfoff のみ」、
  (iii) 「sdev は ctx 98304＋fit 有効。単一デバイスの本番形状は 24 GB で表現不能」、
  (iv) 「after の ≥62k は未測（n=1）」。
  ≤34k 側は「逸脱未観測（対照あり・n と計器の上限つき）」とし、「決定論」を主張しない。
- **G3-B（オーナー）に渡す事実**: ≥62k の非再現性は #33697 と無関係に存在し、108k では回答内の
  数値そのものが変わる（F-05-4）。昇格判断は「速くなった kernel が壊したか」ではなく
  「そもそも長文脈の応答が再現しない」という別の論点に触れる。

## §S3-06 追補（本 step の作業中に S3-06 が回収されたため、S3-08 向けに 3 点だけ追記）

作業中に `campaign-2026-12` へ **S3-06 がコミットされた**（`579e1b566`・
`S3-06/gate-verification.md` 1 ファイル＋EVIDENCE・追加のみで S3-04/S3-05 の既存証跡は非変更、
`git diff --name-status 519153ea4..579e1b566` で実測・EVIDENCE も 1/1 OK）。

1. **矛盾なし**: S3-06 が独立に再抽出した判定（≤34k 腕内 6/6・腕間 6/6／≥62k 3 腕
   dfoff n=3 MOVES・sdev MOVES・spfa0 MOVES・CANNOT-EVALUATE 0）は、本 step の自前再抽出と一致。
2. **S3-08 が S3-06 から引き継いではいけない語が 2 つある**（S3-06 自身はゲート判定を動かしていない）:
   `gate-verification.md:47` の「≤34k の安定は **3 日連続**・3 バイナリで再現」は F-08-1 のとおり
   **2 暦日**の誤り。同 `:107`・`:198` の「3 候補の切り分けは**全陰性**」は F-01 の射程
   （必要条件でない、まで）を添えないと「その層は関与していない」と読まれる。
3. **F-11-1 は S3-06 では既に正しく扱われていた**（同 `:163` は phase1 4 本＋phase2 7 本＝11 と
   成功 run 限定で、loadfail の UR 行を「全 run 0」に含めていない）。この扱いを result-003 も踏襲する。

## 制約順守

- GPU 新規 run なし・Arc 機への接続なし・既存 run の再実行要求なし・スクリプト改修要求なし（案として提示のみ）。
- 書き込みは本ファイルのある `campaign/packets/logs/packet-003/S3-07/` のみ。
  `.workflow_doc/90_next_actions.md`・`00_project_state.md`・`10_plan.md`・前提シート・
  既存証跡（S3-01〜S3-05・packet-002 一式・正本ハーネス）は非変更。
- 計画の再スコープはしない（§A は「やるなら」という助言で、受理条件の書き換え要求ではない）。

## 再抽出コマンド（本 findings の主な数値）

```bash
# 0) バンドル健全性（読み取りの前提）
(cd campaign/packets/logs/packet-003/S3-04 && sha256sum -c EVIDENCE_SHA256.txt) | grep -v ': OK$'
(cd campaign/packets/logs/packet-003/S3-05 && sha256sum -c EVIDENCE_SHA256.txt) | grep -v ': OK$'

# 1) F-08: 6 ID×4 run 完全一致 ＋ S-05 世代間一致（自前再計算）
python3 - <<'EOF'
import json
def load(p): return {json.loads(l)["id"]: json.loads(l)["content_sha256"]
                     for l in open(p) if l.strip()}
base="campaign/packets/logs/"
s05={a:load(base+"packet-002/S-05-run/run/%s/accuracy/requests.jsonl"%a) for a in ("baseline","after")}
m={}
for l in open(base+"packet-003/S3-04/sha_matrix.tsv").read().splitlines()[1:]:
    f=l.split("\t"); m[(f[0],f[1])]=f[2]
ids=sorted({k[0] for k in m})
for i in ids:
    v={m[(i,r)] for r in ("bb_rep1","bb_rep2","af_rep1","af_rep2")}
    print(i, len(v)==1, v=={s05["baseline"][i]}, v=={s05["after"][i]})
print("distinct outputs over 6 IDs:", len({m[(i,'bb_rep1')] for i in ids}))   # → 4
EOF

# 2) F-05/F-09: 先頭 120 文字が全一致（11 サンプル）／値の分布
python3 - <<'EOF'
import json
from collections import Counter
b="campaign/packets/logs/"
paths=[("packet-003/S3-05/run/%s/session0/requests.jsonl"%r, r)
       for r in ("dfoff_r1","dfoff_r2","dfoff_r3","sdev_r1","sdev_r2","spfa0_r1","spfa0_r2")]
paths += [("packet-002/S-05-run/run/baseline/session/requests.jsonl","S05-base"),
          ("packet-002/S-05-run/run/after/session/requests.jsonl","S05-after"),
          ("packet-002/S-09-control/run/ctrl1/session/requests.jsonl","ctrl1"),
          ("packet-002/S-09-control/run/ctrl2/session/requests.jsonl","ctrl2")]
heads=set(); vals=Counter(); vals7=Counter()
for p,r in paths:
    for l in open(b+p):
        d=json.loads(l)
        if d["id"]=="step0":
            heads.add(d["content_head"]); vals[d["content_sha256"][:12]]+=1
            if not r.startswith(("S05","ctrl")): vals7[d["content_sha256"][:12]]+=1
print("distinct 120-char heads over 11 samples:", len(heads))          # → 1
print("value counts (11 samples):", dict(vals))                        # → 5/2/1/1/1/1・6 値
print("value counts (7 runs):   ", dict(vals7))                        # → 4/2/1・3 値
# 参照値（1,536 vs 1,516 の事実）
for p in ("campaign/packets/logs/packet-002/S-05-run/run/baseline/session/requests.jsonl",
          "campaign/packets/logs/packet-002/S-09-control/run/ctrl1/session/requests.jsonl",
          "campaign/packets/logs/packet-002/S-09-control/run/ctrl2/session/requests.jsonl"):
    for l in open(p):
        d=json.loads(l)
        if d["id"]=="step3": print(p.split("/")[-4:-2], d["content_sha256"][:12], d["content_head"][-40:])
EOF

# 3) F-06 の算術（≤34k 上界／11 サンプルの一致確率／本世代 7 run の一致確率）
python3 -c "print(1-0.05**(1/6), (5*4+2*1)/(11*10), (4*3+2*1)/(7*6))"

# 4) F-01/F-04: ソース側の順序依存箇所
grep -n "fetch_add" ggml/src/ggml-sycl/fattn-sparse.cpp ggml/src/ggml-sycl/topk-radix.cpp | head
grep -c fetch_add ggml/src/ggml-sycl/top-k-mask.cpp ggml/src/ggml-sycl/lightning-indexer.cpp
grep -c "ggml_sycl_op_top_k\b" campaign/packets/logs/packet-002/S-05-run/run/*/fallback/op_histogram.txt

# 5) F-03: fit が走る腕/走らない腕
for d in campaign/packets/logs/packet-003/S3-05/run/{dfoff_r1,sdev_r1,spfa0_r1}/session0; do
  printf "%-60s " $d; zcat $d/server.log.gz | grep -cE "fitting without it"; done

# 6) F-11-1: loadfail 证据行
zcat campaign/packets/logs/packet-003/S3-05/run/sdev_r1_loadfail_ctx131072/session0/server.log.gz |
  grep -c "UR_RESULT_ERROR_OUT_OF_DEVICE_MEMORY"
```

Severity index: F-01 High（文言）・F-02 Medium・F-03 Medium・F-04 Medium・F-05 Medium・
F-06 Medium・F-07 Low・F-08 Low〜Medium・F-09 Medium・F-10 Low・F-11 Low・F-12 Info。
