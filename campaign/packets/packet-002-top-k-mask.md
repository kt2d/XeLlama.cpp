# パケット002: fused TOP_K_MASK（#33697）単独取り込みと実測

目的: #33697 を単独で取り込み、正確性を保ったまま
  CPU フォールバック（デバイス同期）が消えることを実測する。
  XMX 3点（#32728/#32730/#31313）と #34190 はこのパケットに含めない
  （論点 A/C の設計判断が先）。
前提シート版: v1（`campaign/premise-sheet.md`）
salvage check: なし
前提事実（パケット001で確定）:
  - TOP_K_MASK 演算子は自ブランチに既存、SYCL カーネルだけが無い。
    現状は毎回 CPU フォールバック
  - 競合は `ggml-sycl.cpp` 3 hunk のみ、削除側優先で機械的に解け、
    Arc 機でビルド成功を実測済み（error 0、新コード警告 0）
  - 本番 env は `GGML_SYCL_DPAS_GEMM=0` を含め 2026-12-15 に
    environ 確認済み。smoke の env は本番と一致している
範囲:
  - 統合ブランチ `campaign-2026-12` から切る作業ブランチのみ
  - 実機確認は Arc 機（192.168.0.31）へ ssh。本番停止は owner 判断、
    GPU 実測は直列に1系列だけ
  - 共有作業ツリーでは git を動かさない（パケット001の方式を踏襲）
作業:
  1. #33697（`fd214da4e`）を cherry-pick し、競合マップどおり解く
  2. baseline（取り込み前）と after で、同一条件の実測を取る
  3. ついでに確定させる事実: 本番ビルドが AOT か JIT か
     （`GGML_SYCL_DEVICE_ARCH` の有無。XMX 論点の前提）
実測条件（両腕共通、本番形状）:
  QSA UD-Q4_K_M + DFlash ownhead、`-ctk q8_0 -ctv q4_0`、
  `-sm tensor -ts 6,4`、`-b 4096 -ub 2048`、`-np 1`、ctx 262144、
  `--ctx-checkpoints 4 --checkpoint-min-step 8192`、
  DFlash n-max 3 / draft-ubatch 256 / SYCL0、
  env は前提シートの本番 env 一式。
  - 正確性: greedy（temp 0）で baseline と token 一致。
    needle 3腕（early-short 約4k / late-long 約34k /
    early-long 約34k＝異常域）一致。選択が変わる腕は却下
  - 機序: CPU フォールバック op 回数 before/after
    （`GGML_SYCL_DEBUG=1` の graph dump 等）
  - 速度: 増分 prefill を含むセッション総時間（初期 prefill +
    追記 prefill + decode）。peak pp/tg だけでは判定しない。
    decode は acceptance と mean len を併記
  - 容量: VRAM 傾き KiB/token（ub2048/1024/512）。
    傾き不変が予想。動いたら sel-mask 側として切り分け報告
採用ゲート:
  - 正確性一致（greedy + needle 3腕）
  - CPU フォールバックが消えている
  - セッション総時間が悪化していない
停止条件:
  - 正確性がずれる
  - 前提ドリフトを見つけた（証拠付き報告）
成果物: 差分＋実測ログ＋10行判定
予想所要時間 / 最長無音: 実行側が着手時に記入
  （ビルド約6分×2腕、実測は本番停止窓にまとめる）
