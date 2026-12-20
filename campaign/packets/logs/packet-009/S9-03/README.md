# packet-009 / S9-03 — K3/K5 判別 probe 設計メモ（デスク）

step: S9-03（Implement・GPU 窓不要）/ 日付: 2026-12-20 / 正典: `10_plan.md` v1 §S9-03
状態: **設計メモ確定・S9-03C Challenge（Row dispatch・advisory・D6）待ち**。実装（S9-04）は本 step の対象外。

## 中身

| ファイル | 内容 |
|---|---|
| `analysis/probe_design.md` | 設計メモ本体（K3-A microbench / 条件付 K3-B skip、K5-A census split / 条件付 K5-B skip、5% ゲートの事前行為定義、失敗時出口、W1 run 表反映、result-007 §13 逐条対応、S9-04 計器要求） |
| `analysis/s903_desk_bands.py` | 受理条件 ④ の再現ラッパ（S7-04 分解算術の再跑 + byte-diff + 引用値 assert。書き込みなし・exit 0 で PASS） |
| `analysis/s903_desk_bands_out.txt` | 上記の実行記録（2026-12-20・`FULL_FILE_BYTE_IDENTICAL=True` / `RESULT=PASS`・rc=0） |

## 再跑手順

```bash
python3 campaign/packets/logs/packet-009/S9-03/analysis/s903_desk_bands.py
```

## S9-03C への申し送り（反証の的）

`probe_design.md` §12 の既知の限界 4 件 + D6 が指定する論点
（probe は本当に ceiling を出すか / ablation-safe の穴 / K3 co-slice 分離の妥当性 / desk 代替で十分でない理由）。
本 step では Challenge の自走試行が subagent depth limit（1）で不可だったため、
S9-03C は Row の dispatch 権限で実施（教訓「dispatch 権限は Row」と一致）。
