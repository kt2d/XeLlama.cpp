# S9-06 (W2 GPU window) — 分解再計測 short/40k × verify/decode（QMAX=4）Evidence Bundle

実施: 2026-12-20 / dispatch: packet-009 S9-06（Row・Implement・GPU 窓 W2）/ 正典: `10_plan.md` §S9-06。
連続解放窓（裁定 B）: 本番 llama-server は W1 用オーナー stop のまま inactive（本窓も非接触）。

## 窓台帳

- 窓占有: 2026-12-20 **16:01:38Z（PRE_DECLARATION/窓頭 snapshot）〜 16:20:01Z（窓末 snapshot）= 18m23s**
- GPU 実測部: 16:01:39（guards 緑）〜 16:18:14（最終腕 end）= 16m35s（腕 wall 合計 981 s）
- 最長無音: **301.7 s**（W2_d_k40 ask。予想 5.0–5.5 分・cap 6 分の内）
- 予想（PRE_DECLARATION）: 窓占有 22–28 分 → 実測 18.4 分（下振れ=ページキャッシュ温存・load 14–16 s）
- エンベロープ: W1 ~46 分 + W2 ~18.4 分 = **累計 ~64.4 / 115–200 分**

## run 表（全 7 腕 rc=0・C2: P009_SKIP 腕なし・census のみ）

| # | 腕 | mode | variant | fixture | greedy sha | arm wall | census rows |
|---|---|---|---|---|---|---|---|
| 1 | W2_d_short  | base(census ON) | dflash | short | **MATCH** ae691a6e… | 33 s  | 5717 |
| 2 | OFF_d_short | off(inert)      | dflash | short | RECORDED=同値 | 28 s  | — |
| 3 | W2_n_short  | base            | nospec | short | **MATCH** ae691a6e… | 32 s  | 17284 |
| 4 | OFF_n_short | off             | nospec | short | RECORDED=同値 | 29 s  | — |
| 5 | W2_d_k40    | base            | dflash | k40   | **MATCH** d17ff43c… | 323 s | 8655 |
| 6 | OFF_d_k40   | off             | dflash | k40   | RECORDED=同値 | 225 s | — |
| 7 | W2_n_k40    | base            | nospec | k40   | **MATCH** d17ff43c… | 311 s | 13892 |

- 全 7 腕の content_sha256 が S7 系譜 canon（D2・W1 で鎖締め済）と**バイト同一** → D2 鎖継続。
- 主表・扰动比・round 構造検査・W1 突合: `analysis/analysis-out.txt`（`python3 scripts/s906_analyze.py` で再現）。
- guards 全緑（窓頭+各腕頭+窓末）・計器 5-sha 全点一致（頭/腕/末）・JIT 398/731680 不変・assert 0×7。

## ディレクトリ

- `arc_evidence/` — pre/post_window_snapshot・PRE_DECLARATION・prod_chain_evidence（C4 代替鎖）・
  w2_master.log.txt・timeline.txt・runs/<腕>/{server.log.txt, conditions.txt, requests.jsonl,
  greedy_sha_evidence.txt, acceptance_lines.txt(dflash のみ), qmax_dump.txt, jit_before/after.txt,
  banner_scan.txt, assert_scan.txt, server_log_sha.txt, hparams_indexer.txt, stream_stats.txt,
  off_inertness.txt(off のみ)}・census/<腕>-<ts>.tsv（53 列・p009-probe build 12990@`d29ab46d5`）
- `scripts/` — s906_lib/run/batch_w2/prewindow_launch/postwindow.sh + s906_analyze.py（Arc 写し:
  `xfer-s906/`。Arc 原文残置先: `/mnt/nvme/XeLlama.cpp/.packet002/p009-run/s906/`）
- `analysis/analysis-out.txt` — 10 セクション（[COV][VR][PD][OFF][RATIO][CLASS][MEANS][TIME][W1][LINEAGE]）

再現: `python3 scripts/s906_analyze.py`（バンドル内で動作。S9-05/S7-02 バンドルを相対参照で読む）。
