# S9-03 — K3/K5 判別 probe 設計メモ（デスク・実装なし・GPU なし）

作成: 2026-12-20 / TASK-S9-03 Implement。正典: `10_plan.md` v1 §S9-03（内容必須・受理条件 ①〜④）、
result-007 §13（held 昇格条件・ceiling 定義）、S9-02 `lineage_canon.md`（QMAX4_CANON・W1 鎖締め順序）、
D1（p009-probe 系譜）・D5（guards）・D8（非包含・既決束縛）。次工程: **S9-03C Challenge（advisory）**
→ S9-04 実装 → **S9-04C CR ゲート（PASS まで GPU 窓開放なし）** → W1/S9-05 測定。

K 記号系は p007 正典を継承（K3 = idx_topk クラス、K5 = copy クラス。クラス membership は
`p007_census2_classify.hpp::class_of()` が単一源泉: K3 = {LIGHTNING_INDEXER, TOP_K, TOP_K_MASK}、
K5 = {CPY, GET_ROWS, CONT, CONCAT}）。

---

## 0. 結論先出し（判定木の全体）

| probe | 何を出すか | 5% ゲートへの写像 | 失敗時出口 |
|---|---|---|---|
| **K3-A** microbench 単体（本命） | indexer/top-k/mask の**宣言済み ceiling**（単体 wall × 毎roundノード数 ÷ 分母） | U_mic_prod ≤ 4.5% → **K3 closed-below-gate**（昇格条件 (2) の「宣言済み上界」成立）。> 5.5% → K3-B へ（W1 末尾 or W4 裁定） | microbench 形状列挙不能 → 宣言 NOT MEASURABLE（desk 値据え置き・held 維持）で閉じる。**サーバ kill 不要・窓リスクゼロ** |
| **K3-B** サーバ内 op-bracket/skip（条件発火） | 実測 ceiling（p007 定義そのまま） | ceiling_med 基準（§6 表） | 発火 signature 不発 / ハング cap / 死 → `probe_not_possible.txt` + K3-A 上界で宣言閉じ |
| **K5-A** copy census split（本命・必須） | copy クラスの**部材分離**（sub-class 別 n・bytes・launch 会計）— 昇格条件 (2)「部材分離」の本体 | 単体ではゲート判定しない（§13(1) より desk 会計はゲート通過みなし）。K5-B の**爆破半径決定**と宣言 band の供給 | split 全ノード分類不能率（unnamed）> 5%（bytes ベース）→ 分離不成立宣言・held 維持 |
| **K5-B** 位置限定 skip（源码裁定が生存した場合のみ） | 実測 ceiling（p007 定義そのまま） | ceiling_med 基準（§6 表） | mid-request 死 → cap・retry 1 回 → `probe_not_possible.txt` + 「安全位置不存在」を源码根拠で宣言 + K5-A band で閉じる |

**予想される結末（事前的見立て・判定は実測後にのみ）**: K3 は launch floor 算術（48 ノード/round × 5.2–5.7 µs ≈ 0.19%@short）から
**microbench で below-gate 閉じ**、K5 は split が支配 sub-class を明示したうえで K5-B が存活するなら実測 ceiling、
不存活なら宣言 band で **held-closed**。どちらの K も「窓を無駄にしない」順序（安全腕→危険腕、危険腕は W1 末尾・cap 付）で走る。

---

## 1. 系譜と D1 不変条件（設計上の成立 — 受理条件 ①）

`p009-probe` = `p008-fa-meas`@`d29ab46d5` 上の**純加算**（MEASUREMENT ONLY — NEVER MERGE）。
本設計で源码実証済みの系譜事実:

- `p008-fa-meas` の `ggml/src/ggml-sycl/ggml-sycl.cpp` には census v2 ブロック（`TAG_P006_CENSUS`/`TAG_P007_CENSUS2` 計 18 箇所）と
  `p007_census2_classify.hpp` が**すでに所在**。FA probe（`p008_fa_probe.hpp`・env `GGML_SYCL_FA_PROBE`・列 54–64）も所在。
- **`P007_ABLATE` は meas 系譜の ggml/ に存在しない**（grep 0）。→ 条項「probe 設計は ablation 層に依存しない」を
  **昇格事項なしで充足**（§7 参照）。
- p008 probe が確立した前例をそのまま継承する: host 側のみ・**新規 SYCL kernel ゼロ**（NEO JIT cache 398 ファイル/731,680 kB 不変）・
  env 未設定/空/0 = OFF（ファイルを開かず・時計を読まず・カウンタに触れず・出力ゼロ）・不正値は起動時 `startup_check()` が
  CONFIG ERROR バナー + abort（fail-CLOSED・rc=134）・**census ゲージング**（census OFF なら probe hook は null thread-local で即 return）。

**byte-prefix**: 正本 census TSV は 64 列（53 + FA probe 11）で確定済み。本設計の追加出力は
**正本 TSV に列を足さない**（K5 sub-label は独立ファイルの行として出す — plan §S9-03 の「列追加でなく行の副ラベル」を
文字どおり正本 64 列完全非改変で実装する）。K3-B をサーバ内でやる場合の発火カウンタも同様に独立ストリームに出す
（S9-04 が列追加を chosen しても、追加は 65 列目以降で既存 64 列の生成バイト不変 = p008 前例の不変条件に後退互換）。

env 名（提案・S9-04 確定可）: `P009_CPY_SPLIT=<path>`（K5-A、path = sub-label TSV）。`P009_SKIP=<csv>`（K5-B/K3-B、値は §5 参照、**既定 OFF**）。
不正値挙動 = p008 と同型（startup_check で abort）。K5-A は census 起動時に path が開けなければ abort（fail-CLOSED:
黙って off にしない = 計器が走っているという誤解を作らない）。

---

## 2. 判定の正典（p007 ceiling 定義への写像 — 受理条件 ③ の土台）

result-007 §13 の ceiling 定義をそのまま使う:

- `ceiling = (span_base − span_arm) / span_base`、span = round head → 次 head（census epoch_ns）、
  **デバイス別（2 デバイス時系列は重なるため絶対に加算しない）**。
- **median-primary**（mean は開示のみ）、感度 line = 両側第 1 span 除去。MARGINAL 帯 = ±0.5pp（先例: fa@short 5.15 = 縁 keep）。
- matched 比較 = 同一窓・同一ウィンドウ手順（base 鎖締めの直後・同じリクエスト・greedy seed 1234）。census-ON 同士の差分なので
  水増しは一次キャンセル（残差は ceiling 過小方向 = 保守）。**実装 overhead は ceiling に入れない**（宣言: 実節約 ≤ ceiling）。
- 分母・帯の換算は QMAX=4 の新分母（result-008 §5/§13: 40k 168.92 ms・108k 179.32 ms・short 144.78 ms/round。
  r 系列 1.343/1.552/1.256/1.207 は census-ON 水増しの prod 側換算で、**ceiling 自体は census-ON matched で取る**）。

held 昇格条件（result-007 §13（1）（2）（3））への対応表は §8。

**ゲート判定規則（事前行為定義・両 probe 共通）**:
- `ceiling_med(dev)` を B60/A770 それぞれ取り、**max(dev) を K の代表値**とする（p007 の band 判定 = max over ctx×device と同規則）。
- `ceiling_med > 5.5%` → **MEASURED-ABOVE**（昇格: packet-010 の候補裁定へ。K3 の場合の宛先は packet-005 reopen 経路の制約が held — probe は判定であって実装候補化ではない（D8））。
- `4.5% ≤ ceiling_med ≤ 5.5%` → **MARGINAL**（昇格させず、band と感度 line を開示して宣言閉じ。裁定はオーナーリレー行き）。
- `ceiling_med < 4.5%` → **BELOW-GATE**（held → closed-below-gate に降格。以後この K の再評価は「別 round 形状・別 acceptance 体制」前提のみ）。
- 実測不能（死・不発・cap 発火）→ **NOT MEASURABLE + 宣言済み上界**（§4/§5 の band。§13(1) を守り band を通過とみなさない）。

---

## 3. K3 — indexer/top-k/mask を FA なしで切り出す

### 3.0 問題の本質（源码で確定した事実）

1. **desk U が FA と同値**（§13(1)）: `decomposition.txt` の K3 行（再跑検証済・§9）は
   U が「idx_topk を含む slice の wall 総和」= FA co-slice を丸ごと勘定。short_verify でも A770 U_prod = 11.8%、
   k108_verify A770 では 65.1% に達するが、これは FA の寄与を含む**screen 専用値**で ceiling の代替不可。
   真の launch 下界は L = 0.14–0.22%（全 ctx・全 device で launch 会計は極めて小さい）。
2. **毎 round 毎 device のノード数は ~48**（verify 47.8–48.8・decode 48.0 — 48 層の indexer/top-k が
   verify 1 round で 1 回ずつ走る意味）。ノードあたりの平均 wall が launch floor（B60 5.154 µs / A770 5.718 µs、
   S6-04 microbench 実測）なら K3 ≈ **0.17–0.19%**。U が 5% を跨ぐには 1 ノードあたり
   short/A770 で ~30 µs（= floor の 5 倍超）必要 — 単体実行 wall がそれを越えるかが discriminating question。
3. **R3 退却の実体（LOAD 死 2/2）**: `P007_ABLATE` は起動時から全 dispatch に効く（skip サイト 1 箇所の単一ゲート、
   源码: p007-ablate@`7eca679bb` ggml-sycl.cpp 7125–7134）。サーバはロード中の graph build/replay（ログ末尾
   `sched_graph_realloc: nodes = 677`）で死亡 = **ロードフェーズの replay に idx/top-k ノードが参加している**
   （穴あけは ggml graph capture / 初回 replay で構造破壊として表面化する）。
4. **TOP_K_MASK は packet-002 で fusion 済み**（dispatch ループ内のマッチャが slot を保持）。skip 済みノードが
   マッチャ slot のメンバだと fusion 状態機械が desync する（dispatch ループの slot メンバ照会は後続ノードの存在を前提にしている）。

### 3.1 ablation 先行をしない根拠（plan 必須項目）

- 上記 3: 全クラス skip はロードで死ぬ（再現 2/2）。ロード後限定のゲートなしには ablation 腕が成立しない。
- 上記 4: フェーズゲートを作っても、fusion slot / FA 入力（top-k 出力を FA が読む）との相互作用で
  「死なないが意味不明な span」を出すリスクが残り、W1 の 30–50 分（ packet で最初の窓・D5 の停止調整済み）を
  失敗に浪費する確度が ablation 側だけ高い。
- S6-04 の前例: microbench は同一 GPU 窓内で**捕獲外・既存 kernel の再利用**で発火し、JIT  cache 不変・ハング前例なし。
  危険腕を最後に回す W1 順序（§7）と組み合わせると、microbench-first は**下から確定情報を積む**順序になる。
- plan §S9-03 も候補に ②microbench 型単体実行（S6-04 前例）を明示。**ablation 先行はしない**。

### 3.2 K3-A: microbench 単体実行（本命・宣言 ceiling）

**測るもの**: 本番 graph と**同一形状**の LIGHTNING_INDEXER / TOP_K / TOP_K_MASK の単体 device wall と launch floor を
B60/A770 ごとに、N 反復 median で。加えて同一 microbench harness に CPY 帯も載せる（item 1 参照・K5-A の
bytes→時間変換定数を同一セッションから供給）。

1. **形状列挙（デスク・源码）**: build サイト
   （`src/models/deepseek4.cpp::build_lid_top_k` の indexer_score/top_k 系、`src/llama-graph.cpp:3650` 前後の
   top_k set_rows、`src/models/qwen35.cpp` の kpool 系）から、本番構成（QSA qwen4exp・QMAX=4・DFlash n-max 3）で
   short/40k × verify/decode の (op, ne[], type) 表を**総当たり列挙**（毎 round ~48 = 48 層 × 1 系ノードの内訳を実名で確定）。
   形状は**本番形状に一致させる**（NEO JIT は shape/spec を key に含む — 本番 base run が起動済みの kernel を
   そのまま使うことが JIT 398 不変の実動条件。S9-04 は microbench 前後の JIT cache 差分 = 0 を実測で確認する）。
   同一 harness に **CPY の 3 形状帯**（1/64/256 MiB — S6-04 の copy_pipe 実測帯）も載せ、
   K5-A の bytes→時間変換定数（BW_min）を同一セッションから供給する（別窓ドリフトを排除）。
2. **実行（W1 内・s604_micro.sh 前例の harness 拡張）**: 捕獲外・素の enqueue。1 形状あたり warm-up 3 + 本測 N≥30。
   既存 microbench 実測（launch_floor_q B60 5154 ns / A770 5718 ns）を**環境定数として引用**し、同一セッションで
   launch floor を再測定して不変確認（窓内のドリフト検出）。
3. **ceiling 算術**: `U_K3(arm, dev) = Σ_shapes n_shape × wall_standalone(shape, dev)` を**毎 round** に換算し、
   `share = U_K3 / span_prod(arm)`（分母 = QMAX4_CANON の prod 分母。census-ON 比較ではないことに注意書き）。
   誤差方向の宣言: 単体 wall は競合なし = 通常は in-situ より速いので `n × wall_standalone` は
   in-situ の device wall の**下からの推定にもなりうる** — 厳密な ceiling とは言えない。宣言文:
   「**U_mic は best-effort の宣言上界近似（launch 会計 L と slice 上界 U の中間）。単体でも 5% に届かない成分は
   競合下で 5% に届く可能性が低いことが示される**」— BELOW 判定は U_mic（上側）で取り、
   境界案例（4.5–5.5%）のみ K3-B に上げる。
4. **発火 signature**: microbench stdout に全形状 × n × median wall の表 + 実行ホスト/デバイス名 + JIT cache ファイル数/合計 kB の
   before/after 行。判定不能 = 表に穴（0 反復・NaN）が出た時点で exit ≠ 0。
5. **OFF probe**: microbench は走らせるか走らせないか（env ではなく実行そのもの）。未実行なら W1 ログに「K3-A 未実施」を正直申告。

### 3.3 K3-B: サーバ内 op-bracket / 位置限定 skip（条件発火のみ）

U_mic_prod ∈ [4.5, 5.5]% または > 5.5% の場合だけ発火。2 段構成:

1. **bracket 段（非破壊・まず発火の確かめ）**: census の dispatch ループ既存機構で idx_topk ノードの**ホスト側 epoch bracket**
   （launch_timer は既に iteration ごとの launch wall を head class に帰属している。K3-B はこれを op 粒度で sub-label
   ストリームに落とす + 各 idx/top-k ノードの**直後**に device wait を置かない限り device wall は取れない — 置くと span が
   壊れる。よって bracket 段は host 会計のみで、**skip 段の発火確認専用**と宣言）。
2. **skip 段（識別本体）**: dispatch-iteration skip を以下**全部**が真のノードにのみ適用:
   - ① class_of(node) ∈ {LIGHTNING_INDEXER, TOP_K, TOP_K_MASK} ∧ 選択 csv に一致
   - ② **ロード後ゲート**: そのプロセスで最初の census 行が flush 済み（`rows_opened > 0`）。R3 の LOAD 死は起動時
     replay で起きたので、リクエストフェーズ限定で回避する。warmup が行を出すか（`--no-warmup` 相当の有無含む）は
     S9-04 が源码で確定（確定できない場合は「warmup 行数オフセット」でなく本番 run 表の 1 本目を使い捨て warm-up 走とみなす）
   - ③ **マッチャ slot 非所属**: fusion matcher の cont/cpy/top-k slot リストのメンバは skip 拒否（拒否カウントを
     sub-label に出す。拒否が majority なら K3-B は不発 = NOT MEASURABLE 宣言に倒す）
   - ④ **プローブ round 限定**: skip は「そのプロセスの最初の完全 round」に限定（後述の理由で最後は指定不能なため、
     **先頭 round に穴を開けて第 2 head 到達で span を閉じる**向きに設計する。contamination は第 2 round 以降に及ぶが、
     第 1 round の span（head1→head2）と skip 済みノード数（sub-label 行）が確定し次第、harness はデータ十分として
     サーバを kill してよい — arm 特有のエグジット規則 §6.3）
   発火 signature: skip カウンタが probe round の行でのみ > 0、base 腕で厳密に 0。span 列が probe round で縮むか観測。

### 3.4 K3 の失敗時出口（受理条件 ②）

- K3-A 形状列挙不能 / microbench がハング（想定外。cap 12 分/harness）→ 宣言 NOT MEASURABLE。
  K3 は「ceiling-unmeasured held」のまま（band [L=0.22%, U_prod=65.1%] を宣言付きで再掲）。
- K3-B 死/cap/不発 → retry 1 回まで → `probe_not_possible.txt`（R3 前例・hack 禁止）+ K3-A の U_mic を
  宣言上界として閉じる。**W1 の残り腕（K5 系）は続行してよい**（腕間は独立。窓の残りで走る）。

---

## 4. K5-A — copy クラスの census split（部材分離・必須・危险ゼロ）

### 4.1 分離の定義（sub-class 表）

K5 = {CPY, GET_ROWS, CONT, CONCAT}（class_of 単一源泉）を**漏れなく 1 ノード 1 sub-class** に分ける
（census がクラス合計 `n_copy` で自己照合したのと同じ構造自己照合を sub-label 側でも持つ:
`Σ_sub n == n_copy` を行ごとに検証、割込不能な `unnamed` 残余バケットを開示）。

sub-class（dst/src の**名前の前方一致テーブル**。名前はビルド時に `format_name`/`cb()` で付与されるもの・源码実証済）:

| sub-class | 判定（dst 名 or build-site 名） | 意味 | 束縛 |
|---|---|---|---|
| `gdn_state` | dst ∈ {`cache_s_l*`, `cache_spk_l*`, `cache_spv_l*`, `cache_spgb_l*`, `cache_r_l*`}（llama-memory-recurrent.cpp の format_name 実名） | GDN replay state copy（p006 で 5 本/層と特定済の族） | **1.86% で束縛済**（p006。share から除外して数える — §13(3)/D8）。split 値は照合作用 |
| `kvs` | dst が `cache_*_k_l*` / `cache_*_v_l*` 系（llama-kv-cache.cpp `cache_%sk_l%d` 実名。idx pool も同一命名系）＋ gather/scatter build-site 名（`conv_hist`, `conv_input`, `indexer_pool_k_new` 等の cb() 実名テーブル） | KV store / pending / pool gather | 未測 — K5 残り本体 |
| `other` | 上記以外の COPY ノード（build-site 名テーブルで分類） | その他 | 未測 |
| `unnamed` | 名前が空 or テーブル未登録 | 残余（開示必須） | — |

判定器は**ホスト側のみ**（`node->name` 文字列の前方一致 + op）。新規 kernel ゼロ・device API 触碰ゼロ。
**名前に基づく分類なので、S9-04 は本番 2 形状（short/40k）のノード棚卸しを 1 回デスクでやり、`unnamed` が
bytes ベースで 5% を超えるようならテーブルを確定させてから W1 に出る**（超えたまま走らせない = 発火 signature の一部）。

### 4.2 出力（行の副ラベル・正本 TSV 非改変）

env `P009_CPY_SPLIT=<path>` の指す**別ファイル**に、正本 census 行ごとに:
`main_key  round_id  dev  subclass  n  bytes  launch_us`
（`main_key` = 正本行の一意識別 — epoch_ns + device ordinal + split index。S9-04 は正本側の列との join が
一意に成立するキー構成を実装して README に書く）。正本 64 列には一切触れない。

### 4.3 share の取り方（「desk wall_us 直接会計」の実装）

正典どおり 3 本の値を sub-class ごとに出す（**すべて §13(1) 遵守でゲート通過の証拠には使わない**）:
1. **L_sub** = max(launch_us / span, bytes / BW(microbench)) — 下界（launch と copy pipe BW の max。p007 と同じ算法を sub-class 粒度へ）。
2. **配賦 share** = Σ_rows row_wall × (launch_us_sub / Σ_cls launch_us) — 行内 device wall を launch 時間に比例配賦した**中間推定**。誤差方向宣言: copy は launch 安・device 重になりうるため**過小方向**に振れる（過信禁止）。
3. slice 上界（不変の 81.6% screen。sub-class では細分化不能と宣言）。

K5-A の成果 = 「K5 の 81.6% screen のうち、束縛済 gdn_state がいくらを説明し、未測の kvs/other がいくらか」の
**部材分離**（昇格条件 (2) の「部材分離」半分）+ K5-B で skip する sub-class の選定根拠。

### 4.4 K5-A の失敗時出口

`unnamed` > 5%（bytes）が解消できない → 分離不成立を宣言、K5 は held のまま + 「分離不能・名前情報が不足」を源码列挙付きで記録。
（W1  wasted なし: split 腕はハング不能 — サーバ挙動は base と同一、ファイル追記だけ増える。）

---

## 5. K5-B — 位置限定 skip が ablation-safe かの源码裁定（plan 必須項目）

### 5.1 mid-request 死の機序（源码 + 生証跡で確定した範囲）

- S7-06 の K5 copy 腕: リクエスト途中で `ggml_abort` @ `common/common.cpp:2304 get_sub_batch: failed to add token
  -2147483648 at index 3 (error -2, n = 4)`（**ホスト側**バッチ組立）。コンテキスト checkpoint 後。
- p006 の前例 `p006-probe`@`8e27b0df4` は **build サイト**（delta-net-base.cpp の forward_expand 2 箇所 = GDN replay
  state copy 5 本/層）を除去して**リクエストを完走させている**（timing 取得済）。= 「全 COPY を dispatch で消す」と
  「GDN state copy サブセットを build で消す」で生死が違う。**原因の候補は確定済みではない**
  （rs pending/stack の bookkeeping 非対称、conv window fusion slot の desync、KV store skip による
  pending token 機構の不整合が混在しうる）ので、裁定は「生存が源码で言い切れない位置は使わない」方向に厳しく取る。

### 5.2 裁定

1. **「リクエスト末尾の round」の事前指定は不能**: acceptance は greedy でも可変（round 数は base run 後しか分からない）。
   「最後」指定は成り立たない。→ plan の言う round 境界位置限定のうち、**先頭 round 穴あけ + 第 2 head で span 閉じ +
   データ十分後 kill**（K3-B と同一機構）のみが機構として決定論的（round 1 の span には round 2 の head が届く必要があるが、
   穴は round 1 の中に開き、round 2 の start（= span 閉じ）は round 1 の状態汚染とは独立に到達する。
   死が round 2 開始**前**に起きると span が閉じない — これがこの design の既知のリスクで、失敗時出口で吸収する）。
2. **skip 対象の安全半径**: sub-class を `kvs`/`other` に限定しつつ、①マッチャ slot メンバ拒否 ②`gdn_state` は
   束縛済なので skip 不要（K5-B の対象外 — p006 束縛の再燃防止・D8 遵守）③先頭 round 限定。この条件で
   `get_sub_batch` 系のホスト bookkeeping に触れるノードが残るかどうかの**最終生存判定は S9-04 の源码タスク**
   （common.cpp:2247–2320 と pending 経路の呼出図を追い、「skip しても host 状態機械が不変であるノード集合」を
   list して CR ゲート S9-04C に諮る）。**生存が言い切れない場合、K5-B は実装しない**（= 設計上の合法な結末。
   その場合 K5 は「安全位置不存在 + 宣言 band」で閉じる — plan が明示的に認める出口）。
3. 生存した場合の実行規則:
   - env `P009_SKIP=kvs,other`（csv・ラウンドゲートは機構固定で env に露出しない — 常時先頭 round 限定）
   - W1 run 表の**最後**、harness cap 12 分/試行、死/cap → retry 1 回 → `probe_not_possible.txt`。
   - **腕固有エグジット規則（base 手順からの宣言済み逸脱）**: base 腕は rc=0 + requests.jsonl + gate の完全連鎖が必須（S9-02 鎖締め）。
     K5-B/K3-B 腕は「data-sufficiency 優先」= probe sub-label の skip カウンタ行 + probe round の span 閉じ（第 2 head）が
     flush 済みなら、その後の rc≠0 を許容して kill（server ログ・sub-label・census 生 TSV を保存）。
     **リクエスト sha 一致は要求しない**（出力は無効 — 受容 0 の instrument 読み。result-007 §13 の ablation 腕と同じ扱い）。
     base 鎖締めがこの腕たちの前に完了しているため、系譜保証は失われない。

### 5.3 K5 の判定（事前行為定義）

- K5-B 生存・実測: `ceiling_med(kvs∪other)` を §2 規則で判定（max over dev。ctx は short と 40k の **max**）。
- K5-B 不生存 or 失敗: `K5_declared = [L_sub, 配賦share, slice U]` を band として宣言 + 理由（源码根拠）で held-closed。
  gdn_state は全ケースで束縛 1.86% として除外済み（§13(3)）。

---

## 6. 全 probe 共通の要件（plan 内容必須の充足確認）

| 要件 | K3-A | K3-B | K5-A | K5-B |
|---|---|---|---|---|
| 発火 signature（判定可能である実証） | 形状表 × median wall × JIT before/after 行 | skip カウンタ probe round > 0・base = 0・slot 拒否数 | sub-label 行のカバレッジ自己照合（Σ_sub n == n_copy）+ unnamed 率 | skip カウンタ + probe round span の縮小観測 |
| OFF probe 要件 | 未実行 = 出力ゼロ | env 未設定 = 1 bool load・ファイル不开 | env 未設定 = 開かず・読まず・カウンタ不変 | 同左（p008 と同一構造） |
| fail-CLOSED | exit≠0 + 表の穴検出 | startup_check abort rc=134 | 起動時 path 開けず = abort | startup_check abort rc=134 |
| ハング harness cap | 12 分（cap 内完了が正常） | 12 分/試行・retry 1・最大 2 試行 | 該当なし（機構上リスクなし） | 12 分/試行・retry 1 |
| 5% ゲート判別（事前） | §3.2-3（U_mic で BELOW 判定可） | §2 共通規則 | 判定しない（部材分離のみ） | §2 共通規則 |

## 7. ablation 層非依存の確認（条項対応）

- meas 系譜 ggml/ に `P007_ABLATE` なしを grep で実証（§1）。本設計の skip（K3-B/K5-B）は
  **census ブロック内に新設する最小ゲート**として p008-fa-meas 上で完結する。`p007-ablate` ブランチの
  transplant も merge も不要 — むしろ p007-ablate の単一ゲート（全ラウンド無差別 skip）では R3 の LOAD 死を
  再現するだけで、本設計のフェーズ/ラウンドゲート + slot 拒否は**p007-ablate が持っていなかった機構**である。
- 裁定事項への格上げは発生していない。W4 の ablation が必要になった場合の p007-ablate transplant 判断は
  S9-02 reuse_manifest §4 のとおり S9-04 の権限のまま。

## 8. 受理条件 ③ — result-007 §13 held 昇格条件の逐条対応

| §13 条項 | 本設計の対応 |
|---|---|
| (1) desk share を 5% 通過とみなさない（K3 desk U = FA co-slice 同値 / K5 desk U = 81.6% 水増し） | §2 の判定規則は ceiling 実測か宣言上界のみをゲート入力とし、desk U をゲートに載せない旨を明記。desk 値は §9 の再跑で**引用の正確性**だけを機械検証する |
| (2) 昇格には ablation-safe な識別 probe か部材分離 | K3: K3-A（宣言 ceiling の計器）+ 条件付 K3-B（識別 probe）。K5: K5-A（部材分離の本体）+ 条件付 K5-B（識別 probe）。どちらも「FA なしで切り出す計器」「census split」の正典文言に沿う |
| (3) GDN replay copy は 1.86% 束縛・K5 share から除外。K3 の TOP_K_MASK fusion 済・残り indexer/top-k は packet-005 reopen 経路の制約 held（probe は判定であり実装候補化ではない） | §4.1 で `gdn_state` を明示除外・§4.3 で束縛済みとして分離表示。§3 で fusion slot を skip 拒否対象化。K3 の昇格先は packet-010 候補裁定 + reopen 制約明記（§2）。再挑戦禁止（D8）は §0 判定木に反映 |

## 9. 受理条件 ④ — desk share→band 算術の再現スクリプト

`analysis/s903_desk_bands.py`（ラッパ）+ `analysis/s903_desk_bands_out.txt`:
`packet-007/S7-04/analysis/s704_decomposition.py` を committed 生ファイル（S7-02/S7-03 census TSV・
requests.jsonl・acceptance_lines.txt・conditions.txt）に対して再跑し、committed `decomposition.txt` と
**全ファイル byte-identical** を確認したもの（2026-12-20 実測: rc=0・`diff` 空・`FULL_FILE_BYTE_IDENTICAL`。
K3 行 U_prod max 65.1% / K5 行 U_prod max 81.6% / L は K3 0.22%・K5 1.45% の引用値一致を含む）。
スクリプトは再跑 + diff + 主要行数の stdout 申告のみ（新規算術なし = 引用の真正性担保）。

## 10. W1 run 表への反映（S9-05 向け・順序は鎖締め後）

S9-02 `lineage_canon.md` の W1 鎖締め（D5 guards → bin 身元 MATCH → base replay short/40k →
requests.jsonl 完全 sha 一致 → `s808_c1_gate.sh … gate`）を**全 probe 腕の前に**完了する（不变）。

| # | 腕 | 予想到達 | 無音 | cap |
|---|---|---|---|---|
| 1 | （鎖締め base 系譜確認 — probe OFF） | canon どおり | ~300 s（40k prefill） | — |
| 2 | K3-A microbench（B60/A770） | 2–4 分 | 小（形状 ≤ 40k 帯のみ・108k 帯は W1 外） | 12 分 |
| 3 | K5-A split ON × {short, 40k} × {verify, decode}（plan run 表 ②に同型） | 4 本 ≈ 18–26 分 | 40k 腕 ~300 s | — |
| 4 | OFF probe（env 全 OFF 確認本） | ~4 分 | 小 | — |
| 5 | 条件付 K3-B / K5-B（S9-04 裁定生存時のみ） | 0–24 分 | 40k ~300 s | **12 分/試行・retry 1** |

probe 腕の寄与 = **約 +24–34 分（cap 最悪 +24 分を内包）**。W1 見積り 30–50 分に対し、
base 鎖締め（10–15 分）+ probe で**見積り上限近辺または若干超過**になりうる — 超過見込み時は
K3-B/K5-B を W4 送りにして W1 を切る判断を S9-05 走行中に申告する（Row 裁定）。
K3/K5 のハング系腕は plan run 表 ③ の指定どおり**最後に回す**。

## 11. S9-04 への計器要求（受け渡し・テスト可能粒度）

1. `P009_CPY_SPLIT`（K5-A）: sub-label ストリーム実装。要件: 正本 64 列 byte-prefix 不変（機械 diff）、
   `Σ_sub n == n_copy` 自己照合、unnamed 率列、env OFF 時にファイル不开・計測ゼロ（OFF probe PASS×2）、
   join キー一意性 README 記載。
2. sub-class 名前テーブルの**棚卸し成果物**（short/40k ノード実名 ↔ sub-class マッピング表、unnamed < 5% bytes）。
3. `P009_SKIP`（条件付）: フェーズゲート（rows_opened>0）+ 先頭 round ゲート + マッチャ slot 拒否 +
   `gdn_state` skip 禁止の 4 条件を**単一ゲート関数**に集約（CR で読める 1 箇所）。env OFF = 1 load。
4. get_sub_batch 生存解析（§5.2-2）の源码レポート。生存なしの結論も成果物として受理。
5. K3-A microbench: 本番形状表（源码列挙）+ JIT before/after 機械チェック + launch floor 再測定の窓内ドリフト確認。
6. 全追加に NEVER MERGE マーカー。JIT 398/731,680 不変のビルド時実測。env 不正値 rc=134 実測。
7. bin 身元 2 点 + libllama/common sha（S9-02 教訓: build 12989 が 3 bin に散った事件への列必須）。

## 12. 既知の限界・正直申告

- 単体 wall → in-situ ceiling の写像（§3.2-3）は厳密ではない。BELOW 判定のみ上側証拠として使い、
  境界帯は実測に上げる設計で吸収した。
- §5.1 の機序は「候補の列挙」で、確定した根本原因は S9-04 の源码解析待ち。生存判定に失敗した場合、
  K5 の実測 ceiling はこの packet では得られない（宣言 band 閉じは plan が認めた出口）。
- ラウンド機構は census の round epoch（head node fingerprint + epoch_ns）に相乗りする。census 実装が
  head をどの時点で確定させるか（行クローズ時 vs head 観測時）は S9-04 が源码で確定し、ゲートの round 判定
  式をそれに合わせる（自己照合: skip カウンタの round 分布が設計どおり 1 round にのみ現れることを sub-label で確認）。
- K3-B の「先頭 round 穴あけ」で round 2 開始前の死が起きると span が閉じないリスクを内包する（失敗時出口で吸収・cap で窓は守る）。

## 13. 追補（2026-12-20・S9-04 Implement): Challenge §S9-03C must-fix F-01/F-02 への訂正

追記のみ。上記 §0〜§12 の本文は削除しないが、以下を読み替え命令として優先する。
（本 §13 の番号は result-007 §13 とは無関係。混同時は文脈で判別されたし。）

### 13.1 F-02 訂正 — §3.0-2 の判別算術（約 5 倍誤り）

§3.0-2 の「U が 5% を跨ぐには ~30 µs（= floor の 5 倍超）必要」は**誤り**。正しい値:

- 5% × 144,780 µs ÷ 48 ノード = **~151 µs/ノード**（= A770 floor 5.718 µs の **約 26 倍**）。
- 4.5% / 5.5% 境界 = **132 / 162 µs/ノード**（short 分母）。40k 分母なら ~176、108k なら ~187 µs/ノード。
- 「30 µs」は 30×48 = 1,440 µs = 144.78 ms の **0.99%（≈1%）** にすぎない（30 µs ≈ floor×5
  を 5% と取り違えていた）。
- 判別 question の正しい姿: 「**単体実行 wall が ~150 µs を越えるか**」。この閾なら単体で届く
  見込みは小さく、K3-B 発火（窓コスト）は減り、**K3-A 本命設計の合理性はむしろ強まる**。
- launch floor 側の算術（48×5.718/144,780 = 0.19%）は**正しい**（変更なし）。

本追補は `S9-04/analysis/shape_table.md` の MARGINAL 帯定義（132/151/162 µs/node）の根拠である。

### 13.2 F-01 訂正 — U_mic は下からの推定。「closed-below-gate 閉じ」を格下げ

§3.2-3 の自己申告（単体 wall は in-situ より通常**速い** → n×wall は**下からの推定**で
厳密な ceiling でない）が正であり、§0 表 1 行目・§2 の「U_mic_prod ≤ 4.5% →
closed-below-gate（昇格条件 (2) の『宣言済み上界』成立）」は **sound でない**。訂正:

1. **状態名を `held-declared-low`（上界保証なし・単体実測付き）へ格下げ**（Challenge の (b) を採る）。
   `U_mic < 4.5%` から宣言できるのは「真値が 4.5% を**含む**可能性が残るが、単体実測は低い」为止。
2. **§13(2) 引用的誤りの訂正**: result-007 §13(2) は**昇格**条件（識別 probe／部材分離）であり、
   「宣言済み上界」は packet-009 条項 3／plan R1 の**失敗時出口**の語。閉じの根拠文として (2) は使わない。
3. **(a) 強化の余地（W1 条件付き）**: W1 で census in-situ 値と microbench 単体値の**実測水増し
   係数 r**（同一形状ノード群の in-situ/standalone 比、宣言付き）が得られ、
   `U_mic × r < 4.5%` が成立する場合に限り、その run に限って上側証拠としての閉じに昇格できる。
   r なしの BELOW 閉じは行わない。
4. 前例 K1 の desk 閉じ（U_prod 2.8%）は U が意味論上**上界**（slice wall 総和）だから承認されたので
   あって、向きの逆の U_mic と同列にしない（§8 対応表の K1 援用は無効）。
5. MARGINAL 帯（§13.1 の 132/162 µs/node に対応する帯）に単発計測が落ちた場合、n=1 では判定せず
   再走してから裁定（S9-03C Q3 受理方針と同一）。

### 13.3 F-03 対応の記録（設計面のゲート差し替え）

§11(3) の「フェーズゲート（rows_opened>0）」は**不採用**。S9-04 実装では**B1 リクエスト境界
マーカー**（census が `{LIGHTNING_INDEXER, TOP_K, TOP_K_MASK}` を含む行を 1 行以上クローズ済み）
に差し替えた。根拠・検証・skip パターンの最終形は
`S9-04/analysis/survival_analysis.md` および `p009_probe.hpp` ヘッダ comment。
