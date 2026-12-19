# S4-04 — 未説明 ~5.9 KiB/token の帰属（GPU 不要のオフライン解析）

- task: packet-004 work-1 / S4-04（GPU 起動なし・新規実行なし・読み取り専用解析）
- date: 2026-12-16
- branch: `campaign-2026-12`（コミット直前に tip 再確認。解析入力 = 同ブランチにコミット済みの S4-03 生ログ）
- 入力（すべて `../S4-03/` のコミット済みアーティファクト、および ref `0adf435ae` のソースを `git show` で参照）:
  - `arc_raw/breakdown/ub{2048,512}/server.log.gz`（arm C/D、`-lv 4`、load-only）
  - `arc_raw/breakdown/ub{2048,512}/reserve_breakdown.tsv`（ノード単位 8,497 行/arm）
  - `arc_raw/run/p004log/vram/ub{2048,512}/vram_samples.tsv`
  - `campaign/premise-sheet.md` 63–70 行（42.6/39.7/37.4 と内訳 6.5/4.25/5.9 の定義）
- 再現: `python3 analyze_s404.py`（このディレクトリで実行。全数値が生ログから再導出される。sha256 は `EVIDENCE_SHA256.txt`）

---

## 1. 結論（帰属）

**未説明の ~5.9 KiB/token は「compute buffer（reserve）の ctx 切片（ub→0 外挿切片）」である。**
新規の割り当て源は存在しない。シート内訳の「reserve ≈ 6.5 KiB/token は ub にのみ比例する」という
モデルが誤りで、実際の reserve は `reserve(ub) = 切片(ctx) + 勾配×ub` であり、その切片項
（= 各 ubatch でブロック 0 グラフに生成される ctx 次元テンソル群）が 5.9 を説明する。

-  named source（file/function レベル）: `src/models/qwen35.cpp` の QSA sel/pool 経路
  （`build_qsa_sel` :527 相当、`build_attn_qsa` :462 相当）。 indexer 16 層それぞれで
  **idx-K キャッシュ全量読み下し `GET_ROWS ne=[128, n_ctx=262144]`** +
  **pool チェーン `ne=[…, n_pool=65536(=n_ctx/4)]`（ADD/SCALE/RMS_NORM/MUL/ROPE/CONT/FILL）**
  + `TOP_K_MASK ne=[n_ctx, ub]`（→ `kq_mask_qsa` RESHAPE）。TSV 実名:
  `cache_idx_k_l<l> (view)` GET_ROWS、`indexer_sel-<l>` TOP_K_MASK、`indexer_pool_k_new-<l>`。
- 幅（R2 の「数値による絞り込み」）: **4.21 KiB/token ≤ 5.70–5.90 ≤ 8.43 KiB/token**
  = 1,078.45 MiB ≤ 1,459.2–1,510.4 MiB ≤ 2,156.91 MiB @ ctx 262,144。
  - 下界 = 2-GPU リグの実測 cb(2048)=3,245.12 / cb(512)=1,620.12 の 2 点外挿切片（= メタ max スライス）。
    B60 単機ではスライス 1 枚分の切片のみが VRAM に載るため、これがほぼ妥当な点推定。
  - 上界 = tensor-split 2 スライス両方の切片が同サイズだった場合（2×）。
- in/out-of-reserve 内訳: **in-reserve = 5.70–5.90（全量、上区間内）/ out-of-reserve = 0.00 KiB/token**
  （第 5 節の網羅排除リスト）。

## 2. 再現コマンド（ゲート要件: 全数値の再抽出）

```bash
cd campaign/packets/logs/packet-004/S4-04
python3 analyze_s404.py        # → analysis_output.txt と同一出力
# 個々の生ログアンカー:
zcat ../S4-03/arc_raw/breakdown/ub2048/server.log.gz | grep -E "compute buffer size|KV buffer size|rotation buffer|RS buffer|memory breakdown|unaccounted"
zcat ../S4-03/arc_raw/breakdown/ub512/server.log.gz  | grep -E "compute buffer size|KV buffer size|rotation buffer|RS buffer|memory breakdown|unaccounted"
# ノード列挙（F-02 アンカー: kind=node / idx=/op=/ne=/nbytes=。name= は空になり得る）: analyze_s404.py [5] が TSV を対応取り
```

## 3. 突合表（reconciliation）

シート LSQ 再導出: 3 点 (2048,42.6)(1024,39.7)(512,37.4) → 勾配 k=0.0033064 KiB/token-per-ub、切片 **C=35.9500**。
C − KV 26.00 − indexer KV 4.25 = **5.700 KiB/token**（シート記載 ~5.9 は丸め経緯。以下この両方と突き合わせる）。

| 成分 | KiB/token | MiB @262,144 | 根拠（再現コマンドで再抽出可） |
|---|---:|---:|---|
| 主 KV 物理（K q8_0 4,352 + V q4_0 2,304） | 26.0000 | 6,656.00 | log `llama_kv_cache: size = 6656.00 MiB (262144 cells, 16 layers…)` |
| indexer KV 物理（idx q8_0） | 4.2500 | 1,088.01 | log `creating indexer KV cache, size = 262144 cells` → `KV buffer size = 1088.01 MiB` |
| rotation（2 × init_rotation） | 0.0322 | 8.25 | log `rotation buffer size = 4.25 / 4.00 MiB` |
| **reserve の ctx 切片（本タスクの帰属先）** | **4.21 [両スライス上界 8.43]** | **1,078.45 [2,156.91]** | cb(ub) 2 点外挿（下）＋ 第 4 節の機序 |
| RS バッファ | 0（ctx 非依存） | 91.80 | ub512/2048 で同値・1 cell |
| drafter SWA KV / drafter cb | 0（ctx 非依存） | 45.00 / 274.90×2 | SWA 2,304 cells 固定。drafter cb は ub2048/512 で**同値 274.90**（draft-ubatch 256 固定）→ ctx スケーリング寄与ゼロ |
| **合成（区間）** | **34.53–38.74** | — | 実測切片 C=35.95 ∈ 内 ✓ |
| 残差（C 比） | **0.00（区間内で閉じる）** | — | out-of-reserve 追加源は不要（第 5 節） |

**実測勾配 17.0740 KiB/token（S4-03 slope_check、x=累積 prompt tokens 3 点 OLS、r²=0.675）との関係**:
この勾配は遅延割り当ての段差（probe_2048 で +1,161.11 MiB、probe_8192 で +440.27 MiB、以降 +0.12 MiB）に
支配される見かけの値で、ctx 当たりの定常状態ではないため**分解しない**（S4-03 F-03 の注意書きと同じ扱い）。
代わりに段差そのもので検証する: 初回推論の段差 1,161.11 MiB の 92.9% が外挿切片 1,078.45 MiB と一致
（残りは packing 増分）。**切片は初回推論で実体化する** — シートの vram 勾配計測（負荷時→probe）では
この分は「load 後」に現れるため、42.6 側の内訳で ub 比例 reserve と混同された経緯とも整合する。

## 4. 機序（なぜ ctx 切片が発生するか）

- `-sm none -dev SYCL0`（2-GPU では tensor-split の meta 配下。`ggml/src/ggml-backend-meta.cpp` の
  meta バッファ size = 各デバイス sub-buffer の **std::max** である点に注意。ログの「buffer size」は
  max スライスで、合計ではない）において、QSA sel 部は **ubatch ごとにキャッシュ全量を再スキャン**する設計
  （kpool メカニズム。owner 調査メモ R7 系）。このため graph ノードの ne に
  `n_ctx=262144` / `n_pool=65536` / `3×n_ctx=786432` が現れ、**ub に依存しない**占有が reserve 内に発生する。
- ノード単位の実証（TSV 2 arms 差分、ub で比 1.0 かつ次元 ≥32768）: block0 の ctx 次元ノード nominal
  **44,450.9 MiB @ub2048**。うち別バッファへ書き出す（storage-holding）クラス
  （GET_ROWS/ADD/CONT/SCALE/RMS_NORM/MUL/ROPE/FILL。VIEW/PERMUTE/RESHAPE/SET_ROWS/CPY はビューで
  ゼロ占有 — `ggml.c` の `ggml_set_rows` dst = `ggml_view_tensor(a)` :4136、`ggml_cpy_impl` もビュー）は
  **6,978.8 MiB = 27.26 KiB/token（nominal）**。
- ggml-alloc の寿命共有（16 層の sel チェーンは逐次、层間は非重畳）でこの nominal が実体に縮退する。
  実測の切片相当 1,078 MiB との比 **6.5×** — 層あたりライブ約 2.4 本分に相当し、妥当な範囲内
  （nominal が上界である点は S4-03 F-03 と同じ。F-03 の 213 GiB→3.2 GiB 実体化と同じ機構）。
- TOP_K_MASK `ne=[262144, ub]`（nominal 16,384 MiB @ub2048）は **ub×ctx 双スケーリング**で、
  reserve の ub 比例項（シートの 6.5 相当側）の主な中身。ctx 切片側には ub→0 で 0.03 KiB/token しか残らない。
  区切りは TSV の比判定（比=4 → ub 比例側）で実行済み。

## 5. in/out-of-reserve の数値（R2）と網羅排除

load 時 device 増分の完全吸収（ub 差分の検証。ctx 成分は ub によらず相殺される）:

- L0 loaded 増分(2048−512, 両 GPU) = **3,250.03 MiB**
- breakdown `unaccounted` 増分（Meta 行、= meta max スライス） = **1,625.00 MiB** ＝ cb 増分に一致
- 残余 1,625.03 MiB ＝ 2 枚目スライスの同量増分 → **ub 依存 device 増分は cb の 2 スライスで全説明。
  load 時に追加の ub 依存源は存在しない**。ctx 依存分も第 2/3 節の全バッファ行で網羅済み。

out-of-reserve の候補と排除数値:

| 候補 | 排除根拠 |
|---|---|
| checkpoint 保存（`--ctx-checkpoints 4`） | `tools/server/server-context.cpp` は per-slot の `std::vector`（host RAM）に `llama_state_seq_*` でシリアライズ。VRAM ではない。かつ arm C/D は load-only で発火なし |
| rope cache | host 側 ggml context（`llama-rope-cache`）|
| drafter（ctx=262144 で起動） | SWA KV 45.00 MiB（2,304 cells 固定）、cb 274.90×2 は ub2048/512 同一、TSV 上 ctx 次元ノードなし（vocab 248320 の result_output のみ＝ctx 非依存） |
| RS / kv replay | 91.80 MiB・ub512/2048 同値（1 cell） |
| CPU 側（output 0.95 / CPU cb 420.13・107.85 / CPU_Mapped 682.03） | VRAM 外 |
| SYCL_Host（drafter cb 6.13×2） | host バッファ |

→ **out-of-reserve の ctx スケーリング VRAM = 0.00 KiB/token（= 0 MiB @262k）**。
5.70–5.90 は全量が in-reserve（compute buffer reserve の ctx 切片）側で説明される。

## 6. 削減の feasibility と工数（特定済みのため記載。実装は本タスク範囲外）

- 対象: 上記 QSA sel/pool チェーンの ctx 次元中間テンソル（GET_ROWS 全量読み下し 2,048 MiB nominal +
  n_pool チェーン 4,864 MiB ほか）。
- 案と見立て:
  1. **pool チェーンのチャンク化**（n_pool を分割し top-k を逐次マージ）。機構的には成立するが、
     kpool メカニズム（owner 調査メモ R7 の対象機構）のセマンティクスに触る。
  2. f32 中間の f16 化・不要な CONT の除去（nominal 削減 → 切片の比例減）。
  3. ggml-alloc 側のグラフ寿命改善（層間ストリーミング）。上乗せは小幅。
- feasibility: **中**（案 2 は低リスクだが削減は切片の数十 % 程度。案 1 が本丸だが R7 裁定が前提）。
- 工数: 中規模リファクタ（qwen35.cpp QSA 経路のグラフ組み替え）＋ S3 相当の精度リグレッションで
  **概ね 1–2 開発週**。効果上限 5.7–5.9 KiB/token（@262k で ≤1.5 GiB、ctx 線形なので 65k では ≤0.37 GiB）。
- **エスカレーション要**: R7（QSA kpool の全キャッシュ再スキャン設計）の owner 裁定なしには実装着手不可。
  Plan Agent への起案のみ行った（実装なし）。

## 7. 逸脱・制限事項

- シートの 42.6/39.7/37.4 の生ログはリポジトリ外（`result-001-forward-sync.md:225` 引用のみ）。
  よって 42.6 自体は再計算不能で、**突合は LSQ 再導出 C=35.95 と定義値 26.0/4.25 に対して実施**（第 3 節）。
  B60 単機と 2-GPU リグはメータ系が異なる（S-05 README の「42.6 は絶対値比較不可」事項）。区間 [4.21, 8.43] は
  2-GPU 実測 slice の値で、B60 の単機 cb は異なり得る — ただし帰属先（reserve 切片）と機構は同一。
- 区間幅は max-slice 意味論に起因する不確実性。確定には ub=1×`-lv 4` 追加実行 1 回で足りるが、
  本タスクは新規実行禁止のため**必要なしと判断**（R2 の数値絞り込みでゲート充足）。
- 新規実行・GPU 接触なし。共有ツリーの git 状態変更なし（`git show` による読み取りのみ）。
  `90_next_actions.md` / `00_project_state.md` / `premise-sheet.md` への書き込みなし（packet 指示）。
