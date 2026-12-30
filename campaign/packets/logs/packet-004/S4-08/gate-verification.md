# S4-08 — ゲート検証（ログ照合・GPU なし・Test）

- 実施: 2026-12-16 / Test Agent（Row dispatch、launch #34 相当）
- 受理条件の正本: `.workflow_doc/10_plan.md` v1 §Task Breakdown **S4-08 行** + packet-004 現文 §ゲート（3 項目）
- 検証対象: S4-03（`55a618bba`）・S4-04（`31e205ebd`）・S4-07（`a9d34d124`）のコミット済みログ束 + 前提シート v1 + 計画裁定（D3/D4/D5/D7・R2/R3）
- 手法: 全数値をピン留め bundle からの**独立再抽出**で再現（作成側コマンドとの乖離ゼロを確認）。GPU・Arc 機非接触。共有ツリー git 読み取りのみ（`git show`）。再抽出の実行記録 = 本ディレクトリ `repro_output.txt`（`bash repro_s408.sh` で再現、96 PASS / 0 FAIL）
- S4-09（Challenge）からの引き継ぎ F-06 #1〜#5 を判定材料として受理し、各点を検証済み（§4）。

## 判定要約

| ゲート | verdict | 一言 |
|---|---|---|
| 作業1（未説明分の特定 or 絞り幅が数値） | **pass** | 帰属 = reserve の ctx 切片（named source あり）、区間 [4.21, 8.43] ∋ 5.70–5.90、out-of-reserve 0.00。全数値再抽出再現。ただし §3 の突合表 1 行に再現不能な値（簿記欠陥・判定不変） |
| 作業2（replay 再実行可能・条件ヘッダ・raw 揃い） | **pass** | 2 回完走 rc=0×2 + 条件ヘッダ一致（arm/date/run-id 差のみ）+ raw 完備（acceptance/mean len・checkpoint・TOTAL_SESSION）。冪等機構はコード+発火実証あり |
| 硬ゲート3（測定条件=本番形状・逸脱名指し） | **pass** | 全 8 条件（6 run・replay 2 本）で形状項目一致・env 8 変数機械計数。逸脱は observability/no-op のみで列挙・名指し済み（§2.3 の裁定） |

不能項目: なし（3 ゲートとも bundle 内証拠で判定可能）。
スコープ注記: replay の GPU 再走は本検証では行ってこない（GPU なし・Arc 非接触の dispatch 前提）。
「再実行可能」の判定は計画文言どおり「2 回完走＋条件揃い＋raw 揃い＋冪等機構の実装/発火実証」で実施。
sheet 3 値 42.6 の生ログはリポジトリ外（`result-001` 引用のみ・S4-04 §7）で再計算不能だが、D7 で参照引用と裁定済みの値でありゲート対象外。

---

## 1. 作業1 ゲート: 未説明分の割り当て元 — **pass**

**要求（packet 現文）**: 特定できるか、特定できない場合はどこまで絞れたかが**数値**で示されること。

**提出された答え**: 未説明 5.70–5.90 KiB/token は「compute buffer（graph reserve）の **ctx 切片**（ub→0 外挿切片、QSA sel/pool 経路の ctx 次元テンソル群）」であり、新規割り当て源は存在しない（= 特定）。加えて R2 許容の絞り幅として区間 **4.21 ≤ 5.70–5.90 ≤ 8.43 KiB/token**（= 1,078.45 ≤ 1,459.2–1,510.4 ≤ 2,156.91 MiB @262,144）と **out-of-reserve = 0.00 KiB/token**（網羅排除表）を数値で提示。

**証拠行**:
- `S4-04/report.md:17-29`（帰属・named source・区間）/ `:33-34`（in/out-of-reserve 0.00）/ `:49-50`（LSQ C=35.95→5.70）/ `:52-61`（突合表）/ `:89-110`（R2 網羅排除・ub 差分吸収）/ `:112-124`（削減可否・工数。実装なし=packet 範囲順守）
- named source の行番号実測: `git show 0adf435ae:src/models/qwen35.cpp` で `build_qsa_sel` 定義 **:527** ✓、`build_attn_qsa` 定義 :673（report の :462 は呼出箇所 — F-06#5 実測で確認、§4）
- TSV 実体: `S4-03/arc_raw/breakdown/ub2048/reserve_breakdown.tsv` に `GET_ROWS ne=[128,262144,…]` ×16 層（128 MiB/層）、`indexer_pool_k_new-<l> RESHAPE ne=[128,65536]`、`indexer_sel-<l> TOP_K_MASK ne=[262144,2048]`（repro G1.5-getrows16=16）

**独立再抽出（本検証。`repro_output.txt` の該当 PASS 行）**:
- `analyze_s404.py` 再実行 → `analysis_output.txt` と**バイト一致**（乖離ゼロ）。区間 [4.21, 8.43]、intercept 1,078.45 MiB、C=35.9500→5.7000、STORAGE nominal 6,978.8 MiB=27.26 KiB/token、初回推論段差 1,161.11 MiB の 92.9% が切片一致
- script が hardcode する anchor も生ログから直接再抽出一致: cb(2048)=**3245.12** / cb(512)=**1620.12** MiB、`unaccounted` Meta 行 **16070/14445**（差 1,625.00=cb 差）、indexer KV **1088.01 MiB**=**4.2500** KiB/token（シート §既知事実 4.25 と一致）
- LSQ（42.6/39.7/37.4）再導出 C=35.9500 → 未説明 5.7000（report と一致）
- load 差分吸収: L0 loaded 増分 3,250.03 MiB = cb 増分 1,625.00 + 2 枚目スライス 1,625.03（ub 依存源は cb 2 スライスで全説明）
- slope: patched 17.0740/1.0302 を `probes.jsonl` から `slope.py` で再計算一致。同計器 bbase（S-05 committed）17.0736/1.0299 と再抽出一致 → R3 乖離 +0.0004/+0.0003 ≤ tol 1.0（非発火）。**逸脱 A 裁定は妥当**と承認（下方 §2.4）
- 内訳パース整合: kind=node 生行数 **8497/腕**（宣言=解析一致）、block 和 213,743.49/87,087.61 + drafter 3,404.58×2（ub 非依存）、ub 移動 **3084**・最大 delta **805,306,368 B**（indexer_sel/kq_mask_qsa ペア）— すべて report §③b と一致

**射程限定（ゲート判定に織り込み。Challenge F-01/F-02 の High 要求を反映）**:
「区間 [4.21, 8.43]」は 2-GPU リグの max-slice 意味論に基づく（meta buffer size は和でなく max — S4-04 教訓）。B60 単機の実体 cb は異なり得る（S4-04 §7 明記）。区間の厳密化には ub=1 級 load 腕が 1 本必要だが未実施（S4-04 では新規実行禁止・ゲートは R2 の数値絞り込みで充足）。10 行判定では「特定=機構・源（qwen35.cpp QSA sel/pool の ctx 次元中間テンソル）、幅=数値区間」という提出側の言い分けを維持すること。

**簿記欠陥（ゲート不変・S4-10 への入力）**: §3 突合表の「合成 34.53–38.74」はスクリプト出力でなく再計算不能（rotation 0.0322 二重計上。正しい再計算値は **34.49–38.71**、C=35.95 は両区間に所属し判定不変）→ **10 行判定に 34.53–38.74 を載せないこと**。詳細は §4 F-06#2。

## 2. 作業2 ゲート: replay 再実行可能・条件ヘッダ・raw — **pass**

**要求（packet 現文）**: replay が**再実行可能**で、条件ヘッダと raw 記録が揃うこと（決定性はゲートにしない・D5）。初期 prefill・追記 prefill・decode・checkpoint を含む。

**証拠行と再抽出結果**:
- 2 回完走 rc=0×2: `S4-07/arc_raw/S4-07_replay2.out:81,102`（`replay_r{1,2} replay END rc=0`）。TOTAL_SESSION 機械可読行が正規表現 `^TOTAL_SESSION wall_s=([0-9.]+) n_requests=([0-9]+)$` に両腕一致（r1 **719.493**/n=4、r2 **718.087**/n=4。`replay_r{1,2}/session_summary.txt` 最終行）
- 内容構成: 4 step = 初期 prefill 61,961 tok → 追記 prefill×3（cache 59,909/75,426/90,906）＋ decode（session_summary・requests.jsonl 一致）。checkpoint イベント 1 行/腕（`checkpoint_events.txt`、create_check の evict WRN・pos 59908・203.245 MiB。S4-06 CR-02 の「判定は raw が入っていること」準拠）
- acceptance/mean len raw 両腕全 step: `acceptance_snapshots.tsv` 4 行/腕（例 r1 step0 0.63846 / 83 / 130 / 2.89）。`session_summary.txt` の ACC/MEANLEN 列様式は S-05 前例（`packet-002/S-05-run/run/baseline/session/session_summary.txt`）と同型（step0-2 が `-` なのも前例同様で機構起因）
- 条件ヘッダ: r1 vs r2 の diff は arm/date/run-id の 3 箇所のみ（`diff replay_r1/conditions.txt replay_r2/conditions.txt` = 変更 6 行・repro G2.3-condiff=6）。env=8 変数・`ZES_ENABLE_SYSMAN=1` 含む・ARCH 指定なし（JIT）。fixture sha 4/4 が S-05 commit 済み fixture バイトと一致（repro G2.2-fixturematch）
- 冪等＝再実行可能: `supersede()` 実装（`S4-05/orch_p004_replay.sh:181-185,207`）＋発火実証 2 行（`S4-07_replay2.out:64,85`）。MARKER ダミー（`MARKER-r{1,2}-superseded-dummy.txt`「Contains NO run evidence」）での経路稼働検証は開示済みで、実測証拠は新規 dir にクリーン（requests.jsonl 4 行/腕・追記汚染なし）。** MARKER は機構テスト用であり測定証拠に数えない — 提出側の申告と整合**
- raw 完備の自己宣言行: post_check「raw齐」×2（`S4-07_replay2.out:83,104`）
- D5 準拠: 出力 sha は step1/2 一致・step0(62k)/step3 相違を **raw 記録のみ**（`output_sha_compare.txt`）。gate3 は INFO rc=0（−0.20% limit +2.0%、`gate3_verdict.txt:1` + `S4-07_replay2.out:108` の D5 明記）。既知の ≥62k 非決定性との整合は raw で足りており、r2 step3 sha `f95bc86d61fc…` は packet-003 S-09 が再現した値と同一（≥62k 経路の既知分布との整合の追加証左。判定材料ではない）
- 再実行の道具立て: ハーネス `run-p004-replay.sh` sha `e7640305…`＝S4-05 正本とバイト同一（S4-03 内コピーも同一）。orch sha `0b5fc4d7…`。selftest local DONE（GPU 非接触宣言付き）+ `ARC-SELFTEST-RC=0`

**スコープ注記**: Test は GPU を持たないため、上記は「完走実績＋機構の実装/発火実証＋記録完全性」による判定。2 回の sha 一致/不一致は D5 に従い判定に一切使用していない。

## 2.3 硬ゲート3（測定条件＝本番形状）— **pass**

**要求**: 測定条件は前提シートの本番形状に一致（硬ゲート3）。env 8 変数・単一逸脱があれば名指し。

**照合対象 6 条件ファイル**（S4-03 A/B=vram ub2048/ub512、C/D=breakdown ub2048/ub512、replay r1/r2）— 全ファイルで以下を機械照合一致（repro G3-* 全 PASS）:
- model `Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf` / drafter ownhead / `-ctk q8_0 -ctv q4_0` / `-sm tensor -ts 6,4` / `-b 4096` / `-np 1` / ctx 262144 / `--ctx-checkpoints 4 --checkpoint-min-step 8192` / DFlash `draft-dflash n-max 3 draft-ubatch 256 dev SYCL0(-devd SYCL0, ngld 99)`
- **env= 本番 8 変数**（`ZES_ENABLE_SYSMAN=1` 含む・機械計数=8・シート §現在の本番前提の 7 変数＋ZES と一字一致）・`GGML_SYCL_DEVICE_ARCH` 0 件＝JIT（`build_mode=JIT (owner-confirmed 2026-12-16)`）
- ub: 生産形状 2048（A・C・replay×2）。ub512 腕（B・D）は**計画 D7 が承認した 2 点設計**で conditions の arm/ub に名指し（逸脱ではなく計画内の測定設計。シート §既知事実の ub 非独立性検証が目的）

**逸脱の数え上げと裁定**（S4-03 逸脱 B の扱い = 本ゲートの委任事項）:
1. **`-lv 4`（C/D 腕のみ）— observability-only。硬ゲート3 に適合すると裁定**。根拠: (a) 既定 verbosity 3 では内訳ログが物理的に出ない機構の実測（A/B サーバログ kind=node **0 件** vs C/D **8,497 件**・repro G1.5-AB-arms-zero。`common_log_default_callback` の INFO→TRACE(4) 写像は S4-03 report §③a にコード根拠）、(b) ログ閾値のみで割当経路ゼロ diff（S4-02 patch レビュー PASS・+37/−0・`git show 0adf435ae --stat` 実測）、(c) 無摂動の実測裏付け（slope +0.0004/+0.0003、製品同一 after 腕比 ≤±12 KiB）、(d) **A/B（slope/R3 証拠の腕）には -lv 4 が無く**逸脱が判定証拠に無汚染、(e) conditions.txt:13 に単一逸脱として明記。C/D は load 専用で推論なし。
2. **`-mg 0` の argv 省略（全腕）** — F-06#4 を検証承認。argv に `-mg` 0 件（repro G3-mg-argv-absent）、main_gpu 既定 0＝本番値と同一の**挙動 no-op** で conditions notes に「behavioral no-op, prod sets it explicitly」と名指し済み。argv レベルでは本番との差分であり、「単一逸脱」の語は厳密には不正確 → S4-10 では「逸脱=observability/no-op 級 3 点（-lv 4・-mg 0 省略・observability env）＋ patch ビルド」と列挙する方が正確。ゲート判定は変えない（形状・割当への影響ゼロが上記根拠で実証済み）。
3. **`LLAMA_RESERVE_TENSOR_LOG=1`（A–D）**: patch の observability env（既定 OFF・env 非空で ON。F-01 準拠の非空設定と observability_env.txt / conditions notes に記録）。
4. **ビルド**: A–D = p004log（sha `47e6b477…` 再照合記録済み。work-1 の設計上の patch ビルド）、replay = bafter-p003（sha `3321b51e…`・D4 照合 `S4-07_replay2.out:3`）。campaign 実測は solid-backends 系という前提シート §現在の本番前提の運用どおり。
- その他 argv 純度: C/D の argv 差分は `-ub` 値と `-lv 4` のみ（repro G3-argvCD-onlydiff=0・G3-lv4-in-argvCD=2）。`-c 262144` 明示はシート記録値（モデル既定 262144）と同一値で形状不変（記録形式の差。S-05 前例と同様）。
- acceptance/mean len（硬ゲート3 の明記項目）: DFlash の decode を含む replay で raw 揃い（§2）。probe 腕は prompt-only 1 completion で前例様式どおり。

## 2.4 計画裁定への適合（逸脱 A・R2・R3・D5）

- **逸脱 A（R3 照合対象=同計器 bbase）**: 承認。S-05 README:53-55 の「絶対値比較不可」裁定が根拠として実在し（再抽出済み）、シート 3 値との乖離（−25.53/−36.37）は bbase 自身も同じ計器差を出すことを slope_check.txt が両方生記録。摂動検出器としては同計器比 +0.0004/+0.0003 ≤ 1.0 のみが発火判定に機能し、**R3 非発火**（補強: 製品同一 after 腕比 ±12 KiB）。ZES=1 の割り当て影響もこの条件で実測ゼロ（after 腕=env 7 と同値±12 KiB）。
- **R2（絞り幅許容）**: 区間提示・in/out 0.00・網羅排除表で充足（§1）。
- **D5**: gate3=INFO・sha 相違=raw のみ・supersede/teardown の扱いにゲート越境なし（§2）。
- **D7**: 2 点（2048/512）・bbase 3 値は参照引用。シート 3 値の生ログ不在は D7 前提でゲート外。
- **R1/guards**: S4-03 7 時点・S4-07 4 時点すべて inactive/pgrep 0/fuser 空/L0≈62 MB（`S4-07_guards_pre/post.out`、`S4-07_replay2.out:63,84`、S4-03 report §①）。競合回避は制約でありゲートではない（計画 R1）— 発火なし。
- **S4-02/S4-06 advisory の反映確認**（dispatch 依頼）: F-01（env 非空）= conditions/observability_env に記録、F-02（キー锚パース）= `parse_breakdown.py:7` の `kind=node idx=… op=… ne=… nbytes=…` 正規表現 + S4-04 §2 注記、F-03（nodes_total 上界）= S4-03 report §③b 注記 + S4-04 突合表を実割当側（cb 実測・probe 増分）基準に構成、CR-02（checkpoint N≥1 普通）= S4-07 §③ の判定文言に反映。**いずれも反映済み**。

## 3. 不能項目・制限

- 不能なし。观测上の限定（判定不能ではない）:
  1. replay の GPU 再走（Test に GPU なし）→ §2 の判定定義で代替済み
  2. シート 3 値 42.6 の生ログ（リポジトリ外）→ D7 で参照引用と裁定済み値。本検証のいかなる数値も 42.6 の再計算に依存しない（LSQ はシート記載値からの再導出）
  3. S-09 の 3 別値再現などの前世代文脈は raw 参照のみ（本 packet のゲート入力にしない）

## 4. S4-09（Challenge）引き継ぎ F-06 の検証結果

| # | 主張 | 本検証 |
|---|---|---|
| 1 | analyze_s404.py が「all values re-derived」申告で `unaccounted` をハードコード | **実在**（実 line は **:93**。引き継ぎの :159 は不正確）。値 16070/14445 は生ログ Meta 行と独立一致（repro G1.2-unacct*）→ 無害・申告と実装の不一致のみ。`-mg` 等 anchor と併せ repro で直接検証可能にした |
| 2 | 突合表「合成 34.53–38.74」は rotation 0.0322 二重計上で再計算不能 | **実在**。再計算 **34.49–38.71**（34.53/38.74 は rotation 2 計上で丸め一致）。C=35.95 は両区間所属で**判定不変**。S4-10 で 34.53–38.74 を流用禁止 |
| 3 | S4-07 §④ の再現コマンドパス `replay_r1/session/conditions.txt` が workspace バンドル（フラット）と不一致 | **実在**（Arc 側レイアウトの记述）。正しいパス `arc_raw/replay_r{1,2}/conditions.txt` で repro に収録 |
| 4 | `-mg 0` 省略は argv レベルで全腕の本番差。「単一逸脱」数えは S4-08 が並べて数えること | **反映**。§2.3 で 4 点に拡張列挙し、うち影響ゼロを根拠付きで裁定 |
| 5 | `build_attn_qsa :462` は呼出箇所（定義 :673）。`:527` は正しい | **実在**（git show 実測）。S4-10 は行番号を訂正 |

Challenge の F-01/F-02（「残差 0.00」「out-of-reserve 0.00」の射程）は §1 射程限定としてゲート判定に織り込み済み。

## 5. 観察（非ゲート・S4-10 申し送り）

- S4-03 report §④表の patched 腕 r2=**0.675408** は raw slope.txt の 0.675401 と第 6 位の写り込み違い（0.675408 は bbase ub2048 の値）。表示のみ・判定不変
- S4-03 report §③c の 1088.01 MiB 行の所在記述は server.log.gz（tensor_locations.txt には生成行と GGUF 設定行のみ。`zgrep -n` での再抽出コマンドは report 記載どおりで成立）
- S4-03 A/B conditions notes の「production shape, NO deviation」は同 notes 内の -mg/observability 記述と文言が緊張（§2.3 の列挙が正しい）
- `session_summary.txt` の ACC_STEP が step3 のみ数値なのは S-05 前例と同様のハーネス様式（v3.1 機構バイト同一の範囲）

## 6. 再現

```sh
cd campaign/packets/logs/packet-004/S4-08
bash repro_s408.sh        # 読み取りのみ・/tmp/opencode に一時作業。最終行 "S4-08 REPRO: ALL CHECKS PASS"
diff <(bash repro_s408.sh) repro_output.txt   # 本検証保存出力との一致も確認可
```
