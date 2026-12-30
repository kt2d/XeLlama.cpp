# packet-008 S8-06 — 設計メモ 4 案比較→1 案選定（デスク）

日付: 2026-12-19。GPU 窓: 不使用。コード編集: なし（桌面読解のみ）。push: なし。

- 成果物: `analysis/design_memo.md`（4 案の同一物差し比較 → **選定 = 案③（decode 枝発火条件の env 緩和）**、
  各案の期待削減算術（fa_reads 生数値からの再現手順同梱 §5）・D5 正確性リスク・実装量・棄却理由）。
- 入力正本: `../S8-05/analysis/fa_reads.md`（量表）・`../S8-01/analysis/fa_dispatch.md`・源码実読
  （`fattn-sparse.cpp` :151-300/:399-415、`fattn.cpp` :218-263、`fattn-common.hpp:18`、`ggml-sycl.cpp:517-520`）。
- 教訓transport: 上界の射程名指し（期待削減は「モデル見通し」、実測確定は S8-08/09）・感度 line 併記
  （中央値版・64 粒度版を memo §2/§5 に展開）。
- S8-05 のギャップ 5 点の織り込み: 按分仮定不要のspan算術（デバイス別実測 F wall 直接使用・バイト言及时のみ 6:4 仮定）、
  分母=実測 span（D3）、F 皿=co-slice 上界皿の誤差向き両開示、q 依存 dispatch と閾値 n_sel 導出性の確認
  （③は n_sel 不変・kernel 級 q 不変）、粗い縮小上限 194 ms/round との整合（③上界 176.7 ≤ 194）。
- 次: S8-06C（Challenge 反証・advisory）→ plan が受理/棄却 → S8-07 実装（`p008-fa`・既定 OFF）。
