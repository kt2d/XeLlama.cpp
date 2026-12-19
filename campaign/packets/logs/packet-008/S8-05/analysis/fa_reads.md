# S8-05 発火・読み量表（packet-008 作業1 成果物・正本）

生成: 2026-12-19（デスクのみ・GPU 窓不使用）。再現:

```bash
cd campaign/packets/logs/packet-008/S8-05
python3 analysis/fa_reads.py > analysis/fa_reads_out.txt 2>&1   # 最終実行 rc=0・FAIL=0
```

入力はすべて生ファイルの再計数（地図 Notes 事実4）:
S8-03/S8-04 の生 64 列 census TSV + 各 run の `requests.jsonl`（round 窓）。
突合用の机上台再利用として packet-007 S7-02/S7-03 の生 census（53 列・読み取り専用）も再計数した（§d）。
round 定義・48 アライン trim・`typ()` は s804/s803（= s704 → S7-02 確定文）の移植で同一。

**タグ規約**: `[実測]` = 本セッションで生 TSV から再計数 / `[論理]` = D2 の shape 由来算術 /
`[引用]` = 出典付き定数（引用先を明記）。
**条件タグ（全行共通・省略時）**: 本番構成（premise-sheet §32-33・b12887 系 main・`-ctk q8_0 -ctv q4_0`・
`-sm tensor -ts 6,4`・`GGML_SYCL_SPARSE_FA=1`・`GGML_SYCL_FA_ONEDNN=0`・FA DPAS SG8=1・SPARSE_FA_PREFILL=32）+
census ON + probe L1 ON + greedy。文脈腕: W1 = short / 40k（S8-03・2026-12-19）、W2 = 108k（S8-04・同日）。
FA 係の数は in-round 本番行（prod バケット）のみ。デバイス列は dev0=B60 / dev1=A770（`dev_phys` で照合確認 `[実測]`）。

---

## 0. 定数と算術基盤（D2 の分子分母ここに固定）

| 項 | 値 | 出典・根拠 |
|---|---|---|
| KV 名目 | 26.0 KiB/token（`-ctk q8_0 -ctv q4_0`） | `[引用]` premise-sheet.md:33（§本番構成） |
| 層構成 | 64 層 = GDN 48 + full-attention **16** | `[引用]` premise-sheet.md:31 |
| KV バイト/行/FA 層 | **1664 B**（全モデル）= 26.0 KiB ÷ 16 | `[論理]` 分解。算術自己検証: D=256 × head_kv=4 `[引用 FD]` = 1024 elem × 1.625 B（q8_0 1.0625 + q4_0 0.5625・block scale 込）= 1664 B。×16 層 = 26,624 B = 26.0 KiB で名目値と一致 |
| FA 呼び出し/round | 16 | `[実測]` F slice n/R ≈ 16（スクリプト sec2 で assert） |
| タイル端数 | なし（実測 n_kv 40192・109312・2560・256 はすべて FATTN_KQ_STRIDE 64 の倍数。2560 = PAD(2051+256,256) `[引用 FD → fattn-sparse.cpp:199]`） | `[実測]+[引用]` |
| 選択上限 n_sel | 2051 = 4·512+3・全層一律。`fa_sel_cap` 実測 2051（40k/108k の全 prod 行） | `[引用 FD → qwen35.cpp:510]` + `[実測]` |
| 発火閾値 | decode 側（Q=1）: n_kv ≥ 5120。prefill/verify 側: fit≥32 かつ ratio で n_kv ≥ **132,096** | `[引用 FD → fattn-sparse.cpp:200-202, 271-277]`。本測定の発火パターンと全セル整合（§a） |
| microbench 帯域 | copy_pipe 1 MiB bucket（runtime dupes 横断 conservative min）: **A770 183.2 / B60 205.6 GB/s** | `[引用 MB]` packet-006/S6-04/analysis/census_analysis.txt:5-6 |

注（帯域引用の訂正）: 前セッション引き継ぎメモの「45.3/51.8 GB/s @256 KiB」は S6-04 に実在しない
（45.3 は short_verify B60 busy % の取り違え）。正本は上の 1 MiB bucket を使う。

---

## a. 発火カーネルと選択条件（仮説 12 区画 → 実測確定）

仮説 = S8-01 `fa_dispatch.md` §3（env8・K q8_0/V q4_0・Q f32・非 causal・D=256・head_kv=4・n_sel=2051）。
branch 意味は probe_spec cols 54-64。行数は prod バケット実測カウント `[実測]`。

| 区画（ctx×pass×dev） | 仮説 kernel | 実測（branch・shape） | 判定 |
|---|---|---|---|
| short × decode × B60 | DPAS-Xe2 dense | Xe2(DPAS) sp=0 q=1 full n_kv（x1007） | **確定** |
| short × decode × A770 | DPAS-sg8 dense | sg8 sp=0 q=1 full n_kv（x1007） | **確定** |
| short × verify × B60 | DPAS-Xe2 dense | Xe2(DPAS) sp=0 q=4 full n_kv（x319） | **確定** |
| short × verify × A770 | TILE/VEC dense | TILE q=4（x319）。q=2 相当（n_kv=256）は VEC（warm/pre 側で観測） | **確定**（q 依存は注 A2） |
| 40k × decode × B60 | sparse gather→Xe2 | sparse→Xe2 sp=1 q=1 n_kv=40192 **eff=2560** cap=2051（x495） | **確定** |
| 40k × decode × A770 | sparse gather→sg8 | sparse→sg8 同（x495） | **確定** |
| 40k × verify × B60 | Xe2 dense full | Xe2(DPAS) sp=0 n_kv=**40192**（q=4 x176 + q=2 x15）cap=2051 | **確定**（n_kv 補正 A1） |
| 40k × verify × A770 | TILE/VEC full | TILE q=4 x176 + **VEC q=2 x15** | **確定**（q 依存は注 A2） |
| 108k × decode × B60 | sparse gather→Xe2 | sparse→Xe2 sp=1 q=1 n_kv=109312 eff=2560 cap=2051（x495） | **確定** |
| 108k × decode × A770 | sparse gather→sg8 | sparse→sg8 同（x495） | **確定** |
| 108k × verify × B60 | Xe2 dense full | Xe2(DPAS) sp=0 n_kv=109312 q=4 x176（+ q=1 sparse 全棄却 round x15・注 A3） | **確定** |
| 108k × verify × A770 | TILE/VEC full | TILE q=4 x176（+ sparse→sg8 q=1 x15・注 A3） | **確定** |

補助行（round 内・12 区画外）`[実測]`:
- **prefill（プロンプト処理）**: branch 6 = MKL(ONEDNN) dense・n_kv chunk 2048→最大 109312・q=2048（full 読み）。fit<32（≤108k）で sparse 不発（仮説通り）。端 ubatch（label=prefill・q=2・n_kv=256）は VEC/Xe2 dense に着地（round 窓外・pre バケット）。
- **decode 腕の in-round dense tail 16 行**: q=4 full n_kv dense（prefill-tail ubatch・S8-03 補正1 同級）。1 round 分。prod テーブルから除外（§c に追加量として明示開示）。
- **drafter FA（B60 verify のみ・digest 478863865c4e）**: TILE dense n_kv=2304（x11/x10）— QSA 外（cap=0）。FA 皿とは別皿（D 皿）であり本表の読み量には含めない。

注 A1（仮説→実測の値補正）: fa_dispatch §2 の 40k n_kv 想定 39,727 → **実測 40192**（256 アラインのパディング）`[実測]`。108k は想定 109,158 → 実測 **109312**（同じく 256 アライン）で読み量算術は実測値を正本とする。
注 A2（A770 verify の q 依存・S8-03 補正2 の再確認）: q=4 → TILE(9)。q=2 → VEC(8)（40k で実測 x15）。q=1 → decode 側 dispatch に落ちる（注 A3）。同じ「verify」でも q と n_kv で kernel が切り替わるため、S8-06 の案設計は q 全帯（1〜4）での dispatch を再確認すること。
注 A3（MEASURED-CORRECTION-2 の再計数確認）: 108k verify で **q=1 の sparse 発火が 15 行**（digest 2 系列に分散・完全棄却 round の 16 FA 呼び出しのうち窓端 1 行を除く 15 行が窓内）`[実測]`。dispatch は q_rows のみで鍵を見るため、verify round でも全棄却（q=1）なら decode 側 sparse（gather 2560 行・sp=1・branch 1/2）が発火する。40k verify では q=1 round が発生せず sparse 0 行 `[実測]`（n_kv=40192 ≥ 5120 なので仮に q=1 が出れば発火する位置にある）。

異常検査（R1 裁定・CR carry C1 の式で全ファイル再計数 `[実測]`）:
FA 行 10,635 行中 `fa_anom≠0` **0**、非 FA 行の anom∉{0,16} **0**、sparse∧branch∉{1,2} **0**、dense∧branch∉{4,5,6,8,9} **0**。

形状 digest（carry C3: in-bin 使用限定の趣旨は不変。MEASURED-CORRECTION 確認）: 本番 FA は **1 組でなく 2 系列が FA 層で交互**（B60: 1eb5c447…/496657d3…、A770: 1eb5c447…/f6d39b26…）。両系列とも全セルで同一 branch・同一読み幅 `[実測]`（= FA 層が 2 族に異質化している発見。読み量算術には影響なし）。

---

## b. top-k 選択行数と mask 密度（文脈×pass×dev）

選択行数は D2 の分母。`fa_sel_cap`（op_param 経由の実測）と shape から `[実測]+[論理]`。
census の mask カウンタ列は L2 検証 run のみ（本番 arm では測定外・S8-03 §10）。L2 で mask は **0/−INF 構造（nonzero_finite=0・全サンプル行）** を確認済み `[実測]` → 選択 = 有限 mask 列 = n_sel。

| ctx × pass | n_kv `[実測]` | 選択行数/FA 呼び出し `[論理]`（cap 実測 2051/—） | mask 密度 = 選択/n_kv `[論理]` | 読み行数/FA 呼び出し `[実測]`（eff） | gather 内密度 = 選択/eff `[論理]` |
|---|---|---|---|---|---|
| short × decode | 768〜1024 | n_kv 全量（cap 771/1027 ≥ n_kv） | **1.000**（スパース構造 OFF） | = n_kv（dense） | — |
| short × verify | 768〜1024 | n_kv 全量 | **1.000** | = n_kv（dense） | — |
| 40k × decode | 40192 | **2051** | 0.0510 | 2560（gather） | 0.801 |
| 40k × verify | 40192 | **2051** | 0.0510 | 40192（full dense） | — |
| 108k × decode | 109312 | **2051** | 0.0188 | 2560（gather） | 0.801 |
| 108k × verify | 109312 | **2051** | 0.0188 | 109312（full dense） | — |

- dev は B60/A770 で同一（密度・読み幅は shape 由来でデバイス非依存 `[実測]`。kernel 名の違いのみ §a）。
- 短文脈は「cap ≥ n_kv で全選択 + n_kv < 5120 で gather 不発」の二重の理由でスパース機構が**構造的にオフ**（対照区画）。
- 108k verify の mask 密度 1.88%: FA は 2051 行の計算に 109,312 行分を読む構造 `[論理]`。
- 選択行数の「実測の限界」: gather の実際の書込行数（≤2051）は census 列なし。cap=2051 saturate は n_pool = ⌊n_kv/4⌋ ≥ 512 で全層成立 `[論理 FD]`。

---

## c. 論理読取 KV バイトと無駄読み倍率（D2 運用的定義）

D2 定義 `[引用 plan §D2]`: 論理読取 KV バイト = FA 呼び出しごとにカーネルが shape 上で触れる KV タイル合計
（sparse 路=選択行の和=gather 幅、dense 路=全 n_kv）。**無駄読み倍率 = 論理読取 ÷（top-k 選択行 × KV バイト/行）**。
単位: 16 FA 呼び出し/round 合計（全モデル。1664 B/行/FA 層は §0）。

| ctx × pass（prod・round あたり） | 読み行数/round `[実測]` | **論理読取 KV バイト/round** | 選択行相当バイト/round（2051×26.0 KiB） | **無駄読み倍率**（呼び出し水準） |
|---|---|---|---|---|
| short × verify（対照） | 15,514 | 24.6 MiB `[論理]` | 26.0 MiB | **1.00** |
| short × decode（対照） | 15,664 | 24.9 MiB `[論理]` | 26.0 MiB | **1.00** |
| **40k × verify** | 639,723 | **1015.2 MiB** `[実測 総和×論理単価]` | 52.1 MiB | **19.60** `[論理]` |
| **108k × verify** | 1,606,443 | **2549.3 MiB** `[実測 総和×論理単価]` | 52.1 MiB | **53.30** `[論理]` |
| 40k × decode | 39,600 | 62.8 MiB `[実測 総和×論理単価]` | 52.1 MiB | **1.248**（gather 内・0.801 の逆） |
| 108k × decode | 39,600 | 62.8 MiB `[実測 総和×論理単価]` | 52.1 MiB | **1.248** |

開示（prod 外の in-round 行）: 各 decode 腕に dense tail 16 行（q=4 full read・prefill-tail ubatch）が実在し、
集計外で **+31.9 MiB/round（40k）・+86.7 MiB/round（108k）・+0.3 MiB/round（short）** `[実測 総和×論理単価]` の相当読みがある（S8-03 補正1 同級の正直申告）。108k verify の稀疏 tail（注 A3）は prod に含済（15/191 行）。

**誤差の向き（D2 の名指し要件）**:
1. 論理読取は**トラフィックの上界の読み**（L1/L2 吸収を引いていない。「census wb ≠ 重み traffic」教訓と同根）`[引用 plan §D2]`。dense verify（1.0〜2.5 GB/round）は KV 全体が L2 を超えるため実 DRAM  trafic に近い。gather 済み decode（FA あたり全モデル 4.3 MB・デバイス按分 ≈2 MB）は gather 直後バッファが L2 に載る可能性が高く、論理は**過大評価側**。
2. 逆に**過小評価成分**: gather カーネル自身の交通（選択 ≤2051 行の散在読み + 2560 行バッファの書込・K/V/mask）は FA 呼び出しの論理バイト外。sparse 路の path 総交通は上表 +α `[論理]`。
3. 上界射程: 無駄読み倍率の削減余地は「選択行以外を読むバイト」= verify の論理読取の **98.1%（108k, 1−1/53.30）/ 94.9%（40k, 1−1/19.60）**。ただし節約の実体は §d のデバイス別 FA 皿に限定されて効く（bandwidth-bound かどうかは §e 参照）。

---

## d. デバイス別 FA 時間と片側待ち（+ S7-04 分解表のデスク再利用・突合）

FA slice wall（F 行 = FA 層スライス。idx_topk 等の co-slice を含む**上界皿**）`[実測]`。busy/gap はデバイス別（D4: 両デバイス同時進行。合計禁止。gap は host 側待ちの上限・census fprintf 代込み）。

| 腕 | dev | span med ms | busy% | gap% | F wall/round 平均 | F wall/round 中央値 | F share（span 比） |
|---|---|---|---|---|---|---|---|
| short_verify | B60 | 144.5 | 37.3 | 62.7 | 7.03 ms | 6.97 | 4.4% |
| short_verify | A770 | 144.5 | 45.3 | 54.7 | 13.95 ms | 13.98 | 8.8% |
| short_decode | B60 | 89.6 | 49.3 | 50.7 | 6.52 ms | 6.44 | 7.1% |
| short_decode | A770 | 89.6 | 40.4 | 59.6 | 8.27 ms | 8.17 | 9.0% |
| 40k_verify | B60 | 232.5 | 26.6 | 73.4 | 17.17 ms | 16.68 | 6.7% |
| 40k_verify | A770 | 232.5 | 57.9 | 42.1 | 92.23 ms | 91.45 | 35.7% |
| 40k_decode | B60 | 93.7 | 47.5 | 52.5 | 9.68 ms | 9.07 | 9.7% |
| 40k_decode | A770 | 93.7 | 43.3 | 56.7 | 13.90 ms | 10.25 | 14.0% |
| 108k_verify | B60 | 389.6 | 21.1 | **78.9** | 31.91 ms | 32.75 | 8.1% |
| **108k_verify** | **A770** | **389.7** | **68.5** | 31.5 | **213.78 ms** | 228.78 | **54.2%** |
| 108k_decode | B60 | 98.9 | 46.4 | 53.6 | 13.07 ms | 12.09 | 12.0% |
| 108k_decode | A770 | 98.9 | 45.0 | 55.0 | 20.05 ms | 12.14 | 18.3% |

**片側待ちの読み** `[実測]`: 108k verify は span（同期共通 ~390 ms/round）に対して A770 busy 68.5% / B60 busy 21.1% —— **B60 の gap 78.9% が片側待ち**（A770 律速で B60 が遊んでいる）。その A770 側の実体が FA 皿 54.2%（dense TILE の full 読み・§a）。40k verify も同型（B60 gap 73.4% / A770 F share 35.7%）。decode 腕は両デバイス balance（busy 43〜49%）で片側待ちなし。drafter 皿（D+Xres・B60 verify のみ）は FA 皿と別皿（FA slice に含まれないことを typ() で確認）。

**S7-04 分解表との突合** `[実測 S8]` vs `[引用 S7-04 §3/§4]`（同条件再走・probe L1 ON の差分検算。中央値は S7 生 census を read-only 再計数 `[実測 S7 raw]`）:

| 腕 dev | S8 平均 | S7 平均 | Δ平均 | S8 中央値 | S7 中央値 | Δ中央値 |
|---|---|---|---|---|---|---|
| 全 12 セル | — | — | **|Δ| ≤ 0.38%**（11 セル ≤0.26%） | — | — | **|Δ| ≤ 0.35%（全セル）** |
| 108k_decode A770（唯一の平均外れ） | 20.05 | 20.87 | **−3.94%** | 12.14 | 12.14 | **−0.01%** |

**S7 値との差分説明**（受理条件）: 平均ベースの F wall は decode 腕で窓内に 1 ラウンド存在する dense prefill-tail ラウンド（§a 補助行）に支配される。S7 の同セルの最大 round は **290.07 ms** `[実測 S7 raw]` で平均 20.87 ms を作り、S8 の同一クラスの round はこれより短い（typical round の中央値は **12.14 = 12.14 ms で完全一致**）。すなわち −3.94% は新規効果ではなく**単一 dense tail round の実行間ゆらぎ**（S7-04 が開示した「窓端・単発イベントは平均に出る」の同型）。全セルの中央値基準 |Δ| ≤ 0.35% は日跨ぎ・probe L1 ON 込みの期待帯（±0.1〜0.35%）に収まり、S7 分解表の数値系は再現出と確認（差分説明完了）。span・busy・round 数（20/64/12/32/12/32）も全一致 `[実測]`。

---

## e. 整合検算（D2 の裏取り: 論理バイト ÷ microbench 帯域 ≼ FA slice wall）

分子 = §c の論理バイト/round（**全モデル上界** — `-ts 6,4` のデバイス按分を掛けない、よって各デバイスの実バイト数の上限）。
分母 = F slice wall（co-slice 込み = FA 時間の上界）`[実測]`。microbench 1 MiB bucket `[引用 MB]`。

| 腕 dev | 論理 MiB/round | F wall ms | 必要読取レート | microbench 帯域 | 判定（≼） |
|---|---|---|---|---|---|
| 40k_verify B60 | 1015.2 | 17.17 | 62.0 GB/s | 205.6 | PASS（余裕 3.3×） |
| 40k_verify A770 | 1015.2 | 92.23 | 11.5 GB/s | 183.2 | PASS（15.9×） |
| **108k_verify B60** | 2549.3 | 31.91 | **83.8 GB/s** | 205.6 | **PASS（2.45×・最狭）** |
| 108k_verify A770 | 2549.3 | 213.78 | 12.5 GB/s | 183.2 | PASS（14.7×） |
| decode 全セル（40k/108k・両 dev） | 62.8 | 9.68〜20.05 | 3.3〜6.8 GB/s | 183.2/205.6 | PASS（30〜56×） |
| short 全セル | 24.6〜24.9 | 6.52〜13.95 | 1.9〜4.0 GB/s | 同上 | PASS（51〜99×） |

全セル PASS（D2 の裏取り成立）`[実測×論理]`。読み切れない矛盾（必要レート > 帯域）はなし。
**最も締まるのは B60-verify（2.45×）**: B60 の Xe2 kernel は量子化 KV を直接読むため dense FA がほぼ読み律速に近い — 対して **A770 verify は 14× の余裕**があり、dense TILE 時間は帯域でなく**カーネル側（F16 変換＋GEMM ループ）が律速**。4 案の評価は「読む量を減らす」と「読むカーネルを変える」の両軸があることを意味する（S8-06 へ）。

---

## f. 早期終了分岐の判定 — **該当なし**（数値のみで判定）

- 条件 (i)「無駄読み倍率 ≒ 1（FA が既に選択行しか読んでいない）」: gate 対象セルの実測は **verify 108k = 53.30×、40k = 19.60×**（§c）。decode のみ 1.248×（gather 実装済み・パディング/マージンのみ無駄）。→ **不成立**。
- 条件 (ii)「いかなる 4 案もゲート到達見込みなし」の実測証明: FA 皿は 108k verify span の **54.2%**（A770）、40k でも 35.7%（§d）。ゲート（108k tg ≥10%、40k ≥5%）は FA 皿の数分〜2 割未満の削減で到達圏にあり、「見込みなし」を数値で示せない。→ **不成立**。

**判定: 早期終了分岐は該当なし。S8-06 は正設計メモ（4 案比較→1 案選定）で継続する。**（判断は数値に基づいた。§c/§d の全数値は生再計数で再現可能。）

---

## g. S8-06 への引き継ぎ（数値アンカーとギャップ）

1. **靶 = verify dense 読み**: 108k verify 論理 2549 MiB/round のうち選択行相当は 52 MiB（98% 超が未選択行の読み）`[論理]`。同じ 108k の decode sparse 皿（62.8 MiB）との対比が上界のスケール感。
2. **実測アナログ・アンカー**: 同一 ctx・同一デバイスで verify dense F 皿 213.78 ms/round vs decode sparse F 皿 20.05 ms/round `[実測]`（A770）。verify FA の読み由来コストの粗い縮小上限 ≈ **194 ms/round（span の約 50%）**。ただし q=1 と q=2-4 の kernel 差・co-slice を含む粗さ — 各案の按分に使うこと（本表は上界のみ置く）。
3. **デバイス非対称の二因子** `[実測]`: 同一論理バイトで A770/B60 の verify F wall 比 = 213.78/31.91 = **6.7×**。因子 1 = A770 には Xe2（量子化直接読み）相当が無く TILE + F16 変換になる（§a・fa_dispatch 含意 3）、因子 2 = 帯域余裕の非対称（§e: B60 2.45× vs A770 14.7×）。A770 側の読み経路そのものを触る案は 1 因子に同時に効く候補があることを意味する。
4. **既存の verify sparse 機構**: prefill 枝は設計済み・閾値 fit≥32 で n_kv ≥ **132,096**。本番 ctx は 262,144 なので 132k 超のプロンプトでは発火する位置に機構が実在する `[引用 FD]`。案①は「新規機構」でなく「閾値・形状条件の緩和」の射程があることに注意（S8-06 でどちらの読み方にするか明示すること）。
5. q 依存 dispatch（注 A2）: 案が mask 形状や q を変えると VEC/TILE/Xe2 の間や decode 側 dispatch に切り替わりうる。閾値 5120/132,096 は n_sel=2051・margin=256 の**導出値** `[引用 FD]` で、選択数を変えると閾値も動く。
6. per-deバイス byte 按分（`-ts 6,4` の head 分割幅）は census に列なし。整合検算は全モデル上界で実施済みなので検算は成立しているが、案のデバイス別節約見積りには按分仮定が必要（仮定を明記すればよい。FA 行数・読み行数はデバイス同一 `[実測]`）。
7. 実測の限界の運搬: (a) 選択行数の実際値（≤2051）は gather 実書込カウントがない（cap saturate は論理確認済）(b) gather 経路の付随交通（§c-2）は census 外 (c) F 皿は idx_topk 等 co-slice の上界皿。

---

## 付録. 再抽出コマンド

正本（全表・assert 含む）:

```bash
cd campaign/packets/logs/packet-008/S8-05 && python3 analysis/fa_reads.py; echo rc=$?   # 最終実行 rc=0・FAIL COUNT = 0
```

スポット再抽出（読み取り専用・awk）:

```bash
cd campaign/packets/logs/packet-008/S8-05
C=../S8-03/arc_evidence/census; D=../S8-04/arc_evidence/census
# 生行数（データ部）: short_verify 5717 / short_decode 17284 / k40_verify 8655 / k40_decode 13892 / k108_verify 17628 / k108_decode 22596
for f in $C/w1_short_verify_on.tsv $C/w1_short_decode_on.tsv $C/w1_k40_verify_on.tsv $C/w1_k40_decode_on.tsv $D/w2_k108_verify_on.tsv $D/w2_k108_decode_on.tsv; do echo "$(basename $f) $(($(wc -l < $f)-1))"; done
# 108k verify の q=1 sparse（注 A3）: ファイル全体で dev あたり 16 行（完全棄却 round の 16 FA 呼び出し）、うち各 dev 15 行が round 窓内:
awk -F'\t' 'NR>1 && $55==1 && $56==1 {c[$4]++} END{for(d in c) print d, c[d]}' $D/w2_k108_verify_on.tsv
# 40k/108k decode prod の gather eff=2560・sel_cap=2051（col 58/59）:
awk -F'\t' 'NR>1 && $55==1 {print $58, $59}' $D/w2_k108_decode_on.tsv | sort | uniq -c
# 40k 実測 n_kv の最大値 = 40192（注 A1・col 57・FA 行のみ col 29 n_fa>=1）:
awk -F'\t' 'NR>1 && $29>=1 {print $57}' $C/w1_k40_verify_on.tsv | sort -un | tail -1
# S7 108k decode A770 の最大 round F wall 290.07 ms（§d 差分説明）: 本スクリプト sec 2b が S7 生 census から算出。
```

census 列番（64 列スキーマ・1 始まり・ヘッダ 1 行目を除外）: 29=n_fa・54=fa_branch・55=fa_sparse・56=fa_q_rows・57=fa_n_kv・58=fa_n_kv_eff・59=fa_sel_cap・60=fa_shape_digest・61=fa_anom。
