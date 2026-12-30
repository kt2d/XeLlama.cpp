# パケット001: forward-sync 競合マップと試行ビルド

目的: upstream の3点を取り込めるか判定する。
  - fused TOP_K_MASK（PR #33697、b13051 収録）
  - lightning indexer VEC+XMX（PR #31313、opt-in
    `GGML_SYCL_LIGHTNING_INDEXER`、XMX 互換層 #32728/#32730 に依存）
  - ESIMD grouped GEMM per-dpas-width 分割（PR #34190、b13257 収録）
  競合をファイル単位で列挙し、試行ブランチでビルドが通るか確認する。
  merge はしない。実測（速度・容量・needle）は次パケット。
前提シート版: v1（`campaign/premise-sheet.md` を最初に読むこと）
salvage check: なし
範囲（触ってよい場所）:
  - 統合ブランチ `campaign-2026-12` から切る試行ブランチ
    （例 `campaign-2026-12/forward-sync-trial`）のみ
  - `solid-backends` 本体、`main`、本番サービスに触れない
  - 削除済み領域（非SYCL backend、未使用モデル・op・量子化型）と
    競合したら原則として削除側を勝たせる。復活が必要なら止めて報告
作業:
  1. 3点それぞれについて、取り込みに必要な upstream コミット範囲と
     依存（XMX 互換層など）を特定する
  2. 競合マップを作る: ファイル、競合の種類（削除済み領域か、
     生存コードか）、解決方針、cherry-pick 可否
  3. 試行ブランチで取り込みを試み、ビルドする
     （失敗したら競合箇所と原因を特定して止める）
  4. 次パケットの実測条件案を書く: VRAM 傾き（sel-mask 分の変化）、
     needle 異常域、greedy、DFlash acceptance。
     lightning indexer は operand 精度変換で score/top-k が
     変わりうるため、速度だけでなく正確性条件を必ず含める
採用ゲート:
  - 競合マップで cherry-pick 可否が判定できる
  - 試行ブランチがビルド成功、または失敗原因が特定できる
  - 実測条件案が書けている
停止条件:
  - 削除済み領域の復活が必要
  - 前提シートと実ツリーの食い違い（前提ドリフト）を見つけた
    → 証拠付きで報告し、その範囲の作業は止める
成果物: 競合マップ＋ビルド結果＋10行判定（追加の計画書は作らない）
予想所要時間 / 最長無音: 実行側が着手時に記入
  （目安: 机上調査と競合マップが主、ビルド1回。GPU 実測なし）
