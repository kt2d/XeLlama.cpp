# S6-05P 判別 probe (b) — 計測専用変種で 5 cpy の round 時間コストを直接実測

- 実施: 2026-12-18 / Implement（dispatch: Row・オーナー裁定 2026-12-18）/ Arc (opencode@192.168.0.31)・GPU 使用
- 手順の正本: `35_test.md` §S6-05 所見 b。判断ライン（オーナー事前確定・変更しない）:
  **total verify-round 節約 ≥2.0% → S6-06 設計メモへ／<2.0% → packet-006 を NO-GO で閉じる**。
- 本 report の結論: **節約 1.86%（主指標）。<2.0% → NO-GO 相当の数値**（判定の手続的执行はオーナー/Row）。

## ① guards（読み取り専用・本番非触）

窓前後+各走前後で実測、全緑（本番 llama-server 非稼働を確認してから GPU に触れた）:
- `systemctl is-active llama-server.service` = **inactive**（全時点）、`pgrep -xc llama-server` = 0、
  `fuser /dev/dri/*` = 空、L0 used = **62,017,536–62,029,824 B（基線 ~62 MB・閾 1 GiB）**。
- モジュール: level_zero `:gpu` **2 本**（:0=B60/:1=A770）+ lspci 10:00.0 B60 / 06:00.0 A770。
- 監査ログ: `arc_logs/s605p_guards_out.txt`（初回 guards）、各走 stdout の guards 行（`arc_logs/run_*.txt`）。
  稼働検出ゼロ → オーナー待ち事象なし。

## ② 計測専用変種（MEASUREMENT ONLY・二度と merge しない）

- branch **`p006-probe`** = `8e27b0df467477a2b922ce679ad51f6657f92976`（base `p006-gdn-fuse`@`bba7cbd4e`）。
  workspace と Arc nest clone の**両側に存在。push せず。merge せず**（後述⑦で機械確認）。
- diff（`probe.diff`・単一ファイル `src/models/delta-net-base.cpp` +18/−3）:
  `build_recurrent_attn_replay` の forward expansion 2 箇所をコメント化し、**replay 経路の 5 cpy をスキップ**:
  - new_state cpy ×1: `ggml_cpy(new_state -> state_dst)`（旧 :280）
  - pending-store cpy ×4: `store_inputs()` 内の `store(k/v/g/b -> ck/cv/cgb)` の `ggml_cpy`（:261–264）
  gather 3 本（pk/pv/pgb）と gdn op・conv 経路は不変。**意味論は明示的に壊した**
  （state commit なし・pending store なし → 出力は全て不正。タイミング専用）。
  コード内 `MEASUREMENT ONLY — NEVER MERGE — NEVER DEPLOY` マーカー＋コミットメッセージ同文（絶対条件の証跡）。
- census 計器（`bba7cbd4e` の patch）はそのまま継承。ビルド recipe は p006census と同一フラグ
  （JIT=GGML_SYCL_DEVICE_ARCH 未設定・SERVER=ON）。`p006probe` build exit 0・243 s・error 0・
  警告 15,824（帯 [15,819–15,828] 内）・delta-net-base TU 警告 0。

## ③ bin 身元（常設実務: --version＋libllama.so sha）

| 腕 | --version | libllama.so sha256 |
|---|---|---|
| probe | 1.1.0-dev (**build 12988, commit 8e27b0df4**) | `107d9b08bb5cb0822e9a966e0b19b0c2f27d443dd799c27b153a357f782dc701` |
| baseline (census) | 1.1.0-dev (**build 12987, commit bba7cbd4e**) | `062f6b6ddf9ab3163f0a33be60d400da61ebecf0cf12107a9597ed28090769d4`（S6-02 申告と一致・ドリフトなし） |

各走前に libllama.so sha 再確認 MATCH（run stdout）。詳細: `analysis/version_*.txt` `analysis/bin_identity_*.txt`。

## ④ 測定（本番形状・短文脈・census ON・1 走ずつ）

premise-sheet §本番構成の逐語（S6-04 と同一条件）: モデル/drafter 同一・`-ctk q8_0 -ctv q4_0 -sm tensor
-ts 6,4 -b 4096 -ub 2048 -c 262144 -np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192`（-mg 既定 0 省略）・
DFlash n-max 3 draft-ubatch 256 SYCL0・env 8 変数・JIT。fixture greedy-a.txt
（sha `57c39b38…db626`・S6-04 と同一）・greedy seed 1234・npred 64。`GGML_SYCL_ENABLE_GRAPH` 未設定=既定 0。

**matched baseline の根拠**: S6-04 `short_verify_on` の**同一窓再走**（probe 直後の 07:16:32Z、同 build
12987・同 fixture・同条件）を正本とした。再走は S6-04 オリジナルと acceptance 0.77193 (44/57)・
mean len 3.32・content sha `ae691a6e9137…`・TSV 行数 5,717 が一致、census wall_sum の日跨ぎ差は
B60 +0.27%/A770 +0.05%（ノイズフロア ≪ 効果量）。S6-04 オリジナル TSV も第 2 対照として同パイプラインで計算。

| run | bin | 結果 |
|---|---|---|
| probe | p006probe | rc 0・assert/UR 0・pred 64・acceptance **0.55714 (39/70)** mean len **2.62**（意味論破壊による受容崩壊=想定内。production 値ではない）・tps 17.050 |
| base | p006census | rc 0・assert/UR 0・pred 64・acceptance **0.77193 (44/57)** mean len **3.32**（S6-04 と同一）・tps 20.682 |

## ⑤ 結果（round 時間・生 TSV から数え直し。詳細 `analysis/savings_metrics.md`）

round = decode 窓内連続 verify 48 行（S6-05 で検証済定義）。窓頭丸めで probe 24・base 19 ラウンド capture。

| 指標 | probe | base | 節約率 |
|---|---|---|---|
| **span 平均 (143.81 / 146.54 ms)** | | | **1.86%** ← 主指標 |
| span 中央値 (141.75 / 143.94 ms) | | | 1.52% |
| dev 列別 span 節約 B60 / A770 | | | 1.87% / 1.86% |
| census device wall/round B60 | 11.387 ms | 12.689 ms | 10.26%（slice 分母）→ round-span 換算 0.89% |
| 同 A770 | 21.419 ms | 22.447 ms | 4.58%（slice 分母）→ round-span 換算 0.70% |

- device slice 削減の合計 2.33 ms/round は span 削減 2.73 ms/round と整合（split のクリティカルパスは逐次和）。
- 拒否読み（開示）: server `predicted_ms/rounds` は 2.95% だが最終ラウンド形状が非 matched
  （probe の受容崩壊で末尾 verify が小さい）ため不採用。round 数不一致（25 vs 20）の生合計は比較不能。

**probe 発火 signature（変種が意図どおり効いている証拠）**: decode 窓 verify 行の n_cpy が baseline
6 → probe **1**（全 1152 行・`runs/*/firing_counts.txt`）、n_get_rows 4 不変。bytes/round 96.3/74.9 →
7.65/5.95 MB → **removable 5 cpy = decode cpy バイトの 92.0%**（S6-05 (a′) の未確定事項を副産物として確定）。

### 判定行

**total verify-round 節約 = 1.86% < 2.0%** → オーナー事前確定ラインにより **packet-006 は NO-GO で閉じる側の数値**。
（全 defensible 読み 1.5–1.9%。probe は融合オーバーヘッドゼロの楽観上界なので、実融合の期待値はこれ以上にならない。
D3 の production-scaled 上限 short 3.11/4.99% は上界として、probe 実測は物理的最適読み 1.38–1.53% と上界の間に着地）

## ⑥ 見積 vs 実測（R7）

- dispatch 見積 GPU ~25–30 分 → **実 GPU 使用 ~1.7 分**（probe 走 07:15:23→07:15:56・base 走 07:16:32→07:17:05。
  短文脈のみ・load 16 s×2）。ビルド 243 s は非 GPU。窓全体の壁時計（guards 初回 06:49Z→base 終了 07:17Z）≈ 28 分。
- 最長無音 ~3 分見積 → **実 ~30 s**（1 走内の load+pp+decode 連続区間）。

## ⑦ 制約遵守・系譜の分離

- probe コミットは `p006-probe` 専用ブランチのみ（workspace/Arc 両側・push なし）。
  **非 merge 機械確認**: `git branch --merged campaign-2026-12` に `p006-probe` 不在（コミット前に再実行・実測）／
  `p006-gdn-fuse` は `bba7cbd4e` のまま（Arc nest HEAD も `bba7cbd4e` に復元済）。
  本 bundle（campaign-2026-12）には**文書のみ**を追加（コード差分は `probe.diff` として証跡保存。
  プロダクトツリーへの適用なし）。本番 llama-server は不接触（全時点 inactive 実測）。
- Arc 側残置物（読み取りのみの参照先）: `/.packet002/p006-run/s605p/`（runs/census）、
  `/.packet002/repo/p006probe*`（ビルド）。repo の nest 作業ブランチは `p006-gdn-fuse` に復元済。
- `git add -A` 不使用（path-scoped・コミットファイル数ガード）・コミット直前に tip 再確認・push 禁止遵守。
  Arc ログインシェル=dash 対策（scp+`bash script.sh`）、`bash -n` 前置、ssh stdout は初めから tee（教訓実行）。

## ⑧ 既知の限界・申告

- probe は意味論を壊しているため**精度の証明には一切使えない**（出力不正は織り込み）。round 時間以外の
  副次効果（受容崩壊によるラウンド数増、末尾ラウンド形状差）は主指標（フルラウンド head-to-head span）から
  除外済。acceptance/mean-len は併記のみ。
- 節約率の窓: n=23/18 span、各腕に 1 本の ~166 ms ホストール（対照的）。除外時も 1.78% で不変。
- 判断ライン（2.0%）に対する差は 0.14pp。ただし測定は楽観側（fusion ロジック本体・env ゲート分岐を含まない）で、
  保守的な読みでも全メトリクス <2%。「ライン近傍だが超えない」が本 probe の答え。
- 逸脱: なし（手順は所見 b と dispatch どおり。baseline は推奨どおり同一窓再走を正本とし S6-04 値は第 2 対照）。
