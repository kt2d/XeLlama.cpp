# S5-02 設計メモ — XMX 取り込み（作業1）: 単一結論と作業2 の拘束条件

- 実施: 2026-12-17 / Implement（読み取りのみ・GPU なし・Arc 機非接触）
- 受理条件の正本: `.workflow_doc/10_plan.md` v1 §Task Breakdown S5-02 行（L228。設計判断 D1・D7・D8 が直接拘束）
- 状態: **改訂版（2026-12-17・S5-03 の Challenge 反証 F-01〜F-12 を織り込み済み）**。S5-04 以降は本メモの ①〜⑧ で拘束される（D1）。
  単一結論（①）は反証で**支持・不変**。S5-03 原文 = `.workflow_doc/20_challenge.md` §S5-03（Row 逐語保存）・採否対応 = ⑩。
  F-01 に伴い **窓 B の env 腕は未確定**（⑦ の凍結ゲート = S5-10 A1 の `indexer_k` 型確定 ＋ オーナー判断まで）。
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
  目的に反する。stage1 後の A770 8-wide の唯一の発火口は indexer 経路だが、本番 KV 型（q8_0）では発火しない（F-01）。
  実働検証の可否は ⑦ 窓 B 凍結ゲートの分岐（診断腕のオーナー判断）に従う。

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
| L5 op 側の選択 | indexer XMX 経路は `GGML_SYCL_LIGHTNING_INDEXER`×`_XMX_TYPES`×`_XMX_SHAPES`（stage3・既定 OFF）。**発火は `k->type∈{F32,F16,BF16}` が連結条件**（`lightning-indexer.cpp:569–573`: `type_bit = k->type==F32?1:F16?2:BF16?4:0` → q8_0 は 0 で `xmx_combo=-1`）。本番 KV 型 `-ctk q8_0` では TYPES いかなっても不発火（F-01） | 非 XMX フォールバック（mmvq/dmmv/library GEMM・変換）は全 stage 共通 |
| L6 FA（attention） | **本番 `GGML_SYCL_FA_DPAS_SG8=1` の sg8 DPAS 本体は ACM arch 実行で今日（baseline）既に A770 で有効**（fattn-dpas.cpp の arch predicate 実測）。3 PR はいずれも `fattn-*` を触らない（stat 実測）→ FA は stage 不変の共通層。**R2 は静的に Low へ格上げ**（F-11: fattn は local esimd.hpp を include せず〔include 元は `mmvq.cpp:10`・`dmmv.cpp:12` の 2 箇所のみ実測〕、32728 の CMake 変更は `GGML_SYCL_XMX_EMULATION` 定義追加だけ・32730/31313 は CMake 非接触、sg8 arch 述語は LOCAL-ONLY で upstream に同名シンボル無く和集合マージ生存）。検証は S5-05 の検査 2 行として ⑧ に運用化 | fattn 一式 |
| L7 エミュレーション | debug-only（`GGML_SYCL_XMX_EMULATION` コンパイルオプション既定 off。`GGML_SYCL_XMX_EMULATED_HW` は非 emu ビルドでは警告して無効化 — 32728 の env ガード実測）。**本番ビルドでは無効確定** | env ガード |

**「両方の正しさ」の担保構造**:
- **静的**: 幅の真実源は arch 型 1 箇所。device を選んで 1 幅に焼き込む箇所は作らない（#34190 の 1 TU 1 幅化は
  非包含のまま正しい — 1 TU に NW8/16 が併存していても正しさには十分で、画像分割は性能最適化にすぎない）。
- **実行時**: 各 device が own list でない combo は起動候補にならない（L2）。16-wide が A770 で、8-wide が B60 で
  誤発火しない構造。**これが「混成で片方が壊れる」類の主たる防壁で、stage1〜3 で strengthened はされても弱まらない**。
- **検証（射程の正直化・F-02）**: 「混成 1 run で両幅の XMX を同時に検証」は**成立しない**。本番形状で
  A770 が実際に走るのは **FA sg8 DPAS（fattn-dpas の自前 DPAS。XMX とは別物・今日 baseline で既に稼働）と非 XMX
  フォールバック**であり、**A770 の XMX 実行は 0 回**（mmvq XMX は BMG/LNL 専用 for arch gate・mmvq sg8 は退役・
  dequant-GEMM は `ggml_sycl_xmx_enabled`=BMG/LNL 専用で ACM では `fg_pick_combo` 未到着・indexer XMX は q8_0 で
  不発火〔F-01〕）。よって本番形状腕が検証するのは「**B60=16-wide XMX 実働 + A770=FA sg8/フォールバック**」で、
  XMX 8-wide の実行証拠は ③ の capability 機構が indexer を試行したときに限る（その試行自体が F-01 の壁の内側）。
  判定文（S5-13/S5-14）の「混在正しさの射程」は **§⑨ の運搬文言**に書き替える。加えて正確性ゲートの出力一致は
  デバイス非依存の終端一致なので、配置された経路の計算が違えば content sha に出る。
- **A770 側の実行証拠**は ③ の機構（「走るはず」を「走った」に格上げ）— ただし F-01 により** indexer が XMX を
  試行する形（診断腕）を採らなければ原理的に取得不能**。診断腕の採否は ⑦ 窓 B 凍結ゲートでのオーナー判断。

---

## ③ A770 8-wide 正確性 arm の定義（D8）

**主腕**（本番形状）: S5-10/S5-11 の production-shape 腕（`-sm tensor -ts 6,4`・ctx 262144・env 8 変数）+ 以下の
**実行証拠 3 点セット**。`-lv 4`（既定 3 ではライブラリ INFO が TRACE 写像で落ちる — 地図教訓 4）で取り、生ログを
run ディレクトリへ保存、抽出線を `a770_evidence.txt` に切る。**F-01 の含意（S5-03）**: 本番形状のままでは e1 の
A770 行も e2 の sg8 combo 名も**出る前提がない**（indexer が XMX を試行しない）。以下 e1〜e3 は
「indexer が XMX を試行する形」（⑦ 窓 B 凍結ゲートの診断腕・オーナー判断）で初めて有効になる規格であり、
主腕（本番形状）で e1 が空になること自体は fail ではない（下表で読みを確定する）。

- **e1 capability（load/初回コール時・device 名指し・読みは 4 状態〔F-03〕）**: stage3 ビルドでは
  `xmx_device_combos: <device 名>: XMX combinations available 0x…(emulated …)` INFO。INFO は**クエリが起きれば
  例外時も必ず出る**（catch → available=0 の後にも GGML_LOG_INFO — fused-gemm.cpp:228–234 / xmx.hpp:229–245 実測）。
  baseline 側の同趣旨 INFO（**B60 行については有効**・fused-gemm.cpp:232 実文字列）は
  `fg_device_combos: <device 名>: XMX dequant-GEMM combinations available 0x…, allowed 0x…`。
  読み分け:
  1. **行が無い** = その device で XMX 経路が一度も試みられていない（capability の有無を語らない）。
     **baseline 腕の A770 行は本番形状では出ないのが普通**（dequant-GEMM の XMX 試行が ACM で起きない — F-03）。
     stage3 本番形状でも indexer 不発火のため A770 行は出ない。
  2. **0x0** = 真の capability 不在かクエリ例外（ドライバ/ランタイム起因）か**区別不能**。このときだけ
     oneAPI/ドライバ版を 1 行併記して切り分けを試みる。
  3. **部分マスク**（例: f16 sg8=0x10 のみで bf16 0x80 欠け）= 型クラスの一部分だけ 8-wide 可。
     TYPES 腕（⑥）は立っている bit の型に限定する。
  4. **フル mask**（期待は idx4 f16 0x10 + idx7 bf16 0x80 = 0x90 付近・**upstream combo 表からの推定**。
     実測確定は indexer を試行する腕で）。
  両 device 分の行が同一 run に出た場合は必ず記録（per-device キャッシュの実働確認 + e2 の前提・次項）。
- **e2 選択（combo 名）**: combo 選択 INFO に **`sg8` を含む combo 名**（書式は `f16xf16 8x8x16 sg8`・xmx.hpp:180–189
  実測）が 1 回以上出ることを確認。**device 名指しの成立条件は「同一 run のログに両 device の e1 行が揃っていること」**
  （F-04）。重複排除キーは両実装とも device hash を含む（fused-gemm.cpp:308–312・xmx.hpp:329–335 実測）ので、
  「B60 の available に sg8 bit が無く、A770 の available に sg8 bit が立つ」状況なら sg8 名の e2 行は A770 由来と
  名指せる（⑩-2 の回答: 主張は強すぎない。ただし e2 単独でも e3 単独でもなく **e1×2 が前提**）。
  S5-10/11 の抽出規程にこの前提線を 1 行書く。
- **e3 実働（配置と op の対応）**: llama の層配置ログ（`-lv 4`）で indexer 付き full-attention 層が A770（SYCL1）に
  配置されていること（`-ts 6,4`）を確認。ggml は tensor の居る device で op を実行するので、当該層の indexer op が
  A770 で走る。**ただし e3 が示すのは「A770 で indexer が走った」まで**で、XMX が撃たれたかは e1/e2 の側（F-01 の
  連結条件を通過した形での e1×2 + e2 が揃って初めて「8-wide が A770 で走った」と名指せる）。
  追加の線として、診断腕 on/off で **A770 側の GPU 使用量/時間が動くこと**を guards 窓のサンプルで併記
  （host 側観測が使いにくければ e1×2+e2+e3 の組合せまでで可 — S5-13 の反証に備え射程を正直に書く）。

**代替腕（device 寄せ）— indexer が XMX を試行する形で e1×2/e2/e3 が欠測した場合のみ**（D8・F-01 織り込みで発動条件を
限定。**本番 KV 型（q8_0）のまま寄せっても XMX は発火せず、B7 は実行証拠の救済にならない**。精度比較は同形状 baseline 腕と対で行う）:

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
  **GB/GiB 注意と pre-check（F-05）**: 上式の「16」は 16 GB 十進 ≈ **14.9 GiB** で見るのが正しく、その場合の
  `-c 65536 -ts 3,7` の余白は ~0.9 GiB で ±1（推定）reserve 誤差と同オーダー。**B7 コミット前の pre-check 1 行**:
  S5-10 A1 の load ログに既出の per-device メモリ総量/使用行で A770 の実効上限を実測確定してから発動可否を判定する
  （退避順序 3,7→4,6 はこの pre-check があれば十分 — ⑩-5 への回答。「17.4 ✗」「12.3 ✓」の判定自体はひっくり返らない）。
- 代替腕でも e1（A770 行）と e3（配置ログ）は必須のまま — 「A770 腕」を名乗る条件は「8-wide が A770 で走った証拠」であり、
  証拠なしで PASS とは書かない（D8・R4）。

**スコープ宣言（F-01/F-02 織り込み版・S5-13/S5-14 判定文への運搬文言）**: 本番形状で担保されるのは
「**B60 = 16-wide XMX 実検証／A770 = FA sg8 と非 XMX フォールバックの実検証**」であり、
「indexer/grouped 系 8-wide XMX が A770 で正しく走ること」は本番形状では**発火手段がないため検証対象外**
（実行証拠のみならず capability の INFO すら indexer 試行時にしか出ない — ③ e1 状態 1）。診断腕
（⑦ 窓 B 凍結ゲート・オーナー判断）を採った形でのみ 8-wide の実行証拠が射程に入る。不採の場合は
「A770 8-wide XMX の実行証拠は生産形状で取得不能」を判定文に名指しする。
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
  マクロ形は upstream。**突合基準は「論点 D の 14 型名リスト」ではなく「32730 が実際に足す INSTANCE 追加 14 行の実 diff」に接地する**（F-09）。32730 が `fused-gemm-esimd.cpp:1765–1778` に足す 14 行 = q4_0, q4_1, q5_0, q5_1, q1_0, q2_0, mxfp4, nvfp4, iq2_xxs, iq2_xs, iq2_s, iq1_s, iq1_m, half のうち、**落とす 12**（論点 D の 14 型リスト側の削除対象）/**採用 2 = q4_0 と half**（Q4_0 は KV 型で生存 12 型・`sycl::half` 行も採用側と明記）。**既存 10 フォーマットは保持**を checklist に名指しで残す（q8_0/iq4_nl/iq4_xs/iq3_s/**iq3_xxs**/q3_K/**q2_K**/q6_K/q5_K/q4_K）— ローカルには `block_iq3_xxs`・`block_q2_K` の実体化が既に存在する（fused-gemm-esimd.cpp:1155・:1157 実測）のに論点 D はこの両者を「自ブランチに存在しない 14 型」に数えているため、14 型名リストを機械適用するとレビュー側が既存実体化を「消すべきもの」と誤読する余地がある（追加行 grep では検出は静かに通る。混同回避のために集合を実 diff に接地する）。
- テスト/convert/mmvq の IQ 系 hunk: 削除側優先で機械的（S5-06 受理条件①「削除 op 復活 0」＝**突合基準は上流追加 14 行のうち落とす 12 の実 diff**。論点 D 名リスト単体では使わない）。
- CodeReview（S5-07）向け checklist: ②「per-arch 1 TU 化に寄っていない」（grep `_ESIMD_NW` = 0）、③「生存経路が本番型を含む」= nm の実体化サバイバルで **Q4_K・Q8_0（重み）と Q4_0（KV・stage2 で追加採用）の NW=8/NW=16 両方**を名指し確認。④「既存 10 フォーマット（iq3_xxs・q2_K 含む）が残っている」（F-09 混同検査）。R3 の検出（nm/実体化生存）はこの 1 行が本体。

---

## ⑥ env しだれ（D7 の既定に対する評価）

**結論（F-06 で语义訂正済み）: D7 は「しだれのテンプレート」として保持し、実際の腕集合は ⑦ 窓 B 凍結ゲートで確定する**。

**TYPES の语义（訂正版・正本）**: `GGML_SYCL_LIGHTNING_INDEXER_XMX_TYPES` は **k の格納型ごとの発火許可マスク**
（F32=1/F16=2/BF16=4・既定 7=全許可 — `d6affb538:common.hpp:169–177` enum 実測）。入口 env 既定 0 で opt-in 不変。
発火の連結条件（`d6affb538:lightning-indexer.cpp:569–576` 実測）: 入口 env ∧ aligned ∧ small_shape ∧
**`k->type` が F32/F16/BF16 のいずれか**（それ以外は type_bit=0 で TYPES と無関係に `xmx_combo=-1`）∧
**TYPES の対応 bit** ∧ **`n_batch>=8`** ∧ **`GGML_SYCL_DYNAMIC_PRECISION ≠ F32`** ∧ pick_combo hit。
**旧版の「TYPES=1（F32）は dequant-GEMM の XMX を落として f32 に保つ」は誤読（逆側に振れていた）として撤回**:
`k=F32` のとき TYPES=1 は XMX を**付ける**設定で、XMX を付けない統制腕になるのは k が F16/BF16 のときの
TYPES=1 だけ（F-06・⑩-4 への回答）。

含意（F-01/F-06）: k が単一期型なら 4 本のはしごのうち XMX が付くのは**高々 1 本**で、残り 3 本は
「indexer ON・非 XMX」の複製。本番 KV 型（q8_0）では 4 本すべて非 XMX。よって腕集合は凍結ゲートの結果に従う:

- **k ∈ {F32,F16,BF16}**: XMX 腕は「その型の bit を通す TYPES」1 本に確定（型名の名指しは可能。f16 mant 10 /
  bf16 mant 7 の型クラス分解能という旧版論点も、この分支で有効）。残り → **統制腕 1 本**
  （indexer ON・XMX 非付与 = #31313 の op 実装自体の正確性）に統合。
- **k = q8_0**（静的読解の既定・A1 で確定）: TYPES しだれは XMX 判別力ゼロ。**indexer ON 統制腕 1 本**
  （accuracy のみ）に縮退。S5-14 の TYPES 単位の採用/不採用は「本番形状では発火不能・観測差なし」の 1 行になる。
- 順序・停止条件はどちらの分支でも不変: 各段まず accuracy（greedy + needle 3 腕・異常帯含む）、
  top-k ずれ → その腕で止めて報告（packet 停止条件）、以降へ進まない（D7）。
  `..._XMX_SHAPES` は既定 0xff 固定（拡張不採用の判断は不変 — shapes は top-k の別軸で types が operand 精度の本命。
  必要が出れば S5-13 の「判定を動かしうる追加計測」に回す）。

（削除）~~副次的効果: TYPES 2 以上の腕が B60 sg16・A770 sg8 を同時に選択しうる~~ → **F-01 で不成立**
（本番 KV 型で indexer XMX が発火しないため、env しだれは両幅を運ばない）。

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
| A1 | `p005base`（build 12976@`d957b22e2`・libllama.so sha `2e06be6a…daa13`＝S5-01 受け渡し値） | greedy + needle 3 腕（`-lv 4`。free 証拠 2 件: `indexer_k` ノード型〔F-01 の窓 B 凍結入力〕と per-device メモリ総量/使用行〔F-05 の B7 pre-check 入力〕） | 基準腕（gate・以後の sha 基準。窓 B 凍結への入力） |
| A2 | stage1 tip（`p005s1`・bin 身元は S5-04 記録） | greedy + needle 3 腕 | 中間Localization（esimd.hpp 張り替えが B60 本番 XMX 実働パスを書き換えるため保険でなく必須） |
| A3 | stage2 tip（`p005s2`） | greedy + needle 3 腕 | 中間Localization（32730 の大改写〔単ファイル +827 行 stat 実測〕） |
| A4 | stage3 tip（`p005s3`・env は production のまま=INDEXER 未設定） | greedy + needle 3 腕 | gate（after）+ **opt-in 既定 OFF の挙動_level_裏付け**（A1 と一致＝env 未設定で baseline 同経路。S5-08③ のソース突合と対にする） |
| A5 | `p005base` | `replay2`（TOTAL_SESSION n=4 ×2・条件ヘッダ・raw） | gate（session 総時間の baseline 側） |

A1–A4 の greedy が A1 に一致しなければ**その腕で停止条件（止めて報告）**。窓 A 推定所要 ≈ **85–100 分（推定。算術:
guards ~2 + accuracy 4 腕 × 10–15 分 + replay2 実測 24.9 分 + load/合間。plan の 55–75 分は腕 2 本想定の値で、
Localization 2 本増により +20–30 分）**。最長無音 ~7 分（step0 62k pp 351.3 s 前例・needle pp 2–4 分）。

**窓 B（S5-11・after replay + indexer env 腕。窓 A の後・直列）**:

### 窓 B 凍結ゲート（F-01 織り込み・B2 以降の腕設計はここで確定する）

窓 B の env 腕と B7 は、次の 2 条件が揃って初めて凍結する（**凍結前の S5-11 着手禁止**。B1 だけゲート非依存で先行可）:

1. **indexer_k の型確定（free・追加 run なし）**: S5-10 A1 の `-lv 4` graph dump に `cb` ノード `indexer_k` の型が
   出る（`llama-memory-hybrid-idx.cpp:595–610` の view/get_rows が k->type を透過・`models/qwen35.cpp:582–598` の
   ノード名）。静的読解（`-ctk q8_0` 透過）どおりなら TYPES しだれの XMX 判別力はゼロ（⑥）。
2. **オーナー判断（保留中）**: `-ctk f16`（または f32）の診断腕 1 対（load + greedy 短腕・生産形状のうち KV 型のみ逸脱）の採否。
   これは発火の連結条件（型・`n_batch>=8`・`dynamic_precision≠F32`・combo マスク）が全部通る唯一の構成で、
   「A770 で 8-wide XMX が走った」実行証拠が取りうる**唯一の形**（D8 の「本番形状」とは別建ての診断腕）。
   **採否はオーナー判断・保留。締切 = 窓 B 凍結時（S5-11 着手時）**。地図 §オーナー待ちに記録済。
   締切までに返信が無い場合は**代理で採 also 不採 also を決めず**、地図 §オーナー待ちへ再エスカレーションしてからの
   凍結（B1 と B6 の窓 A 分までは先行実行可）。不採が確定した場合は「A770 8-wide XMX の実行証拠は生産形状で取得不能」を
   判定文に明記し、indexer は既定 OFF のまま採用/不採用を閉じる（Challenge 運搬 S5-13/14 への指定）。
   また F-01 が A1 で確定したら、「#31313 の XMX 便益が生産 KV 型で現れない」は**前提ドリフト候補**として
   セッション内報告（packet 停止条件のオーナー待ち行の該当候補 — ⑨ 参照）。

凍結後の腕集合（分岐テーブル・**推定**の分単位は下表）:

| ゲート結果 | B2+ の構成 |
|---|---|
| k=q8_0・診断腕**不採** | 統制腕 1 本のみ（`p005s3`・env +`LIGHTNING_INDEXER=1` 既定 TYPES・accuracy のみ）。XMX 実行証拠は射程外（判定文に名指し） |
| k=q8_0・診断腕**採** | 上記＋診断腕 pair（`-ctk f16`・after×baseline・load+greedy 短腕）で ③ e1×2/e2/e3 を取得（+~25 分） |
| k ∈ {F32,F16,BF16} | XMX 発火 TYPES 腕 1 本（発火 types で accuracy→通過時のみ replay 1 走）＋統制腕 1 本。診断腕は不要（発火腕が診断腕を兼ねる）。旧 TYPES 4 本はしごは複製 3 本になるため不採用 |

| arm | bin | 内容 | 判定役 |
|---|---|---|---|
| B1 | `p005s3`（env production のまま） | `replay2` ×2 → A5 と D3 則比較（閾値 +2.0%・単一ペア fail はペア再測 1 回・2 ペア中央値で最終） | gate（session 総時間）。凍結待ちに依存せず実行可 |
| B2+ | 凍結ゲート後 TABLE | 上記分岐テーブルで確定。**env（indexer/TYPES/SHAPES or -ctk 逸脱）と bin 身元を全 conditions に** | 採用判定（S5-14 が腕単位で書く） |
| B6 | 証拠収集 | A4 と B2+ の `-lv 4` ログから ③ の**e1 4 状態読み表・e2 成立条件（e1×2）**で抽出（`a770_evidence.txt`＋生ログ所在）。**ログ読解注記（F-12）: env ダンプは stage1 以降も `XMX_SG8` の値を印刷する（ggml-sycl.cpp:618/642 周辺 INFO）— 「この行の実働意味は stage1 で消えている」を 1 行添えて誤読防止** | S5-12⑤。**本番形状で e1 の A770 行が無いのは 4 状態表の「状態 1」として fail ではない**（fail 扱いになるのは、診断腕/発火腕で取れたはずの証拠が欠けたとき） |
| B7 | （条件付き）代替腕 pair | 発動条件 = **indexer が XMX を試行する形で e1×2/e2/e3 が欠測**（F-01。q8_0 のままの発動は意味なし）。**pre-check 必須（③ F-05: A1 load ログで実効上限を実測確定してから commit 判定）**。形状 `-c 65536 -ts 3,7`（退避 4,6）の after × baseline の greedy + needle（③ の算術） | A770 8-wide の代替証拠 |

窓 B 推定所要（凍結分支により変動・**推定**）: B1 ~25 分 ＋ 統制腕 accuracy ~12.5 分 ＋（発火/診断腕がある分支は
accuracy ~12.5 分＋replay 1 走 ~12.5 分）＋（B7 発動時 ~25 分）= **~50〜75 分（推定）**。
旧版の最大 ~125 分は TYPES 4 本はしご前提で撤回（F-01）。drift 腕が出ればそこで短縮。
plan の 40–80 分は同一オーダーだが、凍結ゲート（A1 読出し・オーナー返信待ち）の実時間をはさんだ分だけ
窓 A→窓 B の間隔が延びうる（plan 明記「Implement は着手時に実測で更新」）。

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
  | 1 | `esimd.hpp` 5 hunk | upstream 全取り（①）。**include 元は `mmvq.cpp:10` と `dmmv.cpp:12` の 2 箇所**（`#` 後空格行で素朴 grep をすり抜ける種別 — F-10 実測）。dmmv の消費シンボル `GGML_SYCL_DMMV_ESIMD_WG_SIZE`・`esimd_reorder_q_traits` は upstream esimd.hpp に生存（1/7 hit 実測）⇒ 全取りで dmmv は切れないが、**S5-04 はビルド前にこの 2 シンボルの生存 pre-grep（~10 秒）**を記録する |
  | 1 | `ggml-sycl.cpp` 1 hunk | 削除側優先。追加行は生存 op の隣へ移設（result-001 §2 #32728 行） |
  | 1 | 新設 `xmx-compat.hpp` | そのまま（バイト同一証拠 S5-04④） |
  | 1 | `mmvq.{cpp,hpp}` | cherry-pick **別コミット**で sg8 ランチャ削除（①(b)・追加行ゼロ） |
  | 2 | `convert.cpp` / `mmvq.cpp` / `tests/test-backend-ops.cpp` の IQ 系 | 削除側優先（**削除 op 復活 0**＝突合基準は上流追加 14 行の実 diff〔⑤〕。論点 D 名リスト単体を使わない — F-09） |
  | 2 | `fused-gemm-esimd.cpp` 3 hunk | ⑤（1 TU 2 幅維持・**追加 14 のうち落とす 12／採用 2=q4_0+half**〔F-09〕・既存 10 フォーマット保持） |
  | 2 | `ggml-sycl.cpp` 1 hunk | **削除側優先。追加行は削除 op の隣でなく生存 op の隣へ移設**（stage1 と同方針・result-001 §3E）。stage2 で行数最大（+116 行 stat 実測）。この 1 hunk は各 PR 独立実測で、stage1 適用済みの ggml-sycl.cpp 上では行位置がずれて衝突形状が変わりうる（F-08）。CodeReview は「前の stage 解決済みファイル上での実 hunk 形状」を再記録（F-07・result-001 §2 L65 に対応行あり） |
  | 2 | 新設 `layout.hpp` ほか 10 ファイル | そのまま |
  | 3 | `common.hpp` 1 hunk | **和集合**（LOCAL-ONLY 5 extern 生存 + upstream 追加行） |
  | 3 | `fused-gemm.{cpp,hpp}` 5 hunk | upstream 側（xmx.hpp 移設。④） |
  | 3 | 新設 `xmx.hpp` / `lightning-indexer.cpp` 追記 | そのまま（include 鎖 `xmx.hpp`→`xmx-compat.hpp`/`layout.hpp` 生存確認 S5-08④） |
  | 3 | `ggml-sycl.cpp` 3 hunk・`docs/backend/SYCL.md` 1 hunk | 削除側優先／軽微 |

  **注記（F-08）**: 上表の hunk 数・行番号は result-001 の「各 PR vs フォーク基点」独立実測（scratch worktree 方式）で、
  逐次適用後は形状が動く**予測**。32728 の `fused-gemm.{cpp,hpp}`・`fused-gemm-esimd.cpp` は clean 適用（result-001 §2
  実測）なので stage3 の `fused-gemm.*` 競合は 32728 適用済みツリー相手になり、32730 の mmvq IQ hunk は sg8
  ランチャ削除済みの mmvq に乗る。S5-06/S5-08 の再実測値が上表と食い違っても**逸脱でなく予測どおり**として記録する
  （受理条件の数値固定と誤読されないため）。3 PR は `ggml-sycl.cpp` に計 5 hunk（stage1: 1・stage2: 1・stage3: 3）を
  集中させるので、各 stage の CodeReview は前 stage 解決済みファイル上での実形状を再記録する運用（F-07）。
- **各 stage の出口**: フルビルド exit 0（JIT・`LLAMA_BUILD_SERVER=ON`・`set +u` guard）→ bin 身元記録
  （`--version` + libllama.so sha）→ nm/削除復活 grep（S5-04⑤/S5-06⑤/S5-08③⑤）→ CodeReview（S5-05/07/09）。
  **S5-05（stage1 diff レビュー）追加検査 2 行（F-11）**: (a) stage1 diff に `fattn-*` 追加行 0（自分の diff で自己申告・
  3 PR stat の再確認）、(b) nm で fattn sg8 系シンボル生存（stage1 bin）。R2 の静的格上げ（② L6）を検証で裏付ける。
  **射程注記（F-02）**: stage1 diff に A770 XMX の実働経路が現れないのは**正しい** — 「A770 8-wide 経路を消していない」の
  解釈は grouped GEMM 実体化＋FA sg8 の生存であり、XMX mmvq の復活要求と誤読しないこと。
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
- 既知の挙動変化 (a): `GGML_SYCL_XMX_SG8=1` は stage1 以降 no-op（①(c)）。**F-12 でさらに軽く格下げ**: 本番 env
  8 変数にもリグ env 群にも無く、sg8 mmvq は env∧ACM ゲートで閉じ続けてきた（既定 0）ので、退役で失われる
  **稼働中**の経路はゼロ。⑩-3 の速度懸念は「稼働経路の後退」ではないので判定に響かない（情報として残す）。
  ただし env ダンプは no-op でも `XMX_SG8` の値を印刷するので、ログ読解注記を ⑦ B6 に置いた。
  knob の正式退役は S5-14 以降。
- **前提ドリフト候補（F-01）**: S5-10 A1 で `indexer_k` 型 = q8_0 が確定したら、「#31313 の XMX 便益は生産 KV 型で
  現れない」を packet 停止条件の**前提ドリフト候補**としてセッション内報告し、⑦ 窓 B 凍結ゲート
  （オーナー判断・地図 §オーナー待ち）に繋ぐ。これは ① の単一結論とは独立（esimd.hpp 張り替えは B60 本番 XMX 経路の
  forward-sync 争点を断つ措置として別途有効。動機の「indexer 加速」側だけがドリフト候補）。
- 想定外が起きたときの退路: stage1 のフルビルドが esimd.hpp 張替りの思わぬ連動で通らない場合は**その段階で止めて報告**
  （仮解決で作らない — result-001 §4「未実施」の理由と同様、実在しないツリーを測らない）。
  mmvq 以外の include 元は実際に存在した（**dmmv.cpp**・F-10）が、消費シンボル 2 個の upstream 生存は静的に検証済みで、
  S5-04 はビルド前 pre-grep を持つ（⑧）。それでも不通なら証跡として残る（S5-04 受理条件はビルド exit 0 を要求）。

## ⑩ S5-03 所見（F-01〜F-12）織り込み対応表

出典 = `.workflow_doc/20_challenge.md` §S5-03（Row 逐語保存）。**採用 12／不採用 0**。F-01・F-06・F-09・F-10 は
起案側で Line 指名の実測を再確認してから採用（コマンドは §再抽出 の F 節）。単一結論（①）は総括表のとおり
**支持・不変**。

| F | 重大度 | 織り込み先 | 一行要約 |
|---|---|---|---|
| F-01 | High | ② L5・③ 冒頭/e3・⑥・⑦ 窓 B 凍結ゲート・⑨ ドリフト候補 | 本番 k=q8_0 で indexer XMX は構造的不発火（type_bit=0）。TYPES しだれは XMX 判別力ゼロ。窓 B の env 腕は A1 型確定＋オーナー判断まで凍結 |
| F-02 | High | ② 検証 bullet・③ スコープ宣言・⑧ S5-05 射程注記 | 計画腕は「A770 の XMX を検証しない」が正。射程文言は「B60=16-wide XMX 実検証／A770=FA sg8・フォールバック実検証＋XMX 8-wide は実行証拠の取得可否を名指し」に書替（機構自体は正しい） |
| F-03 | Med | ③ e1（4 状態読み表） | 行無し=試行無し（capability を語らない。baseline A770 行は出ないのが普通）。0x0=不在とクエリ例外の区別不能→版併記。部分マスクの読み追加 |
| F-04 | Med | ③ e2・⑦ B6 | e2 の device 名指しは e1 両 device 行（同一 run）が前提。dedupe キーに device hash — 連鎖はメモが恐れたより強い |
| F-05 | Med | ③ 代替腕 pre-check | GB/GiB 併記の実効上限（16 GB 十進≈14.9 GiB）。B7 commit 前に A1 load ログで上限実測確定。退避順 3,7→4,6 は pre-check 下有効 |
| F-06 | Med | ⑥（全面訂正） | TYPES は発火許可マスク（既定 7）。旧版「TYPES=1 で XMX を落とす」は**逆の誤読**で撤回。k 単一期型なら発火腕は高々 1 本 |
| F-07 | Med | ⑧ stage2 `ggml-sycl.cpp` 行 | +116 行 hunk の方針欠落を補う（削除側優先・生存 op の隣）。5 hunk 集中ファイルの再記録運用 |
| F-08 | Low | ⑧ 表下注記 | hunk 数は PR 独立実測＝予測。stage 適用後の相違は逸脱でなく再実測として記録 |
| F-09 | Med | ⑤・⑧ stage2 行 | 突合基準を「上流追加 14・落 12・採用 2（q4_0+half）」の実 diff に接地。既存 10 式（iq3_xxs/q2_K 含む）保持を checklist 名指し（論点 D 名リストの機械適用誤読を防止） |
| F-10 | Low | ⑧ stage1 行・⑨ 退路 | 第二 include 元 dmmv は実在したが静的に無害（シンボル 2 個 upstream 生存）。S5-04 にビルド前 pre-grep |
| F-11 | Med | ② L6・⑧ S5-05 検査行 | R2 は静的 Low 格上げ（fattn のソース/ビルド/ランタイム結合なし実測）。S5-05 に検査 2 行（fattn 追加 0・nm 生存） |
| F-12 | Low | ⑨-a・⑦ B6 注記 | sg8 退役で失う稼働中経路ゼロ。env ダンプは no-op でも XMX_SG8 を印刷→誤読防止注記 |

旧 ⑩ 自前弱点申告 5 件の処理: 1→F-03 の 4 状態表で解消、2→F-04（主張は強すぎない・e1×2 条件付きで成立）、
3→F-12 で情報格下げ、4→F-06 で**誤認が確定**（⑥ を訂正）、5→F-05 の pre-check 付きで退避順序十分。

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
# --- S5-03 織り込みで追加した実測（F 節） ---
# F-01 indexer XMX 発火の連結条件（k->type が F32/F16/BF16 でないと type_bit=0 → xmx_combo=-1）
git show d6affb538:ggml/src/ggml-sycl/lightning-indexer.cpp | sed -n '560,580p'
# F-06 TYPES enum（発火許可マスク・既定 7）
git show d6affb538:ggml/src/ggml-sycl/common.hpp | sed -n '169,177p'
# F-09 32730 の INSTANCE 追加 14 行と、local 既存の iq3_xxs/q2_K 実体化
git show 6e782a1e6:ggml/src/ggml-sycl/fused-gemm-esimd.cpp | sed -n '1765,1778p'
grep -n 'GROUPED_GEMM_ESIMD_INSTANCE(block_iq3_xxs)\|GROUPED_GEMM_ESIMD_INSTANCE(block_q2_K)' ggml/src/ggml-sycl/fused-gemm-esimd.cpp  # :1155 :1157
# F-10 esimd.hpp の include 元 2 箇所（空格行を含む）と dmmv 消費シンボルの upstream 生存
grep -rn 'include.*"esimd.hpp"' ggml/src/ggml-sycl/                                       # mmvq.cpp:10 dmmv.cpp:12
git show e07f2c6cb:ggml/src/ggml-sycl/esimd.hpp | grep -c 'GGML_SYCL_DMMV_ESIMD_WG_SIZE'  # 1
git show e07f2c6cb:ggml/src/ggml-sycl/esimd.hpp | grep -c 'esimd_reorder_q_traits'         # 7
# F-11 fattn のローカル esimd.hpp 非結合（include 元は上記 2 ファイルのみ）
grep -rn 'esimd.hpp' ggml/src/ggml-sycl/fattn-dpas.cpp || echo 'fattn-dpas: 0 hit'
```

## 既知の局限

- 本メモはビルド・GPU 実測を伴わない静的解析（step 定義どおり）。e1 のマスク値、combo INFO の実文字列、
  xehpg JIT 実体化の nm 名は S5-04 以降の実測で確定する（それぞれ「推定」と明示した箇所）。
- upstream 3 点より後のコミット（#34190 ほか）は読んでいない（非包含・結果に無関係）。
- B60 の matrix_combinations が sg8 を含まない前提の記述は upstream コードコメント由来（自前実測なし）。
  e1 の両 device 記録（F-04 の e2 前提）は **indexer が XMX を試行する形**（診断腕/発火腕）でしか得られない（F-01/F-03）。
- **F-01 は静的読解の結論**（`llama-model.cpp`→`llama-memory-hybrid-idx.cpp`→`lightning-indexer.cpp` の型透過連鎖）。
  最終確定は S5-10 A1 の `indexer_k` graph dump（free）。仮に静的読解が誤りで k が F16/BF16 だった場合、
  ⑥ のはしごは発火腕 1 本＋統制腕 1 本に縮退するだけで、① の単一結論と窓 A の精度ゲート設計は影響しない。
