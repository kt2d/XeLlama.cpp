# S5-10 — GPU 実測窓 A: accuracy both-arms 4 腕 + baseline replay（実施レポート）

- 実施: 2026-12-17（UTC）窓 A 連続シケンス: phase0 ~14:36 / A1 ~14:40–14:57 / A2 15:0x / A3 15:1x / A4 15:2x–15:35 / INFO3 probe ~15:46 / A5 replay2 15:48:44–16:13:36Z
- 対象: A1=p005base（baseline 12976@d957b22e2）/ A2=p005s1 / A3=p005s2 / A4=p005s3（after tip）/ A5=p005base による p004 replay2 再測
- 方法: accuracy = run-p005-accuracy.sh（packet-002 正本 run-topk-mask-v3.sh sha `84104ed0…` の VERB delta 版、下記⑦）/ replay = `orch_p004_replay.sh replay2`（_ENTRY 厳守、sha `0b5fc4d7…`）
- 前提: design-memo ⑦ 腕表 / 窓 B 凍結ゲート / D2（同窓再測）/ D5（出力一致はゲートではないが、accuracy 腕間一致は本窓のゲート）

## 結果の要旨

0. **F-01 実測確定: indexer_k = q8_0**（A1 フリー収得 `-lv 4` ログ、下記③）。本番構成 `-ctk q8_0` のまま 4 腕すべてで indexer KV cache（K-only, V=0.00 MiB）が `K (q8_0)`。→ **窓 B（S5-11 TYPES はしご）は XMX 判別力ゼロが実測で裏取りされ、凍結維持**（Owner 判断待ち。本 Agent は判断しない）。dispatch 指示どおり A1 で停止せず窓 A を続行。
1. accuracy 腕間一致 **A1↔A2 / A1↔A3 / A1↔A4 すべて PASS**（greedy 3 ids の content_sha256 完全一致 + needle 3 本 needle_code_found 一致。anomaly 帯 needle-early-long も一致）。divergence ゼロのため停止条件非発動。
2. A4（stage3, indexer env デフォルト）で CR-07-03 の正例証跡取得: **INFO 3 行 = `GGML_SYCL_LIGHTNING_INDEXER: 0` / `..._XMX_TYPES: 7` / `..._XMX_SHAPES: 255`**（server.log 経路は構造上 ggml-init INFO を落とすため probe 法。下記⑤）。
3. A5 replay2 完走: **TOTAL_SESSION = 720.560 s（replay_r1）/ 718.803 s（replay_r2）**、gate3 参考値 -0.24%（informational）。同一窓内生データであり D2 要求は充足。旧世代参考値 719.493/718.087 s と +0.1〜0.15% で整合。
4. guards（service inactive / pgrep 0 / fuser 空 / L0 ≤1 GiB）を phase0・各腕前後・probe 前後・replay 前後で全 GREEN 確認。bin identity（llama-server + libllama.so sha256）は全腕起動前に再照合 MATCH。

## ① guards 実測（窓全体）

- phase0（`arc_raw/S510_phase0.out`）: `svc=inactive / pgrep -xc=0 / fuser 空 / L0 used=62,021,632 B`（≤1 GiB）。
- 各腕トランスクリプト（`arc_raw/S510_A{1..4}.out`）に START 前・END 後双方の guards 行（used 62.01–62.03 MB 帯で安定 = リークなし）。
- A5 は orch 内蔵 guards（`S510_replay2.out` に `guards[replay_r1|r2] OK` 2 回 + 起動前追加確認）。

## ② bin identity（起動前再照合、全 MATCH）

| 腕 | bin | build@commit | llama-server sha256（前 8） | libllama.so sha256（前 8） |
|---|---|---|---|---|
| A1/A5 | p005base | 12976@d957b22e2 | 0971fd38 | 2e06be6a |
| A2 | p005s1 | 12978@d54627ec7 | 98e6b9f4 | 398088a0 |
| A3 | p005s2 | 12979@e2a328591 | 27670ff0 | 7d2b269f |
| A4 | p005s3 | 12980@341a3e925 | 218cd5b2 | 520106fb |

- A4 の libggml-sycl.so `910a4317…276e` も probe 前に再照合（`arc_raw/S510_info3.out`）。
- 共有ツリー HEAD `431b7ccf4` 不変・nest p005-xmx tip `341a3e925` 不変を phase0 で確認（read-only 遵守）。

## ③ A1 フリー収得 — indexer_k 型（F-01）

`arc_raw/S510_A1_free_capture.out`（A1 は `-lv 4` 起動、`verbosity = 4` 確認済み）:

```
221: creating indexer KV cache, size = 262144 cells
223: llama_kv_cache: size = 1088.00 MiB (262144 cells, 16 layers, 1/1 seqs), K (q8_0): 1088.00 MiB, V (q4_0): 0.00 MiB
```

- V=0.00 の K-only 16 層キャッシュが indexer cache（attn 本体は 215 行目の 6656 MiB, K q8_0/V q4_0）。
- 同一パターンが A2/A3/A4 でも一致（`arc_raw/arms/*/server.log.gz` 215/221/223 行帯）。
- 解釈: `indexer_k` ノード（kpool_access ビュー → gather）の元テンソル型 = indexer KV cache の K 型 = **q8_0**。F-01 の静的期待（q8_0 なら TYPES はしごに XMX 判別力なし）が実測でも成立。

## ④ accuracy both-arms 結果

正本比較出力: `arc_raw/S510_compare_A1_A{2,3,4}.out`（判定 = per-id `content_sha256` + needle_code_found、`[AGREE]` 全 7 ids × 3 ペア、非一致 0）。

| id | content_sha256（前 12、A1〜A4 全一致） | needle_code_found |
|---|---|---|
| greedy-a | c1a52bcedcb2 | — |
| greedy-b | 397f53c79c5c | — |
| greedy-c | 8b2ffda911cc | — |
| needle-early-short | 473020b79dea | True（全腕） |
| needle-early-long（anomaly 帯） | 473020b79dea | True（全腕） |
| needle-late-long | 473020b79dea | True（全腕） |

- anomaly 帯（needle-early-long）は「must PASS」でなく**腕間一致**で判定（design-memo ⑥/⑦）。A1 と同一 sha・code 検出で一致。
- 各腕 rc=0、assert/UR error 0 行、server 正常停止、guards 前後 GREEN。
- 参考（非ゲート）: greedy-a の wall が A1=8.1 s / A2–A4≈137 s と大きく振れた（初回 JIT/グラフビルド温存順の効果と推定）。content sha ゲートのため判定無影響。

## ⑤ A4 CR-07-03: backend-init INFO 3 行（opt-in default OFF の挙動証跡）

- 事実: **llama-server のログ経路は ggml-init の INFO ブロック（"Build with Macros" 以下）を出力しない**（本窓 4 腕 + `-lv 5` + `--log-debug` + `--list-devices` 変種で観測 0 行。ログパイプライン構造化前 ggml 初期化の実行順）。
- 代替証跡（`scripts/s510_info3.sh` → `arc_raw/S510_info3.out`）: p005s3 自身の libggml を rpath リンクし、公開デバイス列挙（バックエンドレジストリ初期化 → p005s3 libggml-sycl dlopen → `ggml_check_sycl()` の INFO ブロックそのもの、ggml 既定 stderr）を起動。モデルなし・アロケーションなし・カーネルなし（`llama-server --list-devices` と同格の読み取り操作）。guards 先行 + p005s3 lib sha 再照合済み。本番 env8 下、LIGHTNING 系 env 未設定で:

```
GGML_SYCL_LIGHTNING_INDEXER: 0
GGML_SYCL_LIGHTNING_INDEXER_XMX_TYPES: 7
GGML_SYCL_LIGHTNING_INDEXER_XMX_SHAPES: 255
```

- 既定値（0=off / 7 / 255）の確認であり、CR-07-03 の「opt-in・default OFF」の正例。

## ⑥ A5 baseline replay（p004 replay2 の p005base 再測）

- ENTRY: `bash orch_p004_replay.sh replay2`（裸 harness 起動なし）。`BIN_OVERRIDE=p005base/bin/llama-server`、`BIN_SHA_OVERRIDE=0971fd38…a8c65`、`ARM_NOTES_BASE` 記録込み（orch が conditions.txt に反映済み・実測確認）。
- 結果（`arc_raw/S510_replay2.out`）: fixtures OK（accuracy 6 + session 4 == S-05 bundle バイト一致）、guards OK ×2、`replay END rc=0` ×2、**TOTAL_SESSION wall_s=720.560 / 718.803**（n_requests=4/4）、gate3 = 720.6→718.8 **-0.24%（limit +2.0%, informational ONLY）**。
- 生完備: r1/r2 各 `session_summary.txt / requests.jsonl / conditions.txt / acceptance_lines.txt / acceptance_snapshots.tsv / checkpoint_events.txt / fixture_shas.txt / server.log.gz` を `arc_raw/replay/` に収得（acc-snap rows=4, checkpoint_event_lines=1 確認）。
- 条件ヘッダ: **r1↔r2 は正規化一致**（arm/date/run-id 差分のみ）。S4-07（2026-12-16, bafter-p003）との差分は **bin/bin_sha/notes/date のみ**で意図どおり（model・kv・引数・env8 はバイト一致）。→ 同一窓比較（D2）の前提が成立。
- 旧世代数値 719.493/718.087 s との比較は参考（+0.148%/+0.100%）。同一窓再測値が主データ。
- 冪等性による supersede: S4-07 の `replay_r{1,2}` ディレクトリは orch の設計どおり `*.superseded-20261217T1548*/1601*` に退避（旧証跡は git にも残存）。

## ⑦ 方法の注記（開示）

1. accuracy ハーネス `scripts/run-p005-accuracy.sh`（sha `52de0873…`）は packet-002 正本 `run-topk-mask-v3.sh`（sha `84104ed0…`）からの**単一 delta（VERB/LVARG）**。差分パッチ `scripts/harness-diff-vs-v3.patch`。偽 bin argv プローブで **VERB=3 は正本と argv バイト一致**、VERB=4 は `-lv 4` のみ追加（`arc_raw/argv_probe_local.txt` 相当の自己検証を実行済み、A 腕は design-memo ⑦ の `-lv 4` 要求で VERB=4 統一）。
2. 腕間ゲートは専用 `scripts/s510_compare.sh`（per-id content_sha256 + needle_code_found）。正本 v3 のフル compare は本パケットで実行しない fallback/session/vram ゲートを含むため不適用（design-memo の窓 A 判定基準に整合する比較器を採用）。
3. phase0 初回ランで `llama-server --version` を setvars なしで実行し rc=127（libsvml.so）→ 同一 phase0 を setvars（`--force`）下で再実行し全行取得・FATAL=0（`arc_raw/S510_phase0.out` は修正版。各腕スクリプトは元から setvars 先行）。
4. INFO3 probe のビルドは icpx、ステージディレクトリ経由（p005s3 引き渡し bin ディレクトリへは書き込みなし、`stage/` は s510 配下）。

## ⑧ 逸脱

- 逸脱なし（窓 A の手順・entry・guards・read-only 制約すべて遵守）。⑦-1/2 は事前承認済みの方法固定（dispatch 準拠）であり逸脱に該当しないが、証跡品質上ここに明示する。

## ⑨ 既知の限界

- 窓 B（S5-11）は**凍結維持**（indexer_k=q8_0 実測 → TYPES はしごに XMX 判別力なし。Owner の前提判断が凍結ゲートの解除条件。本レポートは事実のみ提供する）。
- greedy wall の一発目効果（④参考）はハーネス起因ではなく JIT 温存順。再測設計には非反映。
- replay の絶対値比較は世代跨ぎで不能（D2）。旧世代比は参考表示どおり扱うこと。
- A1 の `-lv 4` でも ggml ノードダンプ（tensor 型一覧）は server ログへは流れない。indexer_k 型の証跡は KV cache 型行（③）＋静的チェーン（llama-model.cpp params.type_k → llama_kv_cache → kpool_access → gather）で確定させた。

## 転記用ログ行（Row への提案。本 Agent は 00_project_state.md / 90_next_actions.md に書き込まない）

- S5-10 完了（窓 A）: accuracy 4 腕 both-arms 一致 PASS（A1↔A2/A3/A4・7 ids 全 AGREE・anomaly 帯一致）、A4 CR-07-03 INFO 3 行 0/7/255（probe 法）、A5 replay2 TOTAL_SESSION 720.560/718.803 s（r1↔r2 条件一致・gate3 -0.24% 参考）。**F-01 実測 = indexer_k q8_0 → 窓 B（S5-11）凍結継続（Owner 判断待ち）**。証跡 commit: campaign-2026-12 `campaign/packets/logs/packet-005/S5-10/`（EVIDENCE_SHA256.txt 同梱）。
