# XeLlama キャンペーン前提シート v1（案）

- 版: v1 / 2026-12-15
- 管理: owner + Jolly。エージェント群は読み取り専用。
- このシートが唯一の前提正本。旧 `.workflow_doc` は正本ではない。
- 前提が変わったら版を上げ、変更点を1行で記録する。
  - 2026-12-16 オーナー裁定による v1 記録補完（版上げなし）: §現在の本番前提へ
    4 行反映（JIT 確定 / `ZES_ENABLE_SYSMAN=1` / ctx 262144 の注記 / `-mg 0`。
    出典 packet-003 作業1・`logs/packet-003/S3-09/reflection-input.md` v2）
  - 2026-12-18 v1 記録補完（版上げなし）: `indexer_k` の型と reserve
    ctx-slice 項を反映（出典 packet-004 result-004 / packet-005 result-005）
  エージェントは前提の陳腐化に気づいたら、作業を止めずに
  「前提ドリフト疑い」として証拠付きで報告する（勝手に書き換えない）。

## 目的

XeLlama.cpp（llama.cpp SYCL fork、Intel Arc 混成）の改善。
評価は単体 pp/tg だけでなく、persistent long-context session の
総推論時間（初期 prefill + 増分 prefill + decode + 文脈維持）でも見る。
外部ツール待ちは分離して報告する。速さと正確性は分けて判定し、
一括りの「性能」で語らない。

## 現在の本番前提

- ハード: Arc Pro B60 24 GB（PCIe 4.0 x8）+ Arc A770 16 GB（x4）、
  合計40 GB。ホスト RAM 30 GiB。A770 は xe ドライバ強制
  （既定の i915 ではない）。oneAPI 2026.2。
  公称値では A770 が上でも、実務では対応パスと実質効率で
  A770 が律速になることが多い。
- モデル: Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf（16.67 GB、XL ではない）。
  64層 = GDN 48 + full-attention 16（QSA indexer 付き）。
- 本番構成（b12887 系 main）:
  - `-ctk q8_0 -ctv q4_0`（KV 名目 26.0 KiB/token）、MTP off。
    QSA の `indexer_k` は `-ctk` に追従し、本番では q8_0。
    このため #31313 の lightning indexer XMX は本番形状で発火しない
    （packet-005 実測・NO-GO。TYPES 指定にも判別力なし）
  - `-sm tensor -ts 6,4`、`-b 4096 -ub 2048`、`-np 1`、ctx 262144
    （`-c` 指定なし・モデル既定。`n_ctx: 262144` 確認済み・
    owner 確認 2026-12-16・出典 packet-003 作業1）
  - `--ctx-checkpoints 4 --checkpoint-min-step 8192`
  - DFlash ownhead drafter、`--spec-type draft-dflash`、
    `--spec-draft-n-max 3`、`--spec-draft-n-ubatch 256`、drafter は SYCL0
  - `-mg 0`（owner 確認 2026-12-16・出典 packet-003 作業1）
  - env: `GGML_SYCL_SPARSE_FA=1`、`GGML_SYCL_FA_DPAS_SG8=1`、
    `GGML_SYCL_SPARSE_FA_PREFILL=32`、`GGML_SYCL_FA_ONEDNN=0`（MKL FA 経路）、
    `GGML_SYCL_DPAS_GEMM=0`（既定は1なので明示が必須）、
    `LLAMA_SERVER_SLOTS_DEBUG=1`、`LLAMA_DFLASH_DEV=0`。
    いずれも 2026-12-15 に本番 environ で確認済み。
    本番 llama-server の env に `ZES_ENABLE_SYSMAN=1` を含む
    （owner 確認 2026-12-16・出典 packet-003 作業1）。
    本番 llama-server に `GGML_SYCL_DEVICE_ARCH` の指定なし = JIT 確定
    （owner 確認 2026-12-16・出典 packet-003 作業1）
- 作業土台は `solid-backends`: 非SYCL backend、未使用モデル・op・
  量子化型を削除済み（Group 1–4A、実機検証済み）。4A で停止が決定済み。
  4B 以降は再提案しない。本番は当面 main（b12887 系）のまま残し、
  キャンペーンの作業・実測は solid-backends 上で行う。
  solid-backends の本番昇格は、forward-sync 試行が正確性ゲート
  （needle 異常域、DFlash 本番形状、長文セッション、VRAM）を
  通った後に owner が決める。main との二重保守はしない。
- ブランチ構成: `solid-backends` は検証済み土台として凍結し、
  直接コミットしない。キャンペーン開始時にその先端から
  統合ブランチ（例 `campaign-2026-12`）を切り、作業はそこへ集約する。
  各アームはタスクパケット単位で統合ブランチから分岐し、
  ゲート通過後に統合ブランチへ戻す。削除作業のやり直し（再削除）はしない。
  upstream 取り込みで削除済み領域と競合したら、原則として
  削除側を勝たせる（前提変化を名指しできる場合のみ復活）。

## 既知事実（再発見しない）

- KV 本体を超える約 +17 KiB/token（llama.cpp 側の確保）。
  2026-12-15 判別（単体 B60、q8_0/q4_0）: 傾き ub2048 42.6 /
  ub1024 39.7 / ub512 37.4 KiB/token。名目26.0超え16.6の内訳は
  graph reserve 約6.5（-ub に比例）+ indexer KV 約4.25 +
  reserve 内 ctx-slice（QSA sel/pool、`build_qsa_sel`）である。
  packet-004 の campaign rig 実測では ctx-slice は
  [4.19, 4.88] KiB/token。単体 B60 側の 5.70–5.90 はその上端の外で、
  数値包含は主張しない。B60 固有差と残余約463 MiB は先送り
  （棄却ではない）。meta-buffer size INFO は和ではなく max-slice。
  -ub 512 化は262kで約1.7 GiB 節約（推定）、prefill 速度との交換。
- needle 異常: needle が先頭8,192トークン内 かつ 総量約28,672超で落ちる。
  機序未確定（indexer / GDN chunk 境界が候補）。正確性ゲートには
  この異常域を必ず含める。
  なお 2026-12-15 の solid smoke（chat 経由、thinking 無効、
  cache_prompt=false、反復 filler、総量33,989）では異常域アームも
  PASS し、再現しなかった。条件が違うため異常の解消とは扱わない。
- solid 土台 smoke 通過（2026-12-15、`solid-backends @ 8e1fa9938`）:
  本番形状 server 起動、DFlash acceptance 0.67〜0.89、
  needle 3アーム PASS、assert / UR エラー0。
  スクリプト: `run-solid-smoke-v2.sh`。
- DFlash は本番採用済み。decode の実測は投機的実行込みが前提で、
  acceptance と mean len の変動を併記しない tok/s 比較は無効。
- 配置 `-ts 6,4` は実測で裏付けあり（旧前提でも 7/3 比 +2.16%）。
  配置 sweep の蒸し返しはしない。
- FA は MKL 経路が本番。oneDNN FA は深い文脈の prefill で遅い実測あり。

## 現在の候補（順位付き）

1. **grouped GEMM 分割（#34190、b13257）**: MoE 経路が主対象で、
   dense 27B 本番への直接の効きは限定的。配置変更を検討する場合に
   価値が上がる。A770 8-wide grouped GEMM を消さない形が前提。
   fused TOP_K_MASK（#33697）は packet-002 で取り込み済み。
   lightning indexer XMX（#31313）は packet-005 で現行本番前提
   NO-GO（下記）。
2. **decode 床の再導出**: 旧候補3は継承しない。現行構成
   （QSA + DFlash verify）で分解を測り直してから候補化する。
3. 後段: inferzero 方式 W8 展開の XeLlama への輸入
   （decode のバイト増で tg が落ちないこと、262k 常駐が門）。
   session replay は packet-004 で再実行可能な物差しとして定常化済み
   （≥62k 出力回帰の検出には使えない）。

## 閉じたもの・非目標

- 旧キャンペーン（XeLlama 以前起動、UD-Q4_K_XL / q5_1 / QSA なし前提）は
  終了。再計画しない。
- packet-005 XMX 取り込みは現行本番前提で NO-GO（2026-12-18）。
  再開は前提変更を名指しした別 packet＋owner 承認のみ:
  (a) indexer key/cache の f16 デカップリング、
  (b) q8_0→f16 cast 腕、(c) q8_0 XMX サポート実装。
- 専用ランタイム（G-A）は NO-GO 確定。資産利用のみ可。
- GDN-1 / DECFA-1 は NO-GO（下記サルベージ扱い参照）。
- 広いパラメータ sweep は、ボトルネックの証拠なしにしない。
- 代替エンジン（xe-serve / TensorFold 等）の評価はこのキャンペーン外。

## 旧キャンペーン・サルベージの扱い

- 所在: `archive/old-campaign-salvage/`（読み取り専用、凍結履歴）。
  zip sha256 `d955bf53c572318c40508374aae5f0e1e9b158924ed8f7187b7e55081276fb78`。
  入口は `SALVAGE.md`。エージェント群の既定の読書範囲には入れない。
  必要なタスクでのみ引く。編集・追記はしない。
  新しい結果は新キャンペーン側のログに書く。
- 用途は3つに限定する。
  1. NO-GO 再開判定
  2. 資産再利用判定
  3. 計器（crl3_verify / sampler / drift / cfgcheck）の再利用
     （window 統治と予算枠は継承しない。計器 overhead のみ再確認）
- NO-GO 再開条件: 提案者は「どの前提が変わったか」を名指しする
  （例: QSA で attention 形状が変わった、KV 型が変わった、
  DFlash verify で Q 列数が変わった、upstream に chunked GDN が入った）。
  前提変化を言えない再提案は受け付けない。言える場合は
  最小の判別実験から再開してよい。
- 資産再利用: Class A は現行 pin で oracle 再検証すれば可。
  Class B は設計参照のみ。Class C は新しい機序なしに再提案禁止。
  Class D はそのまま移植禁止、>512 行 screen 必須。
- 引用規則: サルベージの数値を引くときは旧前提
  （XL / q5_1 / QSA なし / DFlash なし / pin ab789a246）を併記する。
  現行本番の baseline・比較対象には使わない。
  `SALVAGE.md` の引用禁止リストは例外なく使わない。
- 資産コード本体は 2026-12-05 保全分が正
  （サルベージ内は同一性 manifest のみ）。

## 進め方（軽量統治）

- 役割: Plan は分解のみ。Implement が並行アーム実行。
  CodeReview / Test / Challenge がゲート確認
  （Challenge は候補の反証が役目。計画全体の再スコープは禁止、
  異議は証拠付きで返す）。Bird'sEye は前提ドリフト監視。
  Row は運搬と通知のみ、判断しない。
  組み込み Explore は読み取り専用のコード探索に使ってよい
  （競合箇所の洗い出し等）。判定は委ねない。
  組み込み General はデフォルトのまま（owner 判断 2026-12-15）。
  Jolly は前提管理・候補順位・結果解釈。owner は
  本番停止、merge、前提変更の決定のみ。
- 非競合の作業は並行 relay。確認待ちで止まらない
  （「要確認でも進められるところは進める」）。
  GPU 実測は本番と競合するため直列に並べ、停止窓にまとめる。
  本番停止と merge は owner 判断。
  エージェント群の実行ホストは Arc 機と別。実機確認は
  Arc 機（192.168.0.31）へ ssh して行う。
- 硬いゲートは3つだけ。
  1. 前提シートの版が合っている
  2. 正確性（needle 異常域を含む。候補により greedy / PPL）
  3. 実測条件の明記（モデル、KV、-ts、-ub、env、DFlash 条件、
     acceptance / mean len）
- 成果物は「差分＋実測ログ＋10行の判定」だけ。
  計画書・決定ブリーフ等の追加成果物は作らない。
- NO-GO は10行で記録する（条件、数値、機序、前提タグ）。
  前提が変わったときだけ再開可。
- 実機 run の引き渡しには、段階ごとの予想所要時間と
  最長無音区間を明記する（遅いのか固まったのか判別するため）。
- サイズ・容量の数値は推定と明記し、算術を示す。段階的に上げる。

## タスクパケット（最小形）

```
目的:
前提シート版: v1
salvage check: なし / NO-GO再開（前提変化: ）/ 資産再利用（Class ）
範囲（触ってよい場所）:
採用ゲート:
停止条件:
成果物: 差分＋実測ログ＋10行判定
予想所要時間 / 最長無音:
```

## owner 判断待ち（前提に焼き込まない）

- `solid-backends` の本番昇格（forward-sync 試行のゲート通過後に判断）
- General subagent はデフォルトのまま（owner 判断 2026-12-15。
  無効化もモデル固定もしない）
- API 再編成（GPU 割り当て）は未決定。本キャンペーンの前提にしない
