# S9-02 — アセット棚卸しと QMAX=4 base 系譜 canon 設計（desk・2026-12-20）

- dispatch: #90・Implement（Row dispatch）・**GPU 窓なし・Arc SSH なし・本番非接触**（restart はオーナー裁定待ち）
- 正典: `10_plan.md` §S9-02＋D2・`packet-009-post-qmax-floor.md`（commit `ddd2bb2bd`）条項 2
- 前提事実（S9-01）: 本番 llama-server は **inactive**（05:55:49 UTC・意図的 stop 签名）。**QMAX=4 稼働の直接証跡は等級 0**。本 step は「観測不能な稼働実値」を発明せず、**宣言系譜**（PROMOTION-RECORD §3/§5）とのタプル設計で閉じた。canon の**発動**（実 sha 取得）は W1 窓の仕事。

## 中身

| ファイル | 内容 |
|---|---|
| `analysis/reuse_manifest.md` | アセット棚卸し（branch sha・bin 身元・Arc パス・回収場所を**実測で**）。§4 に**逸脱発見**（`P007_ABLATE` 層が p008-fa-meas 系統に存在せず→S9-04 で載せ替え必須） |
| `analysis/lineage_canon.md` | canon タプル定義・S7 系譜↔QMAX=4 対応表・W1 鎖締め手順・不一致時停止条件・run 表（W1〜W5・env 全文字）・窓見積り更新・オーナー裁定依存点一覧 |
| `raw/git_inventory.txt` | 全 git 実測コマンドと出力（読み取りのみ・ref 書き込みゼロ実測。sha256 `a4302b39f964c17ad0dd640e9f73c4299e8e5583d6a616c9d1b8bbd8379b17c0`） |
| `raw/s902_git_inventory.sh` | 上記生コマンド（再実行可能・read-only） |

## 主要結論（3 行）

1. p007/p008 計器分岐 5 点＋昇格ビルドは**すべて実在・身元一致**（rev-parse 実測 2026-12-20。`p008-fa` のみ昇格 merge 済で campaign tip の ggml/ と tree-identical を再実測。他 4 分岐 NOT-merged 維持）。
2. greedy sha 系譜 3 値は requests.jsonl 生再計数で **short 10 腕／40k 11 腕／108k 10 腕**が一致（うち QMAX=4 ゲート発火腕を含む）。canon は新規 sha を発明せず**同値継承宣言＋W1/W3 窓頭鎖締め**で設計完了。
3. 逸脱 1 件（plan §S9-09 の前提と実測の不一致）を S9-04 への引継ぎとして固定。**push なし・本番/Arc 非接触・教訓運搬表は plan 受理条件④どおり**。
