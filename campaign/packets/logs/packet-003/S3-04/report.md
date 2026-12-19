# S3-04 報告 — GPU 実測系列 第1相: ≤34k repeat-control（phase1 実行）

- 実施: 2026-12-16 02:27:43Z〜03:06:29Z（Arc 機 ryzen-5600）/ Implement（Row dispatch）
- 受理条件の正本: `10_plan.md` v2 §Task Breakdown S3-04 行（Requirements/Risks 拘束力あり）
  ＋ packet-003 作業2・停止条件
- 実行: Arc 機 `/mnt/nvme/XeLlama.cpp/.packet002/p003-run` で `bash orch_p003.sh phase1`
  （nohup、`matrix_phase1.out`）。**phase2 は走らせていない**（S3-05 は別 step）
- 証跡: 本ディレクトリ（commit は §9）。Arc 生ログは `.packet002/p003-run/`（`matrix_phase1.out`
  ・`run/{bb_rep1,bb_rep2,af_rep1,af_rep2}/accuracy/`）にそのまま保持済み・非削除

## 0. 結論

**phase1 完走・exit 0・`OVERALL=STABLE`。≤34k の run-to-run 安定は成立**（bbase 腕 6/6・
after 腕 6/6 がそれぞれ run 間完全一致）、**腕間も 6/6 AGREE**（`GATE-REVIEW` 行は出ていない）。
packet-003 停止条件（≤34k run-to-run 不安定）は発火せず。assert/UR エラー行は 4 本とも 0。
S-09 §6 の留保（≤34k の一致が control-less）は、本 step の腕内 repeat-control により**解消**。

| 判定 | 結果 | 根拠行（`phase1_verdict.txt`） |
|---|---|---|
| bbase 腕内（bb_rep1 vs bb_rep2） | **STABLE (6/6 identical)** | `bbase: within-arm run-to-run = STABLE (6/6 identical)` |
| after 腕内（af_rep1 vs af_rep2） | **STABLE (6/6 identical)** | `after: within-arm run-to-run = STABLE (6/6 identical)` |
| 腕間（bb_rep1 vs af_rep1・情報行） | **AGREE (6/6)** | `crossarm bbase_rep1 vs after_rep1: AGREE (information only: the stop condition is within-arm run-to-run, see header)` |
| 早期判定（bb_rep2 直後・bbase のみ） | **OVERALL=STABLE (exit 0)** | matrix_phase1.out 1回目 verdict ブロック |
| 最終判定（both） | **OVERALL=STABLE (exit 0: >=62k phase2 allowed)** | `phase1_verdict.txt` 末尾 |

## 1. 実行の同一性チェック（前提ドリフト点検 = なし）

run 起動前に orchestrator の `prep` が実測照合し、全一致（`matrix_phase1.out` に記録）:

- bin（`verify_bins`）: bbase `3047c467a399…ea04ed` / after `3321b51ee10c…3122f`
  == `S3-01/bin_identity.txt` 受け渡し値（R4 継続・ドリフトなし）
- harness(p003) sha `8b4d17d2…018a533c`（prep の自己テストが `H_SHA_EXPECT` と一致検証）
  == S3-02 受け渡し・S3-03 レビュー対象そのまま。`p003_verdict.py` も sha 不変（run 後再実測）
- fixture: 6 accuracy + session-step0 の再生成が **S-05 バンドル実ファイルと sha 全一致**
- Arc 側スクリプト 3 点の sha は起動前に workspace コミット版（orch `e23f595f…`）と一致確認済み
- guards（各 run 前・4 回とも OK）: `service=inactive pgrep=none fuser=empty
  L0_used=62.0 MB 台`（S-05/S-09 のアイドル基線と同値）。本番 service は終始 inactive、
  起動・停止・書込みなし。build_mode 実値（conditions ヘッダ 4 本共通）:
  `build_mode=JIT (owner-confirmed 2026-12-16)`

## 2. 所要時間の実測（見積 55–65 分 → 実測 38分45秒）

launch 02:27:43Z → `PHASE1 done` 03:06:29Z = **38分45秒**（S3-02 更新見積 55–65 分より ~30% 速い）。

| run | 開始→終了 (UTC) | 実走 | rc |
|---|---|---|---|
| bb_rep1 | 02:27:45→02:37:28 | 9m43s | 0 |
| bb_rep2 | 02:37:43→02:47:08 | 9m25s | 0 |
| af_rep1 | 02:47:23→02:56:41 | 9m18s | 0 |
| af_rep2 | 02:56:56→03:06:14 | 9m18s | 0 |

無音区間の実測上限は needle-early-long の wall **229.4s（~4 分）**で、見積（~4 分）どおり。
accuracy 1 本 ~9.3–9.7 分は S-05 実測 14m16s/12m10s より速く、これが phase1 短縮の主因
（前世代見積は S-05 の遅い側の分布ベース。機械・窓の異常ではなく全 run rc=0・sha 完走）。

## 3. 腕内 run-to-run 安定 / 腕間一致（sha 一覧）

全 6 ID × 4 run の content_sha256 完全値は `sha_matrix.tsv`（24 行・再抽出コマンド §8）。
要求された sha 一覧（要約、完全 64 桁は tsv）:

| id | bb_rep1 / bb_rep2 | af_rep1 / af_rep2 | 腕内 | 腕間 |
|---|---|---|---|---|
| greedy-a | `c1a52bcedcb2…c038117fd` | 同左 | 一致 | AGREE |
| greedy-b | `397f53c79c5c…70ce8940a0` | 同左 | 一致 | AGREE |
| greedy-c | `8b2ffda911cc…c987348b31` | 同左 | 一致 | AGREE |
| needle-early-short | `473020b79dea…4a8c412bab` | 同左 | 一致 | AGREE |
| needle-late-long | `473020b79dea…4a8c412bab` | 同左 | 一致 | AGREE |
| needle-early-long | `473020b79dea…4a8c412bab` | 同左 | 一致 | AGREE |

- 腕内: 4 run すべてで**全 ID の content_sha256 が完全一致**（省略形ではなく同一値。
  `s05_baseline_same`/`s05_after_same` 列も全 True）
- 腕間: `crossarm … AGREE`。**`GATE-REVIEW` 行は出ていない**（F-05 の Row エスカレ事項なし）。
  よって S3-05 起動判断への留保は本 step 由来ではゼロ（判断は Row の持ち分）
- 観察（判定は汚さない。S3-06/S3-07 向け事実）: 3 つの needle ID は完了が 10 token と短く、
  同一 sha を共有する（プロンプト間ではなく run 間・腕間の比較なので判定妥当性は不変だが、
  needle の sha による識別力は低い）。n=2 の弱さ（D4）は verdict 文言どおり残る。
  ただし**世代間一致という追加の強い旁証**がある: 全 6 ID の sha が packet-002 S-05 の
  baseline（bbase@`714a139ec`）・after（@`9b26302a8`）accuracy 実測と完全一致
  （`sha_matrix.tsv` の s05_* 列。3 日連続・3 バイナリ・4+2 run で同一出力）

## 4. conditions ヘッダ必須項目（全 run 分を本証跡に同梱）

`run/<arm>/accuracy/conditions.txt`（4 本）に model/drafter/bin+bin_sha/**build_mode**/
KV `-ctk q8_0 -ctv q4_0`/split `-sm tensor -ts 6,4`/`-b 4096 -ub 2048 -c 262144`/
`-np 1 --ctx-checkpoints 4`/dflash 行/env 7 変数（`GGML_SYCL_SPARSE_FA=1` …本番形状）。
acceptance/mean len は `run/<arm>/accuracy/acceptance_lines_raw.txt` に raw（各 6 行、
例: `draft acceptance = 0.76471 (39 accepted / 51 generated), mean len = 3.29`）、
server.log 生は `server.log.gz`。assert/UR は summary.txt 末尾 `assert/UR error lines: 0`。

## 5. F-02 対応（実施）と F-01

- **F-02 実施**: S3-03 §C/§F の裁定どおりスクリプト機構（argv/env）は触らず、
  orchestrator に ARM_NOTES 追記変数 `ARM_NOTES_PRODINFO` を追加し、全 run の conditions
  `notes=` に情報行 1 行を載せた（差分は `f02-orchestrator.diff`・3 hunk・notes と変数定義のみ。
  orch sha `e23f595f…`→`47060aee…`、Arc 旧版は `.packet002/p003-run/orch_p003.sh.s302-review` に保存。
  harness/verdict は**非変更**、prep の sha 検証 PASS で機構同一性は担保）。
  実載行（4 本共通・conditions 実測）:
  `PROD-DIFF(info): prod has ZES_ENABLE_SYSMAN=1 (free-mem query only, docs/backend/SYCL.md:841); runs keep v3.1/S-05/S-09 baseline shape by design (S3-03 F-02)`
  → S3-06 ゲート③はこの留保行の存在ごと照合すること（S3-03 §F-3 の指示どおり）。
- **F-01（低）は見送り**: 未修正。根拠 — 本 step は phase1 のみ・計画フロー（nohup 単直列）で
  通り、早期 STABLE が phase2 ゲートを誤通しする経路（af クラッシュ後の手動 phase2）は
  発生していない。phase1 は実際に 4 本完走後の `both` 判定で OVERALL=STABLE。
  S3-05 起動時に Row が直す判断を止めない（S3-03 のまま）。

## 6. 追加証跡（任意・F-03）

run 窓とは別にホストでモデル GGUF の sha を取得（`model_shas.txt`）:
model `7f2b57d244fe…d30dce5` / drafter `ad3c5c992f02…0e4c9aad`。
「同一源」の保証がモデルまで届く（run 機構は非接触）。スクリプト post-run sha も
`script_shas_postrun.txt`（harness/verdict 不変を確認）。

## 7. 逸脱・決定（Design Arbitration）

1. **orchestrator への F-02 追加**（§5。レビュー後の差分は notes/変数定義のみと diff で証明。
   受理条件「第2の逸脱の混入なし」に対する実質変化はゼロ — conditions の notes は
   記録であり起動パラメータではない）。
2. **verdict のオフライン再実行 1 回**（`phase1_verdict_rerun.txt`）: orchestrator の exit code
   そのものは nohup で捕捉できないため、判定スクリプト（決定論的リーダー・GPU 非接触）を
   再実行して rc=0 を実測。`cmp` で verdict ファイルと同一であることを確認済み。
   最終判定ブロックが `OVERALL=STABLE (exit 0)` であることは orchestrator が `PHASE1 done`
   行まで到達したことと整合。
3. **acceptance_lines_raw.txt / sha_matrix.tsv / model_shas.txt の生成**: いずれもバンドル用の
   読み取り派生物（run 機構・前世代証跡・正本への書込みなし）。
4. 認証: Arc 機パスワードはオーナーが本セッション内で提供（S3-01/S3-02 と同運用）。
   `sshpass -e` + ControlMaster のみで使用し、**認証情報は証跡・リポジトリ・ログに未記録**
   （一時ファイルは作業後に削除・master socket は close 済み）。

## 8. 再抽出コマンド

```bash
# 腕内・腕間・世代間の sha 判定（workspace、本目录）
column -t -s$'\t' sha_matrix.tsv | head    # 24 行。content_sha256 は完全 64 桁
# S-05 との世代間一致（s05_* 列の由来）
python3 - <<'EOF'
import json
def load(p): return {json.loads(l)["id"]: json.loads(l)["content_sha256"]
                     for l in open(p) if l.strip()}
for arm in ("baseline","after"):
    d=load("../../packet-002/S-05-run/run/%s/accuracy/requests.jsonl"%arm)
    print(arm, {k:v[:12] for k,v in d.items()})
EOF
# verdict 再現（Arc 機・オフライン。GPU 非接触。exit 0 と OVERALL=STABLE が戻る）
cd /mnt/nvme/XeLlama.cpp/.packet002/p003-run && python3 p003_verdict.py run phase1 both; echo rc=$?
# 全 run の conditions / summary / acceptance raw（本目录）
grep -H "^build_mode" run/*/accuracy/conditions.txt | cut -c1-140
grep -H "assert/UR" run/*/accuracy/summary.txt
# 証跡整合
cd campaign/packets/logs/packet-003/S3-04 && sha256sum -c EVIDENCE_SHA256.txt
```

## 9. 証跡一覧と所在

- 本目录: `report.md`／`matrix_phase1.out`（orchestrator 全ログ）／`phase1_verdict.txt`（最終判定）／
  `phase1_verdict_rerun.txt`（rc=0 実測）／`sha_matrix.tsv`／`f02-orchestrator.diff`／
  `model_shas.txt`／`script_shas_postrun.txt`／`run/{bb_rep1,bb_rep2,af_rep1,af_rep2}/accuracy/`
  × {conditions.txt, requests.jsonl, summary.txt, acceptance_lines_raw.txt, server.log.gz}／
  `EVIDENCE_SHA256.txt`
- Arc 機の現場（保持・非削除）: `.packet002/p003-run/`（生 server.log・run ディレクトリ・
  `orch_p003.sh.s302-review`／`/tmp/s304_stage`・`/tmp/p003_s304_bundle.tgz` は収集用写し）

## 10. S3-05 / S3-06 / S3-08 への申し送り

- S3-05（phase2）: `run/phase1_verdict.txt` の `OVERALL=STABLE` は gate を満たす（grep 済み）。
  起動可否の判断は Row。**phase1 の sha 安定は「≤34k・n=2・本番形状」の範囲の話**で、
  ≥62k の判定は phase2 の腕ごとに別途（D4 の弱さの文言は verdict に既出）。
  見積 60–80 分・無音 6–10 分（R6）は不変。sdev の DEV_TARGET=SYCL0（B60 24 GB）確認済み。
- S3-06: ゲート①の根拠は §0 の表＋`phase1_verdict.txt`。ゲート③は conditions 4 本＋
  F-02 留保行（§5）＋モデル sha（§6）で照合を。数値の再抽出は §8 のコマンドで再現する。
- S3-08: ≤34k 留保（S-09 §6）の解消結果は「両腕 run-to-run STABLE・腕間 AGREE・
  さらに世代間（S-05 比）一致」。判定文には n=2 の弱さの明記と、needle sha の識別力に
  関する §3 の観察を注記として織り込むこと。
