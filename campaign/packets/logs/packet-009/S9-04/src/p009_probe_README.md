# p009_probe — packet-009 S9-04 temporary measurement instrumentation

作成: 2026-12-20 / TASK-S9-04 Implement。設計正本:
`campaign/packets/logs/packet-009/S9-03/analysis/probe_design.md`（+ 同 S9-04 の
追補セクション）, 制約: `.workflow_doc/20_challenge.md` §S9-03C（F-01/F-02/F-03, Q1-Q6）。

**計測専用。merge 対象外・削除はオーナーのみ**（packet-006/007/008 と同格の扱い）。
ブランチ `p009-probe` = `p008-fa-meas`@`d29ab46d5` から切断（系譜は lineage_canon の通り、
campaign tip への rebase 禁止・**計器系譜は不変**）。本番 bin 身元はオーナー裁定により
**13015@`2badfc287`**（`PREMISE-CORRECTION.md`。計器の切断元 13014 昇格系譜との D1
系統関係とは別軸で、本計器のビルド身元申告は常に自前 sha）。

## 何を足すか（純加算）

1. `ggml/src/ggml-sycl/p009_probe.hpp`（新規・header-only）
2. `ggml-sycl.cpp` へのフック 5 箇所（`[TAG_P009]` で全てマーキング）:
   include / `startup_check()` / census begin の `scan_graph` / census end の
   `note_boundary` + `flush_row` / dispatch loop 末尾 1 箇所の `skip_node`。
   **census の TSV 列は 1 つも変わらない**（p008 armed 64 列・OFF 53 列のまま、
   byte-prefix 同一性は構造的に成立）。p009 の追加入力は別ファイル（sub stream）のみ。

## env（すべて既定 OFF = 出力ゼロ・ディスパッチ不変）

| env | 意味 |
|---|---|
| `P009_CPY_SPLIT=<path>` | copy sub-label stream を `<path>` に出力（census 必須） |
| `P009_SKIP=1` | skip gate level 1 = P1 のみ（生存証拠あり・下記） |
| `P009_SKIP=2` | level 2 = P1+P2+P3（**生存未証明**・トライ予算管理・Q3） |

不正値 / census なしでの P009_* / `P007_ABLATE`・`P007_MEAS_MODE` の本ブランチ設定は
`startup_check()` が CONFIG ERROR banner + abort（rc=134、fail-CLOSED）。ファイル作成は
検証成功後のみ。

## join key（要求⑥の README 条項）

**sub stream の `P009_*` 行の seq 列 = census TSV の 1 列目 `seq`**。
1 つの seq の全 sub/skip/CHK 行は、その seq の census 行が census TSV に
fwrite+fflush される**直前**に sub stream へ fflush される（同一スレッド・同一
`end()` 内、census 側の close 順序 `fprintf → fflush → rows++` の直前フック）。
したがってオフライン突合は「sub stream を seq でソート → census 行に結合」で足り、
ファイル間のクロック対応付けは不要（epoch_ns も両側に載っているが join には使わない）。

行フォーマット（タブ区切り、`#` コメントが先頭 7 行）:

```
P009_SUB   seq dev op bucket bytes src_name    # op: C=CPY T=CONT G=GET_ROWS
P009_SKIP  seq dev op bucket bytes pattern     # pattern: 1=gdn-cpy 2=1row-cpy 3=cont-1row
P009_CHK   seq nsub_cpy n_cpy nsub_get n_get nsub_cont n_cont n_skip skip_unnamed spill
```

* `bucket ∈ {gdn_state, kvs, named, unnamed}`（src テンソル名の prefix 判定。命名元:
  `llama-memory-recurrent.cpp:116-146`, `llama-kv-cache.cpp:236-237/401`。
  設計メモの `set_rows` バケットはテンソル名がつけられないため **named/unnamed に吸収**、
  構造判別は skip 側パターンで明示（既知の設計差異として申告）。
* `P009_CHK` の対（nsub_*, n_*）が自己検証: **各行で `nsub_cpy == n_cpy`・
  `nsub_get == n_get`・`nsub_cont == n_cont`（census 列との一致）を機械チェック**、
  `spill=1` の行は sub 行欠落あり（4 MiB 上限、実測で到達する見込みはない）。
  unnamed 比率（`bucket == unnamed` の sub 行占比）は desk 監査（5% ガード、F-01 準拠で
  arm 無効化ではなく**宣言**扱い: W2 へ繰り越し）。

## skip gate（単一関数・単一 skip site）

`skip_node()` のみが true を返し、呼出箇所は dispatch loop 末尾（fusion matcher 群の
**後ろ**、`ggml_sycl_compute_forward` の直前）の 1 箇所。ゲート条件:

1. `P009_SKIP` level > 0、かつ
2. **B1 リクエスト境界**: census が `{LIGHTNING_INDEXER, TOP_K, TOP_K_MASK}` を含む行を
   1 行でもクローズ済み（F-03 解決。rows_opened>0 ゲートは load 時 warmup 行で開いて
   しまうため不採用 — 詳細はヘッダ comment と `S9-04/analysis/survival_analysis.md`）、かつ
3. パターン一致: **P1** = GDN キャッシュ名 (`cache_r_l*`/`cache_s*`/`cache_ple_r*`) の
   CPY（p006-patch 実生存 + 生産 gdn_cache fusion と同型 / **level 2 のみ**: **P2** =
   単一行 CPY、**P3** = 単一行 CONT）。
4. **絶対に skip しない**: GET_ROWS・SET_ROWS・CONCAT・最初のトークンの全ノード・
   上記以外の全 op。gdn_state の P1 超 skip 禁止（design §11 の要求）。

## テスト

* host: `p009_probe/build_test.sh`（scenario runner: off/buckets/sub/skip1/skip2/不正 env 6 種）
* device micro-smoke: `p009_probe/probe/s904_smoke.cpp`（モデルなし・サーバなしの 3 グラフ。
  graph B の TOP_K が B1 を arming → graph A 2 回目の skip 発火を sub stream で確認。
  実行時 JIT は既存キャッシュヒット想定、差分は phaseC が記録して開示）

MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY

## 訂正（S9-04C・2026-12-20・append-only。上記本文は消さない）

- **C6（行フォーマット節）**: 「`#` コメントが先頭 **7 行**」は誤りで**実 6 行**。desk パーサは
  行数で除外せず **`#` 先頭**で除外すること（これで両方に整合する）。
- **C5（skip gate 4）**: 「最初のトークンの全ノード skip せず」の厳密形は「**arming 行クローズ
  以前**の全ノード」。B1 アームはプロセス大域的（atomic 1 ラッチ）で、census 行は device 交互に
  出るため、arming 行（dev0 の prefill 形状行）クローズ**後**に他 device の同一リクエスト dispatch
  が走る余地がある。生存論証は値レベル（garbage 許容・OOB なし）なので安全性の閉性は保たれるが、
  「device 毎に最初のトークンまで保護」とは読まないこと。
