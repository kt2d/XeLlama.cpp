# S5-02 設計メモ — XMX 取り込み（作業1）: 単一結論と作業2 の拘束条件

- 実施: 2026-12-17 / Implement（読み取りのみ・GPU なし・Arc 機非接触）
- 受理条件の正本: `.workflow_doc/10_plan.md` v1 §Task Breakdown S5-02 行（L228。設計判断 D1・D7・D8 が直接拘束）
- 状態: **起案（S5-03 の Challenge 反証を受けるまでのドラフト）**。S5-04 以降は本メモの ①〜⑧ で拘束される（D1）。
  本メモの判断はすべて workspace 側ツリー + ローカルに取得済みの upstream コミットオブジェクト
  （`e07f2c6cb` #32728 / `6e782a1e6` #32730 / `d6affb538` #31313）の読出し実測に基づく。ビルド・実行はしていない。
- 入力: packet-005 作業1（3 点）/ result-001 §2 競合マップ・§3 論点 A–E・§4 混成 arch 実測表 /
  result-004 §3 Gate2・§4（器の射程）/ premise-sheet v1 §現在の本番前提（env 8 変数・JIT 確定）
- 数値はすべて **推定明記・算術付き**（シート §進め方）。再抽出コマンドは §再抽出 に置く。

---

## ① 単一結論 — upstream xmx-compat へ寄せる（sg8 ハックは stage1 で退役）〔論点 A の決着〕

**結論（単一）**: `esimd.hpp` の 5 hunk は **upstream 側（arch 型テンプレート版）を丸ごと採用**する。
自前 sg8 ハック（`GGML_SYCL_XMX_SG8` の NT 化 + mmvq の Q4_K 専用ランチャ）は stage1 の追記コミットで**削除**し、
Xe-HPG 8-wide の意図は upstream の arch 層（`xehpg = arch<8,false>`）と per-device combo ゲートに収束させる。
すなわち **after = upstream xmx-compat、sg8 ハックとの併存は作らない**。

根拠（すべて本 step の読出し実測。fork 基点 `e89795bf7` = b12887）:

1. **局所性が確定している**。`git diff e89795bf7 HEAD -- ggml/src/ggml-sycl/esimd.hpp` = **+136/−94・16 hunk**
   （result-001 §3 論点 A の「+136/−94 実測」と一致）。差分の中身は NT パラメータ化（`xmx_load_t<W,SR,NT=XMX_ROWS>`、
   `xmx_traits_base<...,NT>`、`xmx_traits_q4_k_sg8 = xmx_traits_q45_k<false,SR,8>` エイリアス :1033）だけで、
   sg8 以外のローカル追加は esimd.hpp に無い。→「upstream 版で丸ごと置換」で失われる自前機能は sg8 そのものに限られる。
2. **sg8 の消費側は 1 箇所**。`ggml_sycl_mul_mat_vec_q_sg8`（mmvq.cpp:2184–2232・Q4_K・decode 1..8 列・long rows 限定の
   stage-1 プロトタイプ、コード内コメント「IGC acceptance on Xe1 is unverified」）で、
   呼び出し箇所は mmvq.cpp:2251 の 1 本。env `GGML_SYCL_XMX_SG8` 既定 0（ggml-sycl.cpp:465）で即 false を返す。
   **本番 env 8 変数（前提シート §現在の本番前提・2026-12-15 environ 実測）にも
   前世代 accuracy リグの env 群（result-001 §5 全腕共通）にも入っていない** = 本番・テストで一度も有効でない。
   fork 基点に sg8 参照 0（実測）= まったくローカル独自の追加。
3. **upstream の API は fork 基点の呼び出し形と互換**。#32728 は `mmvq.cpp` を触らない（stat 10 ファイルに不在）し、
   upstream e07f2c6cb の mmvq の XMX 呼び出し形（`xmx_mul_mat_ncols<Traits<...>, true>` 4 箇所・`XMX_RUN` マクロ）は
   ローカル側と同じ形（本 step で diff 実測 — 相違はローカルが Q2_K case を削っていることと sg8 追加のみ）。
   公開 traits 名（`xmx_traits_q3_k<SR>`…）と `xmx_mul_mat_ncols` は upstream 版にも同名で存在する（esimd.hpp:707–1030・:1367）。
   → 差し替え後も **mmvq の非 sg8 経路はそのまま通る**。コンパイルが切れるのは `xmx_traits_q4_k_sg8` 参照のみ。
4. **意図が同一の別実装が upstream 側にある**（result-001 §3 論点 A・§7-5 の主張を本 step で機構確認）:
   - `xmx-compat.hpp`: `arch<DpasWidth, Block2D>`、`xe2=arch<16,true>`、`xehpg=arch<8,false>`（Xe-HPG: Arc A, ARL-H）。
     `xmx::load_2d<Arch,...>` は `static_assert(Arch::block_2d)` で、2D block message の無い arch を**コンパイル時に弾く**。
   - grouped GEMM ESIMD: upstream 32728 以降も `grouped_gemm_xehpg = grouped_gemm_arch<xehpg, 16>`（NW=8・MR=16）の
     **1 TU・2 幅構造を維持**（32730 の `grouped_gemm_built()` はローカルと同型 + `|| emulated` 節。
     `GGML_SYCL_GROUPED_GEMM_ESIMD_NW` は不導入 — grep 0 実測。あれは非包含の #34190 専用）。
   - `xmx.hpp`（#31313）: combo レジストリに sg8 の joint_matrix 組み合わせ（idx4 f16 8×8×16・idx7 bf16 8×8×16）を持ち、
     `xmx_device_combos(dev)` が**デバイス毎に matrix_combinations + sub_group_sizes を実行時照合**して本拠地の幅だけで撃たせる。
     ローカルにも同型の `fg_device_combos`（fused-gemm.cpp:208–232・デバイス毎キャッシュ・INFO 行付き）が既にある。
5. **同居実測済み・争点は張り替えのみ**（result-001 §4）: `xmx-compat.hpp` は自ツリーで `icpx -fsycl -fsyntax-only` 通る。
   本番は JIT 確定（シート）なので、混成 1 ビルドで XMX が消える問題（§4 実測表 `dg2,xe2`→0）にはもともと当たらない。
   動機は速度と indexer 加速（packet 背景）で、その 8-wide 実装を二系統持たないことが本メモの核心。

**stage1 の解決手順（esimd.hpp 5 hunk + 付随）**:
- (a) `esimd.hpp`: **upstream 版採用（`git checkout --theirs` 相当の全取り込み）**。5 hunk はすべて upstream 形で確定
  （ローカル差分 = sg8 NT  refactor と一致するため、hunk 単位の混合作業は作らない）。
- (b) `mmvq.cpp` / `mmvq.hpp`: 追記ローカルコミット（stage1a の cherry-pick とは**別コミット** — `-x` の出典純度を保つ）で
  `ggml_sycl_mul_mat_vec_q_sg8` の定義・宣言・呼び出し（mmvq.cpp:2184–2232・:2251、mmvq.hpp:117–122 の宣言とコメント）を削除。
  削除専用（追加行ゼロ）なので S5-05 の「追加行 grep=削除 op 復活 0」検査と整合。
- (c) **keep**: `common.hpp` の LOCAL-ONLY extern 5（`g_ggml_sycl_fa_dpas_sg8` / `dpas_gemm` / `xmx_sg8` / `xmx_sg8_grf` /
  `fa_sg8_probe`）と ggml-sycl.cpp の env 読出し・INFO 行は**削除しない**。理由: S5-08 受理条件①が「common.hpp 和集合で
  LOCAL-ONLY 5 extern 生存」を要求する（stage3 の競合解決基準）。`g_ggml_sycl_xmx_sg8(_grf)` は consumer を失うが
  既定 0 の dead knob として無害（既知挙動変化 §⑨-a として明記: stage1 以降 `GGML_SYCL_XMX_SG8=1` は no-op。
  本番は設定しないので gate 影響ゼロ。knob 自体の退役は S5-14 以降のオーナー判断に委ねる）。
  `ggml_sycl_xmx_sg8_supports_arch` / `_enabled`（common.hpp:281–289・:387）も static inline として放置可（未使用で無害）。
- (d) `ggml-sycl.cpp` 1 hunk: result-001 §2 の方針どおり（削除済み op の隣ではなく**生存 op の隣へ追加行のみ移設**）。
  新設 3 ファイル（`xmx-compat.hpp`ほか）は upstream バイト同一（S5-04 ④）。

**代替案と棄却理由**:
- 案 W1「**自前 sg8 を保持**し、upstream arch 層の上に NT レイヤを移植する（併存）」→ **棄却**。
  同一命令群の抽象を 2 系統（int NT 引数 vs arch 型引数）永続維持することになり、esimd.hpp の 5 hunk は
  今後の forward-sync ごとに再解決（まさに packet-005 が断とうとしている争点・result-001 §7-5「争点は sg8 張り替えだけ」）。
  しかも移植量は NT→HW 呼び分けの接着層で、sg8 が生む価値（A770 8-wide GEMM）は upstream の xehpg 実体化 +
  combo ゲートが同じ目的を持つ。検証済みパス（sg8 は prototype 域で「IGC acceptance 未検証」コメント）を残す理由が薄い。
- 案 W2「**取り込みを保留してオーナー判断**（result-001 §7-10 の Jolly+owner 経路を踏襲）」→ **棄却**（D1 が更新済み）。
  packet-005 が設計メモを成果物にしたことで決定主体は Implement 起案 + Challenge 反証。スコープ衝突（非包含 #34190 領域等が
  必要と結論する場合）のみオーナー待ちだが、本メモは ② で非包含領域を必要としない担保を示す（**スコープ衝突なし**）。
- 案 W3「sg8 は削らずに既定 ON へ格上げして A770 実働させる」→ **棄却**。未検証カーネルの既定変更は正確性ゲートの
  目的に反する。A770 の 8-wide 実働は stage3 の indexer env しだれ（⑥）で opt-in・腕単位に検証する。

---

## ② 混成（B60 Xe2 16-wide / A770 Xe-HPG 8-wide）の正しさ担保の論理

層別の分化・共通の一覧。「どの層で型/arch が分化し、どこが共通か」:

| 層 | B60（BMG_G21）と A770（ACM_G10）で**分化**する点 | **共通**（1 コード） |
|---|---|---|
| L0 op スケジューリング | なし（op は tensor の居る device で実行。`-sm tensor -ts 6,4` の配置が決める） | ggml backend 共通 |
| L1 ビルド | なし。**JIT**（`GGML_SYCL_DEVICE_ARCH` 未指定・シート確定・S5-01 configure 実測）なので 8 combo・両幅が全部残り、AOT の XMX キル（result-001 §4 表）に当たらない | ビルド設定（p005base/s1/s2/s3 すべて JIT） |
| L2 デバイス能力ゲート（**核心**） | 実行時に**各 device が自分の combo を own list で宣言**し、`xmx_device_combos`（stage3〜。baseline では `fg_device_combos`）が matrix_combinations + sub_group_sizes を per-device キャッシュ照合。撃つ側は「その device が持った bit」だけを使う（`GGML_SYCL_XMX_GATHER_SHAPES` マスクは既定 0xff）。**幅は device の宣言に従い、コンパイル時の device 選択は存在しない** | ゲート機構そのもの（両世代で同型。stage3 で xmx.hpp へ移設＋エミュレーション bit 追加） |
| L3 カーネルの arch 実体化 | stage1〜: `HW` 型で dpas 幅・2D block 有無・MR が連動（xe2: NW16/MR32/2D 有、xehpg: NW8/MR16/1D row read・`load_2d` static_assert で 2D を物理 불가に）。mmvq XMX（`xmx_mul_mat_ncols`）は Xe2 16-wide 専用（両世代。`ggml_sycl_xmx_supports_arch` は BMG/LNL のみ — 32728〜31313 で不変） | `xmx-compat.hpp` API の上は全 kernel が arch 非依存の同一ソース |
| L4 型（operand） | なし（幅と型は直交）。combo の型選択は `xmx_rank` が src1 型・精度要求・device の持つ tile から選ぶ。f16(mant 10)/bf16(mant 7)/tf32 は別 bit（TYPES）で腕を切れる | f32 蓄積・dequant/pack のホスト側 |
| L5 op 側の選択 | indexer XMX 経路は `GGML_SYCL_LIGHTNING_INDEXER`×`_XMX_TYPES`×`_XMX_SHAPES`（stage3・既定 OFF） | 非 XMX フォールバック（mmvq/dmmv/library GEMM・変換）は全 stage 共通 |
| L6 FA（attention） | **本番 `GGML_SYCL_FA_DPAS_SG8=1` の sg8 DPAS 本体は ACM arch 実行で今日（baseline）既に A770 で有効**（fattn-dpas.cpp の arch predicate 実測）。3 PR はいずれも `fattn-*` を触らない（stat 実測）→ FA は stage 不変の共通層 | fattn 一式 |
| L7 エミュレーション | debug-only（`GGML_SYCL_XMX_EMULATION` コンパイルオプション既定 off。`GGML_SYCL_XMX_EMULATED_HW` は非 emu ビルドでは警告して無効化 — 32728 の env ガード実測）。**本番ビルドでは無効確定** | env ガード |

**「両方の正しさ」の担保構造**:
- **静的**: 幅の真実源は arch 型 1 箇所。device を選んで 1 幅に焼き込む箇所は作らない（#34190 の 1 TU 1 幅化は
  非包含のまま正しい — 1 TU に NW8/16 が併存していても正しさには十分で、画像分割は性能最適化にすぎない）。
- **実行時**: 各 device が own list でない combo は起動候補にならない（L2）。16-wide が A770 で、8-wide が B60 で
  誤発火しない構造。**これが「混成で片方が壊れる」類の主たる防壁で、stage1〜3 で strengthened はされても弱まらない**。
- **検証**: 片側だけの検証になる穴（S5-03 の指摘候補①）への回答は ⑦ の腕設計 — 本番形状 `-ts 6,4` の greedy/needle は
  B60 側 16-wide（本番既定で XMX mmvq/gather が B60 で実働）と A770 側 path を**同一 run で同時に** 검증し、
  indexer TYPES 腕（⑥）は 6,4 配置のまま**両 device にまたがって** sg16/sg8 の joint_matrix を撃つ
  （per-device の combo INFO で切り分け）。加えて正確性ゲートの出力一致はデバイス非依存の終端一致なので、
  どちらかの幅の計算が違えば content sha に出る。
- **A770 側の実行証拠**は ③ の機構（「走るはず」を「走った」に格上げする）。

---

## ③ A770 8-wide 正確性 arm の定義（D8）

**主腕**（本番形状）: S5-10/S5-11 の production-shape 腕（`-sm tensor -ts 6,4`・ctx 262144・env 8 変数・
indexer TYPES しだれを含む）+ 以下の**実行証拠 3 点セット**。`-lv 4`（既定 3 ではライブラリ INFO が TRACE 写像で
落ちる — 地図教訓 4）で取り、生ログを run ディレクトリへ保存、抽出線を `a770_evidence.txt` に切る。

- **e1 capability（load/初回コール時・device 名指し）**: stage3 ビルドでは
  `xmx_device_combos: <device 名>: XMX combinations available 0x…(emulated …)` INFO。
  baseline 腕（p005base）では同趣旨の `fg_device_combos: <device 名>: XMX dequant-GEMM combinations available 0x…, allowed 0x…`。
  **A770 行の available マスクに sg8 相当 bit（combo idx4 f16=0x10・idx7 bf16=0x80 → 期待 0x90 付近・推定）が立つこと**。
  期待値の実測確定は S5-10（本メモの bit 期待は upstream combo 表からの**推定**）。
  両 device 分の行が出ることも記録（per-device キャッシュ — 「最初の呼び出し側の判定が他deviceに流用されない」ことの実働確認）。
- **e2 選択（combo 名）**: combo 選択 INFO に **`sg8` を含む combo 名**（例 `f16xf16 8x8x16 sg8`）が 1 回以上出ることを確認
  （fg_pick_combo 系は「distinct decision を 1 回」ログ。ログは device 名を含まないので、e2 単独では device を名指ししない —
  e1+A770 の実行事実（下）と組にして名指しする）。
- **e3 実働（配置と op の対応）**: llama の層配置ログ（`-lv 4`）で indexer 付き full-attention 層が A770（SYCL1）に
  配置されていること（`-ts 6,4`）を確認。ggml は tensor の居る device で op を実行するので、
  **当該層の indexer op が A770 で走る = e1 の available に応じて 8-wide combo が A770 で選ばれる**。
  追加の強い線として、indexer TYPES 腕の on/off で **A770 側の GPU 使用量/時間が動くこと**を guards 窓のサンプルで併記
  （intel_gpu_top 等の host 側観測が使いにくければ e1/e3 の組合せまでで可 — S5-13 の反証に備え射程を正直に書く）。

**代替腕（device 寄せ）— e1/e3 が取れなかった場合のみ**（D8。精度比較は同形状 baseline 腕と対で行う）:

容量算術（すべて**推定**。根拠数値は括弧）:
- A770 実効 VRAM 16 GB。モデル 16.67 GB(decimal) = 16.67e9 / 2^30 = **15.52 GiB**（シート §現在の本番前提）。
- 本番 `-ts 6,4`: A770 重み = 4/10 × 15.52 = **6.21 GiB**。KV 全量（名目 26.0 KiB/token × 262144 = 6,815,744 KiB
  = 6656 MiB = **6.50 GiB**・result-004 の物理実測 6,656.00 MiB と一致）× 4/10 ≈ **2.60 GiB**。
  reserve/ compute buffer/L0 (~62 MB) + ctx 次元中間は A770 分のみ・前世代 B60 全量値より小さいので **+2 GiB ±1（推定）**
  → A770 合計 ≈ **10.8 GiB < 16 ✓**（主腕は配置側は成立）。
- 262k での寄せ上限: `-ts 3,7` でも A770 = 0.7×15.52 + 0.7×6.50 + 2 = 10.86 + 4.55 + 2 = **17.4 GiB > 16 ✗**。
  `-ts 2,8` は 12.42 + 5.33 = 17.75 GiB + 2 で以前提納不可。**262k のままの device 寄せは不成立**。
- 代替腕の成立形状（**推定**）: `-c 65536 -ts 3,7` — KV = 65536 × 26 KiB = 1.63 GiB、A770 = 0.7×15.52 + 0.7×1.63 + 2
  = 10.86 + 1.14 + 2 = **≈ 14.0 GiB < 16 ✓**（余白 ~2 GiB。余裕を持たせるなら `-ts 4,6`: 9.31 + 0.98 + 2 = 12.3 GiB）。
  ctx 65536 は needle 3 腕（最長 ~34k tok・result-001 §5）を内包。この腕は形状逸脱なので conditions に名指しし、
  **同一逸脱形状の baseline 腕との greedy/needle 一致**として読む（本番形状ゲート3 とは別建ての診断腕）。
- 代替腕でも e1（A770 行）と e3（配置ログ）は必須のまま — 「A770 腕」を名乗る条件は「8-wide が A770 で走った証拠」であり、
  証拠なしで PASS とは書かない（D8・R4）。

**スコープ宣言**: 以上の主腕＋代替腕で担保するのは「indexer/grouped 系 8-wide XMX と FA sg8 が A770 で正しく走ること」。
mmvq 8-wide XMX は ① で退役するため射程から**意図的に除外**（退役したパスの A770 腕は不要）。

---

## ④ 論点 B（#31313 `fused-gemm.*` 5 hunk）の JIT 下での扱い — combo 機構は「移設」、集合は不変

**結論**: `fused-gemm.cpp` / `fused-gemm.hpp` の競合 hunk（3+2）は **upstream 側（`xmx.hpp` 置換）を採用**する。
combo 機構は**消えない**（upstream が自分たちの `xmx.hpp` に同型で移設）。JIT ビルドでは
**ビルドされる combo 集合は baseline と同一（8 combo 全部）** で、振る舞い差はゼロを狙う。根拠:

1. ローカルの絞り込みは `fg_listed()`（GGML_SYCL_XMX_AOT_SG 時のみ発火・fused-gemm.cpp:133–137）と
   `fg_built()`（FG_AOT_SG 時・fused-gemm.hpp:34–40、FG_AOT_SG は `__SYCL_DEVICE_ONLY__` + `__SYCL_TARGET_INTEL_GPU_*` で
   定義 = **spir64_gen/AOT ビルド専用**）。JIT では両方とも未定義 → `≡ true`（全 combo 保持）— コード実測。
2. upstream 側にも AOT SG 固定運用は**存在する**（論点 B の「未確認」を解消）: `xmx.hpp` の `xmx_listed<SG>()` が
   同じ `GGML_SYCL_XMX_AOT_SG`（CMake が AOT のときだけ定義 — ローカル CMakeLists.txt:304 と同じ変数）を見て
   他 sub-group を弾き、`FG_AOT_SG` は `XMX_AOT_SG` のエイリアスとして維持（d6affb538 fused-gemm.hpp 実測）。
   JIT ではこちらも未定義で全保持 — **1 と同じ意味論**。combo 定義（XMX_N_COMBOS=8・idx0–7 の型×tile×SG 表）は
   ローカルの `fg_visit_combo` と**同一の 8 個**（コメントまで一致・fused-gemm.cpp:147–157 vs xmx.hpp:126–136 実測）。
3. 置換で**増えるもの**: 実行時の per-device capability クエリ（`xmx_device_combos` — ② L2 の up グレード）と
   emulated arch bit（既定 off）。JIT のビルド集合は変わらない。upstream 自身のコメントがこれを明言している
   （xmx.hpp:131–136 実測: *"A JIT build keeps them all, but each combination lands in its own device image
   (joint_matrix is an optional kernel feature) and only a combination the device reports is launched"*）。
4. **実測根拠（S5-08 の evidence として固定）**:
   - configure 実測: `GGML_SYCL_DEVICE_ARCH=[<unset>]`（S5-01 前例の記録様式）で JIT 確定。ビルドログに
     `GGML_SYCL_XMX_AOT_SG` を持つコンパイルコマンドが 0 本（`grep -c 'XMX_AOT_SG'` on build log = 0 期待）。
   - nm: stage3 tip で combo インスタンス由来シンボル（`xmx_visit_combo`/`grouped_gemm_esimd` テンプレート実体・
     `sg8`/`NW` を含む demangle 名）が baseline と**同数帯で生存**。stage2 の nm（S5-06 ⑤ NW=8/16 サバイバル）と
     対で記録。数える対象名は S5-08 で baseline 側に先に同じ grep を通してから stage3 と突合する。
5. `common.hpp` の和集合（LOCAL-ONLY 5 extern 生存）は ①(c) の方針のまま。`ggml-sycl.cpp` 3 hunk は削除側優先（result-001 §2）。

---

## ⑤ #32730 `fused-gemm-esimd.cpp` 3 hunk の扱いと論点 C 同源性の決着

**結論**: 3 hunk の解決後形は **「1 TU に NW=16 と 8 を併存（32730 の upstream 形）」**。
`GGML_SYCL_GROUPED_GEMM_ESIMD_NW`（arch 毎 1 TU 1 幅・`fused-gemm-esimd-xe2.cpp` 分割）への**誤同期を禁止**する
— これは #34190 専用の変更で、32730 の時点の upstream 自体に入っていない（32730 ファイルで grep 0・本 step 実測）。
すなわち論点 C の「upstream 側に揃えると A770 grouped GEMM が消える」は #34190 を持込まない限り発火せず、
**A770（xehpg NW=8 MR=16）実体化の保持は #34190 非包含と同内容の結論で決着**する。

hunk 別方針（upstream 32730 の当該領域は本 step で全文読出）:
- `grouped_gemm_arch` / `grouped_gemm_built()` 領域: **upstream 形**（`|| ggml_sycl_xmx::emulated` 節が増えるだけ。
  JIT では `#else return true` 経路で baseline と同値）。
- `GROUPED_GEMM_ESIMD_INSTANCE` マクロ（`{half,bf16} × NW{16,8}` の 4 行形は local/upstream で**同型**）:
  マクロ形は upstream。**フォーマット一覧は削除側優先** — upstream が追加する削除型（Q4_1/Q5_0/Q5_1/Q1_0/Q2_0
  など論点 D の 14 型に含まれるもの）の INSTANCE 行は落とす。**生存側の追加フォーマット、特に Q4_0 は採用**
  （Q4_0 は KV 型であり生存 12 型に含まれる・result-001 論点 D）。ローカル既存の 10 フォーマット
  （q8_0/iq4_nl/iq4_xs/iq3_s/iq3_xxs/q3_K/q2_K/q6_K/q5_K/q4_K）は既存のまま消さない（struct 自体は生存しており
  削除側の指示は「upstream が足す復活行に適用」、既存の再削除はしない＝シート §ブランチ構成）。
- テスト/convert/mmvq の IQ 系 hunk: 削除側優先で機械的（S5-06 受理条件①「14 削除型の復活 0」）。
- CodeReview（S5-07）向け checklist: ②「per-arch 1 TU 化に寄っていない」（grep `_ESIMD_NW` = 0）、
  ③「生存経路が本番型を含む」= nm の実体化サバイバルで **Q4_K・Q8_0（重み）と Q4_0（KV・stage2 で追加採用）の
  NW=8/NW=16 両方**を名指し確認。R3 の検出（nm/実体化生存）はこの 1 行が本体。

---

## ⑥ env しだれ（D7 の既定に対する評価）

**結論: D7 既定のままとする** — 入口 `GGML_SYCL_LIGHTNING_INDEXER=1` × `GGML_SYCL_LIGHTNING_INDEXER_XMX_TYPES` を
**1 → 2 → 4 → 7** の順で、各段まず accuracy（greedy + needle 3 腕・異常帯含む）通過後に次へ。
`GGML_SYCL_LIGHTNING_INDEXER_XMX_SHAPES` は既定 0xff（全 shape）で固定（腕にしない）。ある TYPES で top-k ずれ →
その腕で止めて報告（packet 停止条件）、以降の TYPES へ進まない（D7）。

縮小不採用の根拠:
1. **S5-14 の受理条件が「採用/不採用を stage・TYPES 単位で書く」ことを要求**する。TYPES 2/4 の実測なしの採用宣言は
   推論になる。各 TYPES 腕は accuracy（~12.5 分・推定）＋通過時のみ replay（1 走 ≈ TOTAL_SESSION 719.5 s ≈ 12 分・
   推定〔result-004 の replay2 24m53s ÷ 2〕）。
2. **型クラスの分解能**: f16 mant 10 / bf16 mant 7（xmx_elem の mant 実測）。ずれは型クラスで出方が違う可能性が高く、
   1（F32）→ 2（F16）→ 4（BF16）→ 7（全部）は「どの型が効いたか」を直接名指しできる。特に TYPES=1（F32）は
   upstream 语义で dequant-GEMM の XMX を落として f32 に保つ（common.hpp コメント実測）ので、
   **#31313 の VEC/統合変更自体の正確性**（XMX 変更に切り離した indexer on の効果）の統制腕を兼ねる。
3. 拡張不採用: SHAPES 腕の追加は window を増やす割に gate が要求していない（shapes は top-k の別軸で、
   types の方が operand 精度＝正確性ゲートの本命）。必要が出れば S5-13 の「判定を動かしうる追加計測」に回す。

副次的効果（② と接続）: TYPES 2 以上の腕は 6,4 配置のまま B60 で sg16・A770 で sg8 を**同時**に選択しうる
（device combo が許す範囲で）ので、1 本の env 腕が両幅の正しさを運ぶ。

---

## ⑦ 測定しだれ（S5-10/S5-11 の腕表。D5: 2 窓まで・腕の増加可・窓の分散不可）

全 arm 共通: guards 実測（本番 llama-server inactive・L0 基線 ~62 MB・閾値 1 GiB。稼働検出なら**起動せず停止報告**・R1）/
env 8 変数（SPARSE_FA=1・FA_DPAS_SG8=1・SPARSE_FA_PREFILL=32・FA_ONEDNN=0・DPAS_GEMM=0・SLOTS_DEBUG=1・
DFLASH_DEV=0・ZES_ENABLE_SYSMAN=1）/ 本番形状（Q4_K_M + DFlash ownhead・`-ctk q8_0 -ctv q4_0`・`-sm tensor -ts 6,4`・
`-b 4096 -ub 2048`・`-np 1`・ctx 262144・checkpoints・DFlash 3/256）/ 条件ヘッダ（bin 身元＝`--version` + libllama.so sha）/
replay 入口は `bash orch_p004_replay.sh replay2` のみ。**accuracy の正本は greedy content sha 一致（requests.jsonl 由来）
+ needle 3 腕（needle-early-short ~4k・needle-late-long ~34k・異常帯=needle 先頭 8192 内 ∧ 総量 >28,672）**。

**窓 A（S5-10・accuracy both-arms + baseline replay）**:

| arm | bin | 内容 | 判定役 |
|---|---|---|---|
| A1 | `p005base`（build 12976@`d957b22e2`・libllama.so sha `2e06be6a…daa13`＝S5-01 受け渡し値） | greedy + needle 3 腕 | 基準腕（gate・以後の sha 基準） |
| A2 | stage1 tip（`p005s1`・bin 身元は S5-04 記録） | greedy + needle 3 腕 | 中間Localization（esimd.hpp 張り替えが B60 本番 XMX 実働パスを書き換えるため保険でなく必須） |
| A3 | stage2 tip（`p005s2`） | greedy + needle 3 腕 | 中間Localization（32730 の大改写〔単ファイル +827 行 stat 実測〕） |
| A4 | stage3 tip（`p005s3`・env は production のまま=INDEXER 未設定） | greedy + needle 3 腕 | gate（after）+ **opt-in 既定 OFF の挙動_level_裏付け**（A1 と一致＝env 未設定で baseline 同経路。S5-08③ のソース突合と対にする） |
| A5 | `p005base` | `replay2`（TOTAL_SESSION n=4 ×2・条件ヘッダ・raw） | gate（session 総時間の baseline 側） |

A1–A4 の greedy が A1 に一致しなければ**その腕で停止条件（止めて報告）**。窓 A 推定所要 ≈ **85–100 分（推定。算術:
guards ~2 + accuracy 4 腕 × 10–15 分 + replay2 実測 24.9 分 + load/合間。plan の 55–75 分は腕 2 本想定の値で、
Localization 2 本増により +20–30 分）**。最長無音 ~7 分（step0 62k pp 351.3 s 前例・needle pp 2–4 分）。

**窓 B（S5-11・after replay + indexer env 腕。窓 A の後・直列）**:

| arm | bin | 内容 | 判定役 |
|---|---|---|---|
| B1 | `p005s3`（env production のまま） | `replay2` ×2 → A5 と D3 則比較（閾値 +2.0%・単一ペア fail はペア再測 1 回・2 ペア中央値で最終） | gate（session 総時間） |
| B2–B5 | `p005s3` × TYPES ∈ {1,2,4,7} | 各: greedy + needle 3 腕（env +`LIGHTNING_INDEXER=1` +TYPES）→ 通過時のみ `replay2` の 1 走相当で A5 と比較（D3 則）| per-TYPES 採用判定（S5-14 が TYPES 単位で書く）。**TYPES/SHAPES env と bin 身元を全 conditions に** |
| B6 | 証拠収集 | A4 と B2–B5 の `-lv 4` ログから ③ e1/e2/e3 を抽出（`a770_evidence.txt`＋生ログ所在） | S5-12⑤（証拠なしは gate1 fail 扱い） |
| B7 | （条件付き）代替腕 pair | e1/e3 欠測時のみ: `-c 65536 -ts 3,7` の after × baseline の greedy + needle（③ の算術） | A770 8-wide の代替証拠 |

窓 B 推定所要 ≈ **25 + 4×(12.5+12.5) = 最大 ~125 分（推定）**、 drifted 腕が出ればそこで短縮。B7 発動時 +~25 分。
plan の 40–80 分は楽観側なので着手時実測で更新する（plan 明記「Implement は着手時に実測で更新」）。

**中間段の replay を回さない理由**: session 総時間ゲートは packet の after 定義（stage3 tip）と baseline の差で判定するもの。
中間段の時間差はLocalization に不要（精度 локализа only）。D5 の「第 3 の窓を作らない」に厳密に従う。

---

## ⑧ cherry-pick 手順（stage1→2→3。作業場と入出手配）

- **作業場**: Arc 機 nest clone `.packet002/repo` の **`p005-xmx`**（S5-01 で `d957b22e2` から切断済）。
  製品 commit はここだけ・**merge しない**（D6）。共有ツリー `/mnt/nvme/XeLlama.cpp` で git を動かさない（常規）。
  ビルドディレクトリは `p005s1` / `p005s2` / `p005s3`（新規。`p005base` 既存資産非書）。
- **入力オブジェクト入手**: 3 コミットはローカルに完全な親を含むことは workspace 側で実測済（`git cat-file -e <sha>^` ✓）。
  nest clone 側は**コミット指定 fetch** を主経路とする（前例: result-001 は Arc から GitHub 直接 fetch 実測あり。
  branch 先頭の深追い不要 — cherry-pick が必要なのは commit と commit^ のツリーだけなので）:
  ```sh
  git fetch --depth=2 https://github.com/ggml-org/llama.cpp <full-sha>:refs/research/p005-<pr>
  git cherry-pick -x <full-sha>       # D6: -x で出典を残す
  ```
  適用順 `e07f2c6cb` → `6e782a1e6` → `d6affb538`（result-001 §1 依存の実測）。深さ算術: branch 先頭からの
  depth=400 fetch は 2026-12-17 時点で `e07f2c6cb`（12-06 マージ）をこぼすリスクがある（llama.cpp のマージ速度 ~40 件/日・
  推定 → 11 日で ~440 コミット。境界際）なので **per-sha depth=2 を採用**。予備経路: Arc がネットワーク不可なら
  workspace で `git fetch --deepen` した上で bundle 化（prerequisite 込み）→ scp（S5-01 の bundle 手順の類推）。
  完了後 `refs/research/p005-*` は削除（result-001 の scratch 後始末前例・残すかは S5-14 で開示）。
- **衝突解決の基準（削除維持の適用箇所を含む）**:

  | stage | ファイル | 方針 |
  |---|---|---|
  | 1 | `esimd.hpp` 5 hunk | upstream 全取り（①） |
  | 1 | `ggml-sycl.cpp` 1 hunk | 削除側優先。追加行は生存 op の隣へ移設（result-001 §2 #32728 行） |
  | 1 | 新設 `xmx-compat.hpp` | そのまま（バイト同一証拠 S5-04④） |
  | 1 | `mmvq.{cpp,hpp}` | cherry-pick **別コミット**で sg8 ランチャ削除（①(b)・追加行ゼロ） |
  | 2 | `convert.cpp` / `mmvq.cpp` / `tests/test-backend-ops.cpp` の IQ 系 | 削除側優先（**14 削除型の復活 0**） |
  | 2 | `fused-gemm-esimd.cpp` 3 hunk | ⑤（1 TU 2 幅維持・削除型の INSTANCE 行のみ落とす・Q4_0 採用） |
  | 2 | 新設 `layout.hpp` ほか 10 ファイル | そのまま |
  | 3 | `common.hpp` 1 hunk | **和集合**（LOCAL-ONLY 5 extern 生存 + upstream 追加行） |
  | 3 | `fused-gemm.{cpp,hpp}` 5 hunk | upstream 側（xmx.hpp 移設。④） |
  | 3 | 新設 `xmx.hpp` / `lightning-indexer.cpp` 追記 | そのまま（include 鎖 `xmx.hpp`→`xmx-compat.hpp`/`layout.hpp` 生存確認 S5-08④） |
  | 3 | `ggml-sycl.cpp` 3 hunk・`docs/backend/SYCL.md` 1 hunk | 削除側優先／軽微 |

- **各 stage の出口**: フルビルド exit 0（JIT・`LLAMA_BUILD_SERVER=ON`・`set +u` guard）→ bin 身元記録
  （`--version` + libllama.so sha）→ nm/削除復活 grep（S5-04⑤/S5-06⑤/S5-08③⑤）→ CodeReview（S5-05/07/09）。
- **非包含の機械確認（D9）**: stage3 後のツリーで `fused-gemm-esimd-xe2.cpp` 不在・`GGML_SYCL_GROUPED_GEMM_ESIMD_NW` 0 件・
  W8 系追加 0 を grep で確認（S5-08⑤・S5-09③）。
- **ベースに含まれるもの（前提更新）**: ベース `d957b22e2` には packet-004 のログ patch
  （env `LLAMA_RESERVE_TENSOR_LOG`・既定 OFF・非空でのみ有効）がマージ済み。3 PR の触るファイル群
  （ggml-sycl 配下・tests・docs）と非交差なので cherry-pick と相互作用しない（ファイル一覧突合済み）。

---

## ⑨ スコープ衝突の申告・既知の挙動変化・残す想定外

- **スコープ衝突の申告: なし**。①②⑤ の結論はいずれも非包含領域（#34190 の arch 毎 1 TU 分割・W8 展開）への
  依存を必要としない（混成の正しさは per-device combo ゲートと 1 TU 2 幅併存で担保され、#34190 は性能最適化）。
  したがって D1 のオーナー待ちには転じない。
- 既知の挙動変化 (a): `GGML_SYCL_XMX_SG8=1` は stage1 以降 no-op（①(c)）。本番 env 8 変数に含まれず、
  accuracy リグの env 群にも無い（実測）のでゲート影響ゼロ。knob の正式退役は S5-14 以降。
- 想定外が起きたときの退路: stage1 のフルビルドが esimd.hpp 張替りの思わぬ連動（例: mmvq 以外の include 元）で
  通らない場合は**その段階で止めて報告**（仮解決で作らない — result-001 §4「未実施」の理由と同様、
  実在しないツリーを測らない）。S5-04 の受理条件はビルド exit 0 を要求するので、不通は不通で証跡が残る。

## ⑩ S5-03（Challenge 反証）への引き継ぎ — 自前の弱点申告

1. e1 の期待マスク 0x90 は**推定**（実 device の matrix_combinations は S5-10 でしか出ない）。A770 が 0x0 を返した場合の
   読み（「8-wide XMX の元からの不在」＝前提ドリフト疑い vs「indexer 型が合わないだけ」）の分岐は十分か。
2. e2 の combo 名 INFO は device 名を含まない。e1+e3 との組での device 名指しが「推論時実行」の証明として強すぎる主張でないか。
3. sg8 mmvq 退役は「検証されていなかったパスを捨てる」判断。A770 の decode（1–8 列）で mmvq 非 XMX 経路が
   速度的に不利になる仮説への反証は本メモにない（速度ゲートは session 総時間なので窓 B で間接に検出される）。
4. TYPES=1（F32）の「XMX dequant-GEMM を落とす」语义は upstream コメント由来。indexer 経路での実際の効きは
   lightning-indexer.cpp の読解を S5-03 側で再確認してほしい（本メモは TYPES=1 を統制腕として使うので、
   誤読なら ⑥ の順序の読みだけ変わる）。
5. 代替腕 `-c 65536 -ts 3,7` の +2 GiB ±1（reserve 側）推定が荒い。破綻するなら `-ts 4,6` へ退避する判断順で足りるか。

---

## 再抽出（本メモの主な実測。すべて workspace 読み取り・決定論的）

```bash
# ①-1 local esimd.hpp delta = +136/−94・16 hunk
git diff --numstat e89795bf7 HEAD -- ggml/src/ggml-sycl/esimd.hpp
git diff e89795bf7 HEAD -- ggml/src/ggml-sycl/esimd.hpp | grep -c '^@@'          # 16
# ①-2 sg8 の唯一の consumer と its 定義
grep -n 'mul_mat_vec_q_sg8' ggml/src/ggml-sycl/mmvq.cpp ggml/src/ggml-sycl/mmvq.hpp
grep -n 'xmx_traits_q4_k_sg8' ggml/src/ggml-sycl/esimd.hpp ggml/src/ggml-sycl/mmvq.cpp
grep -n 'GGML_SYCL_XMX_SG8' ggml/src/ggml-sycl/ggml-sycl.cpp | head -4           # 既定 0（:465）
# ①-3 fork 基点に sg8 ゼロ
git show e89795bf7:ggml/src/ggml-sycl/mmvq.cpp | grep -c sg8                      # 0
git show e89795bf7:ggml/src/ggml-sycl/common.hpp | grep -c xmx_sg8                # 0
# ①-4 upstream mmvq の呼び出し形同一（XMX_RUN 本体と同型・xmx_mul_mat_ncols のテンプレート引数 4 箇所）
diff <(git show e07f2c6cb:ggml/src/ggml-sycl/mmvq.cpp | grep 'xmx_mul_mat_ncols<' | grep -v sg8 | grep -o 'xmx_mul_mat_ncols<.*') \
     <(grep 'xmx_mul_mat_ncols<' ggml/src/ggml-sycl/mmvq.cpp | grep -v sg8 | grep -o 'xmx_mul_mat_ncols<.*')
#   → 差分なし（sg8 の 1 行を除く。上流の 4 形はそのまま local に在在）
# ② xmx-compat arch 定義と static_assert
git show e07f2c6cb:ggml/src/ggml-sycl/xmx-compat.hpp | grep -n 'using xe2\|using xehpg\|static_assert(Arch::block_2d'
# ② per-device ゲート（baseline 側と upstream 側）
sed -n '206,232p' ggml/src/ggml-sycl/fused-gemm.cpp
git show d6affb538:ggml/src/ggml-sycl/xmx.hpp | grep -n 'xmx_device_combos\|XMX combinations available'
# ④ combo 8 個一致・AOT SG 維持
sed -n '147,157p' ggml/src/ggml-sycl/fused-gemm.cpp
git show d6affb538:ggml/src/ggml-sycl/xmx.hpp | sed -n '118,131p'    # ③ の sg8 bit（idx4 f16・idx7 bf16）根拠表
git show d6affb538:ggml/src/ggml-sycl/fused-gemm.hpp | grep -n 'FG_AOT_SG\|XMX_AOT_SG'
# ⑤ 32730 に NW マクロなし・grouped_gemm_built 同型・xehpg MR=16
git show 6e782a1e6:ggml/src/ggml-sycl/fused-gemm-esimd.cpp | grep -c 'GROUPED_GEMM_ESIMD_NW'   # 0
git show 6e782a1e6:ggml/src/ggml-sycl/fused-gemm-esimd.cpp | grep -n 'grouped_gemm_built\|grouped_gemm_xehpg\|NW == 8 || NW == 16'
# ⑥ env 名と既定
git show d6affb538 -- ggml/src/ggml-sycl/ggml-sycl.cpp | grep '^+.*GGML_SYCL_LIGHTNING_INDEXER'
# ③ 本番 FA sg8 の arch predicate（3 PR 非接触の層）
grep -n 'fattn_dpas_sg8_support_arch' ggml/src/ggml-sycl/fattn-dpas.cpp | head -2
# ⑧ ローカルに 3 コミットの親が存在（cherry-pick 可能。git 2.34.1 なので 1 本ずつ）
for s in e07f2c6cb 6e782a1e6 d6affb538; do git cat-file -t $s^; done   # commit ×3
```

## 既知の局限

- 本メモはビルド・GPU 実測を伴わない静的解析（step 定義どおり）。e1 のマスク値、combo INFO の実文字列、
  xehpg JIT 実体化の nm 名は S5-04 以降の実測で確定する（それぞれ「推定」と明示した箇所）。
- upstream 3 点より後のコミット（#34190 ほか）は読んでいない（非包含・結果に無関係）。
- B60 の matrix_combinations が sg8 を含まない前提の記述は upstream コードコメント由来（自前実測なし・S5-10 e1 で両 device 記録）。
