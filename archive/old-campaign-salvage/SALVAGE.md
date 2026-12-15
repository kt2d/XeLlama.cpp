# 旧キャンペーン サルベージ（2026-12-15）

元 zip: `workflow_doc-c8d8f010.zip`
sha256 `c8d8f010b50925fa02ac104b8996aa7b0d194e8e9f69ce6f458304beed5618b8`
558 files / 5.6 MB → 抜粋9点＋本メモ。xellama ツリー分は追補参照。
本パッケージ全体で約0.93 MB。

## 前提（全数値に付く条件）

旧キャンペーンの前提であり、現在の本番ではない:
UD-Q4_K_XL、KV q8_0-K / q5_1-V、QSA なし、DFlash なし（no-MTP anchor）、
pin `ab789a246`、B60 + A770、`-ts 7/3` が基準配置、`-b 4096 -ub 2048`。
現在の本番（QSA 付き UD-Q4_K_M、q8_0/q4_0、DFlash、`-ts 6,4`）へ
数値をそのまま持ち込まないこと。NO-GO は「この前提では駄目だった」
という記録であり、前提が変われば再開可。

## 残した結論

### DECFA-1 — NO-GO（`retained/01`, `02`）

- A770 の量子化 KV decode を VEC から TILE へ回す knob は、
  131K で step が **29.2% 遅く**なった（193.98 → 250.70 ms、分布は分離）。
  ゲート値 O = **−0.2108**（下限 0.05）。B60 側は構造的に no-op。
- 機序: TILE の per-call F16 変換（131K×16層で約170 MB R/W 追加）と
  GQA fold 2/6 による約3倍の KV 再読が、VEC の並列不足を上回る。
- 同時に得た分解: D131 = 193.6 ms、文脈比例分 72%（f_P = 0.7209）、
  不変床 54.12 ms、傾き 1.0669e-3 ms/token（16K/65K/131K で線形）。
- q8_0 knob patch は未 commit のまま。M1.2/M1.3 は未実行。

### GDN-1 — NO-GO（`retained/01`, `03`）

- H*(T=2048) = **0.0447（B60）/ 0.1289（A770）**、GO バーは 2.0。
  両デバイス・両 window で一致（Δ ≤ 1.2%）。share_ctx 加重 0.0757 < 0.15。
- GDN per-launch T=2048: B60 5.89 ms / A770 14.5 ms。
- デバイス事実: **A770（Xe-HPG）に fp64 aspect がない**。
  2026-12-14 の STOP は測定未成立の履歴で、性能判定ではない。
  2026-12-15 の f32 計器で測定が成立し、上記が最終判定。
- GDN-2 は起案・実装とも未承認。未使用 GPU 148.78 分は転用しない記録。

### GPU 利用率 / 配置（`retained/04`）

- H1: decode wall のうち host 外側は約 **0.15%**。host orchestration は
  律速ではない（REJECTED-partial、engine telemetry は権限不足で未評価）。
- H3: tg@131K で **`-ts 6/4` が 7/3 比 +2.16%**（5.2710 対 5.1598 t/s）、
  7/3 と 5/5 は tie。現在の本番配置 6,4 と一致する独立実測。
- 262K の配置数値は window 無効のため**判定には使えない**（部分データ）。
  6/4 で容量破綻なし、という feasibility のみ参考可。

### decode 分解と dispatch 事実（`retained/05`）

- 131K decode 193.7 ms の72%が文脈比例、床は約55 ms（旧前提）。
- pin 時点の dispatch: 量子化 KV decode は B60=TILE / A770=VEC。
  VEC は KV 長分割なし、TILE の GQA fold は 2/6。
  DPAS は V=q5_1 のため不適格（K/V 同型 q4_0/q8_0 のみ）。
  ※現在の QSA / sparse FA 経路とは別物。再確認なしに引用しない。
- 候補3（decode 床 ≈55 ms、重み GEMV）は未検証のまま残った唯一の候補。

### KV byte-face（`retained/06`）

- q8_0 書き込み: pin は exact-half で `rint`（偶数丸め）、ref は
  `roundf`（0から遠い方）。差は最大 18 / 17,825,792 bytes。
  id 合成の差（a′）も実データに存在。q5_1 は全セル byte-exact。
- byte 一致 patch（knob、既定 OFF）は正確性 PASS だが速度は
  全 q8_0 セルで **+25%〜+2715% の負け**。正確性 knob であって高速化ではない。

### G-A 専用ランタイム — NO-GO（`retained/08`）

- pp131K 36.524 t/s（ゲート 369、×10.1 FAIL）、load 66.4 s（FAIL +10.7%）、
  cross-device bytes = 0 のみ PASS。律速は per-chunk host orchestration。
- **512-row cliff 未解決**: ubatch が512行を超えると batched per-row
  計算が壊れる。移植するカーネルは >512 行で oracle 検証が必須。
- 「glue が10倍」等の推論は禁止事項として記録済み。引用しない。

### 資産分類（`retained/07`, `09`）

- Class A: bit-exact dequantizer（9型×2デバイス）、並列 loader、
  oracle/parity/window toolchain、CR 演算ヘルパ。
- Class B: placement planner（driver overhead +11.7/+12.0% の較正が要る）、
  GDN semantics 契約、FA/KV-write 資産。
- Class C（負け確定）: dequant→f16+oneDNN、nv_dcvt（−23〜−29%）、
  nv_mvec（−71〜−96%）、native GEMM 全般、reorder 除去は **0.00 GiB**。
- Class D（そのまま移植禁止）: 512-row cliff 系、XELLAMA_* forensic hook
  （DRAIN 経路は poisoned）、G-A ランタイム glue。
- IMP-004: planner 較正 +0.9/+0.5%、B60 単体 262K は 1.106 GiB 不足で REFUSE。

### デバイス / 計測の事実

- A770 の単一割当上限 4 GiB。メモリ照会は sysman が正。
- dev2device 転送なし（crash 実績）。配置で回避する前提。
- idle free: B60 23.8634 / A770 15.8913 GiB。noise floor pp 0.007% / tg 0.17%。
- engine telemetry は現権限で取得不可（INSUFFICIENT_PERMISSIONS）。

## 引用禁止・隔離（数値として使わない）

- pp262K 19.826 t/s: co-run 汚染の下限値。clean な測定ではない。
- tg131K 0.2350 t/s: post-close harvest。tg262K は未測定（bound のみ）。
- peak VRAM +11.7/+12.0%: harvest かつ下限。較正メモとしてのみ可。
- W7 262K 配置数値: window 無効、部分データ。
- O6 の session-only 数値（VAD / MEITR / LoLATS）: 未 filing、復元不能扱い。
- anchor pp の +4.46%: 実行順序の熱 artifact。patch 効果ではない。

## 捨てたもの

558 files の内訳: context archive 366、checkpoints 76、archive 61、
task packets 17、implement 記録 19、トップレベル 19。
うち重複内容が67 files 分。以下は本パッケージに含めていない。

- 計画・タスクパケット・Next Actions（398 KB）・project state・
  code review / challenge ログ・owner face の履歴（43_ §9.1–9.22）
- context archive / checkpoints の全スナップショット
- D3 manifest・preservation record 等の統治記録
- credential-rotation 関連2 files（**中身は読んでいない**。必要なら
  ユーザー側で別途処分すること）

## 追補: xellama ツリー（2026-12-15 受領）

元 zip: `xellama-4f1d4318.zip`
sha256 `4f1d43186377e29dafb8d1842f6e92886c0b4b140a51be61ed1ae792d2c95729`
926 files / 34 MB。うち bench/results が33 MB。

- **コード本体は新規性なし**: bench/results を除く全ファイルが
  2026-12-05 受領・保全済みの xellama ツリーとバイト同一（diff 0）。
  重複保存せず、`evidence/code-tree-sha256.txt` に同一性 manifest のみ残した。
  資産コード（dequantizer、loader、toolchain、planner 等）は
  `reference-nogo-2026-12-05/xellama/` に保全済み。
- **新規分は bench evidence**: task-b-003 / task-b-005 / task-decfa-1 /
  task-gdn-1 と、task-imp-005 の post-close harvest ログ3点。
  このうち必要なものだけ `evidence/` に残した（270 files）:
  patch 2点（q8_0 byte-face、DECFA TILE knob）、計器・スクリプト類、
  verdict / analyze / stats、MANIFEST、anchor JSON、journal、
  GDN micro CSV、B-003 の全 CSV。
- 捨てたもの: sampler CSV（最大3.4 MB）、繰り返しの harness ログ
  （約319 KB × 多数）、build ログ（2.3 MB gz）、procface、legs の状態ファイル、
  rec15 の生データ。これらは判定の再現には要らず、判定値と計器があれば足りる。
- 記録にあった `gc_run2_evidence.tgz` は zip 内に無かった。
  GDN の生 micro CSV と verdict 抜粋で判定は追える。
