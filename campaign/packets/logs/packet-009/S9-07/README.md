# S9-07 (W3 GPU 窓) — 分解再計測 108k × verify/decode（QMAX=4・D2 鎖 108k 締め）Evidence Bundle

実施: 2026-12-20 / dispatch: packet-009 S9-07（Row・Implement・GPU 窓 W3）/ 正典: `10_plan.md` §S9-07。
連続解放窓（裁定 B）: 本番 llama-server は W1 用オーナー stop のまま inactive（本窓も非接触・窓頭/窓末で inactive 確認）。
目的: 生産 QMAX=4 下で S7-03 の 108k 分解腕構成を再実行し、①D2 系譜を 108k で締める ②108k 分解主表
（warm/verify/decode・span 中央値・load 時間・VRAM）を S7-03/S8-04 バンドと突合して取得する。

## 窓台帳

- 窓占有: 2026-12-20 **17:01:00Z（PRE_DECLARATION/窓頭 snapshot）〜 18:03:12Z（窓末 snapshot）= 62m12s**
- GPU 実測部: 17:01:02（W3_warm begin）〜 17:57:40（OFF_d_k108 end）= 56m38s（腕 wall 合計 3392 s）
- 最長無音: **1006.9 s = 16m47s**（W3_d_k108 ask。予想 16.9–17.2 分・cap 17.5 分の内・やや下振れ=壁時間 −0.5%）
- 予想（PRE_DECLARATION）: 窓占有 56–70 分（plan 45–70）→ 実測 62.2 分（バンド内。over-run なし）
- エンベロープ: W1 ~46 分 + W2 ~18.4 分 + W3 ~62.2 分 = **累計 ~126.6 / 115–200 分**（继续解放承認の範囲内）
- 中断発動: なし（census-stall 600 s / silence alert 1800 s / hard kill 2700 s いずれも非発火。
  census 行間隔最大 2.9 s = S7-03 と同オーダー）

## run 表（全 4 腕 rc=0・C2: P009_SKIP 腕なし・census のみ・fixture 全腕 s701-108k.txt 109,158 tok・npred=32）

| # | 腕 | mode | variant | census | greedy sha | ask wall | pred tps | load | census rows |
|---|---|---|---|---|---|---|---|---|---|
| 1 | W3_warm    | warm(NON計測) | dflash | OFF | a2433232… RECORDED | 660.7 s | 19.121 | 14 s | — |
| 2 | W3_d_k108  | base | dflash | ON  | **MATCH** a2433232… | 1006.9 s | 14.106 | 16 s | 17,628 (+header) |
| 3 | W3_n_k108  | base | nospec | ON  | **MATCH** a2433232… | 980.8 s  | 10.055 | 14 s | 22,596 (+header) |
| 4 | OFF_d_k108 | off  | dflash | OFF | a2433232… RECORDED | 660.9 s  | 19.123 | 14 s | — |

- **D2 鎖 108k 締め: 全 4 腕 content_sha256 == S7-03 系譜 canon `a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72`（HARD 判定 2 腕 MATCH + 記録 2 腕同値）→ 系譜 108k で閉鎖**。
- 108k OFF 負荷経路プローブ（warm 腕兼任・S7-03 パターン）: 出力ゼロ不変・workload 実行済み。
- guards 全緑（窓頭 stdout + 腕頭×4+腕末×4 = master 内 8 件 + 窓末 POST_GUARDS_GREEN = 計 10 時点）。
- 計器 5-sha 全点一致（窓頭/各腕頭/窓末）・--version 12990@d29ab46d5 相関確認。JIT 398/731680 不変。assert/abort 0×4。
- acceptance（dflash 3 腕）: **0.66667（20 accepted / 30 generated、mean len 3.00）×3 — S7-03 と同値**。

## 分解主表（W3 @108k・QMAX=4）と S7-03（2026-12-18・QMAX env 無し=49-era 既定パス）対比

| 項目 | W3 (QMAX=4) | S7-03 (既定) | Δ |
|---|---|---|---|
| prefill（OFF 壁）prompt_ms | 659.0/659.2 s | 659.5/659.6 s | −0.07%（dense・gate 132,096 — QMAX 非依存を確認） |
| prefill（census ON）prompt_ms | 1004.6/977.6 s | 1007.7/977.3 s | −0.3%/+0.03%（再現） |
| **verify round span 中央値** | **179.3 ms**（12 round） | 389.9 ms | **2.17× 高速化**（QMAX=4 が verify バッチ経路を疎方向へ） |
| **plain decode round span 中央値** | **98.8 ms**（32 round） | 98.9 ms | **同一**（単一トークン経路は QMAX に無関係） |
| pred tps（verify OFF / verify ON / decode） | 19.12 / 14.11 / 10.06 | 8.63 / 7.15 / 10.04 | +121% / +97% / +0.19% |
| census 計装オーバーヘッド（ON−OFF 壁） | +346.0 s | +348.8 s | −0.8%（絶対コスト不変） |
| 扰动比 tps_OFF/tps_ON | **1.356** | 1.207（生再計算一致） | +12.4% — **分母効果**: 基準 decode が QMAX=4 で 2.2× 高速化し相対扰动が増加（系列 1.207–1.552 の範囲内）。壁基準では 1.524 vs 1.526 で再現 |
| load 時間 | 14–16 s | 14–16 s | バンド内 |
| VRAM peak（verify 腕・両卡合計） | 35,165.8 MiB / 40,768 | 35,165.8 MiB | **同一**（A770 free 2,348 MiB）|
| VRAM min headroom/卡（verify） | **2.29 GiB** | 2.29 GiB | **S8-04 バンド 2.29–2.35 GiB の下限** |
| VRAM peak / headroom（decode 腕） | 32,192.7 MiB / 2.53 GiB | 32,319.9 / 2.45 | −127 MiB（B60 側微減） |
| round 構造 | verify 12（acc 派生 32−20 MATCH）/ decode 32（4 検査 PASS） | 同 | 同一構造 |

- クラス被覆: sum(11 クラス)==n_computed 全腕×全卡完全一致（cov_gap abs 和 0・生再数え）。
- OFF 不活性: warm/OFF 両腕 census ファイル生成ゼロ・新規ファイルゼロ・バナーゼロ（`off_inertness.txt` PASS×2）。
  - 注: census-ON 腕の `banner_scan.txt` p009_banner_lines=1 は census バナー行自身の**偽陽性**（行内の census 出力パス `.packet002/p009-run` を大文字小文字無視で踏む）。OFF 腕は真の 0。
- 主表・round 検査・扰动比 S7 生再計算・VRAM ロードマップ: `analysis/analysis-out.txt`（10 セクション、`python3 scripts/s907_analyze.py` で再現）。

## ディレクトリ

- `arc_evidence/` — pre/post_window_snapshot・PRE_DECLARATION・prod_chain_evidence（C4 代替鎖=オーナー報告 GRADE+計器側機械鎖）・
  w3_master.log.txt・runs/<腕>/{server.log.txt, conditions.txt, requests.jsonl, greedy_sha_evidence.txt,
  acceptance_lines.txt(dflash), qmax_dump.txt, jit_before/after.txt, vram_poll.tsv(5 s・MOD 行),
  vram_postload.txt, monitor.txt, banner_scan.txt, assert_scan.txt, server_log_sha.txt, hparams_indexer.txt,
  stream_stats.txt(ON のみ), off_inertness.txt(OFF のみ)}・census/<腕>-<ts>.tsv（53 列・p009-probe build 12990@`d29ab46d5`）
- `timeline.txt` — 窓全イベント系列（window 外周含む）
- `scripts/` — s907_lib/run/batch_w3/prewindow_launch/postwindow.sh + s907_analyze.py（Arc 写し:
  `xfer-s907/`。Arc 原文残置先: `/mnt/nvme/XeLlama.cpp/.packet002/p009-run/s907/`）
- `analysis/analysis-out.txt` — 10 セクション [COV][VR][PD][OFF][RATIO][LOAD/VRAM][MEANS][TIME][S7][LINEAGE]（stderr 空）

## 既知ギャップ・注記（S7-03 からの移譲含む）

- 108k-decode 脚に対応する同一腕 OFF プローブなし（S7-03 と同じ構成上のギャップ。系列代用値=計測済最大 1.552）。
- S7-03 との比較は跨窓（12-18 vs 12-20・bin 系譜 p007census2 → p009-probe）。差分はゲートではなく分解表所見。
- 本窓で新規に生じた逸脱: なし（-lv 4・C4 代替・warm 腕の OFF プローブ兼任はすべて宣言済みの継承事項）。
  W2 教訓（ssh 遠隔実行は常に `bash <絶対パス>` 実文件。`test -x` ではなく `test -f` — scp 写しは +x なし）を適用。

再現: `python3 scripts/s907_analyze.py`（バンドル内で動作。S7-03 バンドルを `../packet-007/S7-03/arc_evidence` 相対参照で読む）。
