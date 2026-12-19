# S8-01 — FA dispatch desk分析（kernel 選択条件表・発火仮説 12 区画・probe 仕様・S7 再利用表）

実施: 2026-12-19 / Implement Agent（TASK-S8-01、goal packet-008、plan §S8-01）
種別: **机上演習のみ**（GPU 起動なし・Arc SSH なし・ビルドなし・code edit なし・push なし）

## 生成物

| ファイル | 内容 | plan 受入基準 |
|---|---|---|
| `analysis/fa_dispatch.md` | FA kernel 候補別の選択条件表（`file:line` 参照）+ 本番 shape 導出 + 発火仮説 12 区画（根拠付き）+ 反証マトリクス | ①② |
| `analysis/probe_spec.md` | census v2 の FA 行粒度判定 + `p008-probe` 追加カラム仕様（branch-id / n_kv / Q rows / 選択数 / マスク密度・finite / shape digest・host-side のみ・SYCL kernel 新設ゼロ・env 既定 OFF） | ③ |
| `analysis/s7_reuse.md` | S7 生証跡の再利用表（FA slice wall、busy/gap、round 定義、摂動比・引用 sha） | ④ |

## 前提の锚（すべて读本内引用）

- 本番構成 = premise-sheet v1 §本番構成 + **env8**（`GGML_SYCL_FA_ONEDNN=0`・`K_CACHE=V_CACHE=2`・
  `LR_A=/tmp/xellama_lr_96mb.bin`）。S7 全腕がこの構成で稼働済み（各腕 `conditions.txt` に env8 と
  `GGML_SYCL_FA_ONEDNN=0` を記録: `packet-007/S7-02/arc_evidence/runs/*/conditions.txt`）。
- モデル shape は S7-03 の `server.log.gz` から実測値で確認（`load_backend` 行）:
  `qwen35` D=256、head 24、KV head 4、`qwen35.attention.indexer.top_k=2048`。
- 対象ブランチ/バイナリ = `p007-census2`@`54dfcb425`（build 12988）— S7-W1/W2 の census と同一系統。
  本タスクは code を一切変更していない（`git status` に未追跡 packet md のみだったことは §遵守に記録）。

## 遵守

- 書き込み = `campaign/packets/logs/packet-008/S8-01/` と `.workflow_doc/30_implement/TASK-S8-01.md` のみ。
  `90_next_actions.md`・`00_project_state.md`・premise-sheet へは書き込みなし。
- push なし。commit はこの bundle の path-scoped add のみ（`git add -A` 禁止遵守）。
