# S4-11 追加計測レポート — F-01（括弧の狭窄）/ F-02（段差の ctx 依存性切断）

- 実行: 2026-12-17T00:09〜00:17Z、Arc リグ `opencode@192.168.0.31:/mnt/nvme/XeLlama.cpp`（scratch
  `.packet002/s411/`）。オーナー発注の追加計測で、result-004 §6-1②（S4-09「判定を動かしうる追加計測」）の
  ①ub→0 級 load 腕（2 点線形前提の解消）と ②`-c 131072` load+probe 腕（初回推論段差定数 ≈592 MiB の
  ctx 依存性切断）を実施した。窓 rc=0（`arc_raw/s411_run.out` 最終行）。
- 計器: p004log bin sha `47e6b477117d02f193eb173937ae66b8adb5874c2b049c8df40f4d8739b8c554` を run 前後で再実測。
  製品 argv 形状 + observability-only `-lv 4`（S4-03 逸脱 B と同一の裁定継承）+ `LLAMA_RESERVE_TENSOR_LOG=1`
  + env 8 変数（`ZES_ENABLE_SYSMAN=1` 含む）+ JIT。port 18099。replay ハーネス（`run-p004-replay.sh` sha
  `e7640305…` 一致）の selftest で tools を導入し、vram phase の probe/サンプリング機構を `-lv 4` で再現した
  （ハーネス `start_server` には `-lv 4` を渡せないため。orch: `orch_p004_s411.sh`）。
- guards R1: 4 時点（pre-armE / pre-armE-fallback / between-arms / post-run）すべて
  service=inactive・pgrep 0・fuser 空・L0 used ≈62.0 MB（アイドル基線）。**発火ゼロ**。post-run で L0 復帰
  （62,017,536 B）。共有ツリー `git` 読取のみ（HEAD `431b7ccf4` 前後一致をログ実測）。nest clone HEAD
  `0adf435ae`・bbase `3047c467…`・bafter-p003 `3321b51e…` いずれも非変更（`arc_raw/pre_audit.txt`）。

## 腕 E — cb(ub) 第 3 点（F-01 対応）

- **ub=1 は本番起動経路で不可能**（主案は実行不能と判明）: load 時 warmup の split 経路で
  `GGML_ASSERT(n_ubatch > n_keep_tail) failed`（`src/llama-batch.cpp:764`・raw
  `arc_raw/breakdown/f01_ub1_FAILED/`）。crash は assert 1 件で、グラフノード列挙（8,497 行）まで出力後に停止。
  → オーナー裁定（「ub=1（または ub128）」）の代替 **ub=128** を実施。
- ub=128: `Meta() compute buffer size = 1,205.87 MiB`。ub 2 点線（512/2048）の予測 1,213.87 に対し
  偏差 **−8.00 MiB（−0.66%）**。**線形は成立**（F-01 の非線形仮疑は偏差 −8 MiB 以内で解消）。
- 3 組ペア勾配 1.07878 / 1.06211 / 1.05794（spread 1.97%）。3 点 LSQ 切片 **a3 = 1,073.12 MiB（SE 4.20・df=1）
  = 4.1919 KiB/token**。既存 2 点外挿 1,078.45（4.2127）はペア切片スパン 1,067.79–1,078.45 の上端。
- ノードグラフ: ctx 次元 shape キー **26 個が ub2048 breakdown とバイト同一**（名目和 43,320.90 MiB）。
  相違は ub 結合の 2 キーのみ（`RESHAPE`・`TOP_K_MASK` の `ne=[262144,128]`↔`[262144,2048]`）。
  QSA intercept テンソル（`GET_ROWS ne=[128,262144]` 等）は ub=128 でも不変 — 括弧下端の機構根拠は保全。
- load L0（二次）: 29,461.38 MiB。S4-03 C 腕（ub2048・load 33,539.04）との ub 増分 4,077.66 は
  2×(cb 差 2,039.25)=4,078.50 に **−0.84 MiB** で一致 — result-004 §8-L3 の「load ub 増分=cb 2 スライス」を
  第 3 点で再確認（別 run・別 `-lv 4` 腕間でも MiB 未満）。

## 腕 F — 初回推論段差 @ ctx=131072（F-02 対応）

- load 26,376.46 → probe_2048 27,496.20 MiB: **段差 1,119.75 MiB**（probe filler はハーネス vram phase と
  バイト同一。prompt_tokens 3,564・content_sha `3bd51ab9…` は C 腕と同一。assert/UR 0）。
- 3 モデル比較 @ (131k, ub2048): A) 全 ctx 非依存 = 1,161.11 ／ B) 全段差 ctx 比例 = 580.56 ／
  C) 定数のみ ctx 比例 = 864.84。**実測 1,119.75 = A の 96.4%**。定数項を ub 勾配 ctx 非依存で解くと
  **551.18 MiB = 262k 定数 592.55 の 93.0%**（ctx 比 50% のとき）。**F-02 の疑い（定数が ctx に比例して
  load 限定アーティファクトである）は棄却**。段差の ctx 依存残余は ≤41.36 MiB（機序未特定・A との差）。
- 第 2 歩（probe_8192−probe_2048）: **440.25（131k）vs 440.27（262k）— Δ0.02 MiB** の跨 run 一致。
  推論中増分は ctx 非依存であり、load レベルの跨 run ノイズは ≲1 MiB オーダー（41 MiB 差はノイズでない）。
- Meta cb の初回推論後増加 @131k: 1,831.24 → 1,991.24（**+160.00**）。262k では 3,245.12 → 3,702.55（+457.43）。
- **判定: 「out-of-reserve 0.00」の load 限定は据え置き**。F-02 が疑った「load のみに見える段差は ctx 固有の
  見かけ」という可能性は否定され、段差は ctx 半分で 96.4% が残る頑健な実体（`≈592.4 + 0.2776·ub` の定数項は
  ctx 非依存）と定量された。よって「推論時を含む排尽」は以前として書けない（限定の解除ではない・限定の確証）。

## 副次解析 — ctx スケーリング reserve の物理（両スライス和）束

- L0 loaded 差分（C 262k ub2048 − F 131k ub2048・**両腕 ub=2048 で揃えた対比**）= 7,162.58 MiB。
  名指し差分（main KV 3,328.00 + idx KV 544.00 = 3,872.00・ログ physical 行から機械抽出）と
  **ctx 不変実測**（rotation 4.25+4.00・SWA KV 45.00@2304cell・RS 163.20・model buffer — 両腕で同一値）を差し引くと
  **ctx スケーリング reserve 内容（device 物理と和）= 3,290.58 MiB**。
- max-slice 意味論の ctx 内容 C(2048) = 2×(3,245.12 − 1,831.24) = 2,827.76 MiB → **物理/max-slice 比 1.164**。
  両スライス同量仮定（2×= 5,655.52）は **2,365 MiB の不足で棄却**（跨 run ノイズは 0.02/0.84 MiB オーダーの実測）。
  SYCL0 cb INFO は 274.90 で両 ctx 同一（slice1 の ctx スケーリング寄与は INFO 上ゼロ）。
- **括弧更新: [4.19, 4.88] KiB/token**（下端 = 3 点 LSQ 切片 4.1919・上端 = 切片×物理比 1.164）。
  旧 [4.21, 8.43]（×2 仮定）は幅の約半分 → 実測束に置き換わった。

## 正直な観察（矛盾ではなく射程の変化。result-004 側へ反映済み）

1. 旧括弧 [4.21, 8.43] は「5.70–5.90 ∈ 括弧」の運びに使われていたが、本リグ物理上端 **4.88 < 5.70** で
   **数値区間の包含は本リグでは成立しなくなった**（差 ≥0.82 KiB/token）。機構帰属（reserve ctx 切片・QSA
   sel/pool・ノード列挙）は無傷。F-01 原注記のとおりシート側値は**単体 B60 計器**で直接比較禁止 —
   5.70–5.90 の締結には B60 計器側の切片計測が必要（オーナー判断・result-004 §6-1③）。
2. cb の ctx 比例性: cb(131k,2048)/cb(262k,2048) = **0.5643 ≠ 0.5000** → cb に ctx 非依存部分
   （2×1,831.24 − 3,245.12 = 417.36 MiB@ub2048）。ctx 2 点の線形前提は未分離のまま — 上端 1.164 はその推定値。
3. ub=1 は assert で不可能（`n_ubatch > n_keep_tail`・llama-batch.cpp:764・warmup split 経路）。
   将来の「ub→0 直接計測」は ub=128 が下限。

## 逸脱と開示

- `-lv 4`（両腕）: observability-only（S4-03 逸脱 B と同一裁定）。F 腕は probe 経由のため sched_reserve
  ログが 4 本（load 時 2 + 初回推論後の増加分 2。`buffer_context_lines.txt` に全 Meta 行）。
- ub=128 は ub=1 のオーナー裁定代替。ub=1 raw（FAILED・assert 1 件）は破棄せず収録。
- ctx=131072 は**設計変数**（単一因子変化。モデル/drafter ownhead/`-ctk q8_0 -ctv q4_0`/`-sm tensor -ts 6,4`/
  `-b 4096`/`-np 1`/`-t 6`/`--ctx-checkpoints 4 --checkpoint-min-step 8192`/DFlash 行/env 8 は
  production 形状のまま。`arc_raw/run/f02_ctx131k_ub2048/conditions.txt`・`argv.txt`）。
- E 腕は推論なし（load のみ）。F 腕のノード行は記録済みだが内訳解析はしていない（本ステップの問いは cb INFO
  と L0 で足りる）。
- ハーネス修正 0（`run-p004-replay.sh` は非変更。自前 orch の `OUT` エクスポート漏れによる初回 selftest 失敗は
  同一 run の再実行で解決・その失敗 run の GPU 接触はゼロ（selftest ABORT 時点）。orch は修正版を収録）。

## 再現

```bash
cd campaign/packets/logs/packet-004/S4-11
python3 analyze_s411.py    # 全数値を arc_raw/ と ../S4-03/arc_raw/ から再導出（GPU ゼロ・オフライン）
                           # 出力は analysis_output.txt と比較可
```
