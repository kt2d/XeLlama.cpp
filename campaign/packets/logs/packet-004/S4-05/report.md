# S4-05 報告 — session replay 定常化スクリプト（GPU なし・selftest のみ）

- 実施: 2026-12-16 12:10Z〜13:05Z / Implement（Row dispatch）
- 受理条件の正本: `.workflow_doc/10_plan.md` v1 §Task Breakdown S4-05 行（Requirements/Constraints/D2/D5/Risks 拘束力あり）
- 証跡: `campaign/packets/logs/packet-004/S4-05/`（本ファイルが地図。証跡 commit は `campaign-2026-12` 直接・D6 前例・push しない）
- Arc 生ログ所在: `/mnt/nvme/XeLlama.cpp/.packet002/p004-run/`（新規作成。`p003-run/` ほか既存には非干渉）
- **GPU 接触ゼロ**（モデル読み込み・推論・ポートバインドなし。llama-server 起動ゼロは実行前後の
  pgrep=0 実測で証跡。Arc では bin 実行なし。L0 サンプラの読み取りのみ S3-02 前例どおり）

## 0. 成果物一覧（何が実行されるものか）

| ファイル | 中身 |
|---|---|
| `campaign/run-p004-replay.sh`（実行版。本ディレクトリに同 sha コピー） | ハーネス正本 v3.1（`b1fea582…f51359`）のコピー＋文書化した最小 diff（R0〜R6、hunk 11 個）。sha256 `e7640305d9207feb5ab9756715af7892b29fad497a0819a4bb230866d0baec37`。**正本 `campaign/run-topk-mask-v3.sh` は非変更**（sha 再実測一致） |
| `campaign/orch_p004_replay.sh`（実行版） | replay ドライバー（selftest/fixture-check/guards-check/dryrun/replay `<arm>`/replay2/gate3）。受理条件①〜⑤はこの2ファイルの組合せがコード。sha256 `0b5fc4d78b4a5d77c31861b682dab11794f06d89daa6a211f6189f417f8ec594` |
| `harness-diff-vs-v3.1.patch` | 正本 vs replay 版の unified diff（S4-06 のレビュー対象。全 hunk = R0 ヘッダ注記＋R1〜R6 のみ） |
| `selftest_local.txt` | workspace sandbox の selftest 生ログ（RC=0） |
| `arc_evidence/selftest_arc.txt` | Arc 機 on-host selftest 生ログ（`ARC-SELFTEST-RC=0`） |
| `arc_evidence/guards_shas_audit_arc.txt` | guards-check PASS・Arc 側スクリプト sha 一致・nest clone HEAD/共有ツリー HEAD 前後不変・llama-server プロセス 0 |
| `arc_evidence/argvprobe/{canon_default,p004_default}/argv.txt` | fake-binary argv プロブ実ファイル（45 語・バイト一致） |
| `arc_evidence/conditions/conditions-p004_default.txt` | replay 版 conditions() の実生成物（④の証拠） |

正本 harness の所在同一性（dispatch の sha 対応）: `b1fea582…f51359` は
`campaign/run-topk-mask-v3.sh`（v3.1 正本）。`logs/packet-002/S-05-run/run-topk-mask-v3.sh` は
v3.1 修正**前**の pinned コピー（`84104ed0…`。result-002 §修正記録どおり）であり、diff 基点は正本側の `b1fea582…` を使用した。

## 1. 受理条件①: 初期 prefill＋追記 prefill×3＋decode＋checkpoint

- replay 実行経路 = 正本 v3.1 の `phase_session` **そのまま**（diff の中に phase_session 本体への hunk は
  R3 の追記部のみ。step0〜append の呼び出し・ask.py 引数・start_server は非変更）。
  初期 prefill = step0（fixture 実測 61,961 tok ≈62k）、追記 prefill = `SESSION_APPENDS=3`
  （orch で固定 export。step1/2/3 は +15,517 tok ずつの追記で `cache_n` が再利用証拠）、
  decode = 各 step 128 tok（`temperature 0`）。
- checkpoint 設定 `--ctx-checkpoints 4 --checkpoint-min-step 8192` はサーバー起動 argv に含まれることを実測:
  fake-binary argv プロブ 45 語のなかに `--ctx-checkpoints 4 --checkpoint-min-step 8192`（`arc_evidence/argvprobe/p004_default/argv.txt`）。
  conditions ヘッダにも同旗印が echo される（`conditions-p004_default.txt`）。
- checkpoint **イベント**の raw 記録（S4-07 の受け取り口として先に用意）: サーバーログの
  `grep -in checkpoint` を `session/checkpoint_events.txt` に全文＋件数を `session_summary.txt` の末尾に
  `checkpoint_event_lines=N` として追記（R3）。正直注記: 本番 verbosity（v=3）では checkpoint ライフサイクル
  （create/restore）は SRV/SLT_**TRC** で出力されず、WRN 可視は evict 系のみ。S-05 実ログの該当行数は 0
  （`logs/packet-002/S-05-run/run/baseline/session/server.log` 実測）。よって N=0 は妥当な実測値であり、
  設定の証拠は conditions ヘッダと argv プロブが担う（イベント量を増やしたい場合は verbosity 変更=摂動になるので本 step では行わない）。

## 2. 受理条件②: acceptance / mean len を raw 記録

- 機構は v3.1 のまま（byte-identical）で、run ごとに次が生ログとして残る（orch `post_check` が**全ファイル存在をゲート**し、1 つでも欠けたら rc=5 で落とす）:
  - `session/requests.jsonl` — step ごとの wall/prompt_n/cache_n/**content_sha256**（D5 の「sha は raw に記録」の受け皿）
  - `session/acceptance_snapshots.tsv` — step 後の最新 `draft acceptance = … mean len = …` スナップショット
  - `session/acceptance_lines.txt` — サーバーログの全 acceptance 行（差分算出の raw）
  - `session/session_summary.txt` — step 表（ACC_STEP/MEANLEN_STEP 列=step 差分）
- 期待形状の実測前例: S-05 baseline（wall 739.6s・step0 351.3s・acceptance 行あり）。

## 3. 受理条件③: TOTAL_SESSION 機械可読＝以後のゲートに組み込める形

- **インターフェース（明記）**:
  - 出力先: `$OUT/<arm>/session/session_summary.txt`（固定様式）
  - 行形状（正規表現）: `^TOTAL_SESSION wall_s=([0-9.]+) n_requests=([0-9]+)$`（単位=秒。n_requests=SESSION_APPENDS+1）
  - 判定コンシューマ: `sh run-p004-replay.sh gate3`（=新規 `$TOOLS/gate3.py`）。入力 2 arm の TOTAL_SESSION を読み、
    **v3.1 compare.py gate3（正本 L622-645）と同一のパーサ・同一の許容ロジック**（`pct <= WORSE_LIMIT_PCT`、既定 2.0）で
    `[PASS|FAIL] gate3 session total time a -> b (%+0.2f%%…)` 1 行＋`gate3_verdict.txt`、exit 0 iff PASS。
  - 以后の packet は `BASE_OUT/AFTER_OUT/ARM1/ARM2/WORSE_LIMIT_PCT/CMP_OUT` を渡すだけで同じ器を使える。
    生ログ内の同一正規表現は v3.1 compare もそのまま食べる（出力ツリーの形は v3.1 と互換）。
- 自己証明: harness selftest に gate3 の PASS 側（+1.00% ≤ 2.0 → exit 0）と FAIL 側（+1.00% > 0.5 → exit 1）の
  両面テストを追加（R5）。local・Arc 両 selftest で OK。
- **D5 の徹底**: `replay2` の r1-vs-r2 gate3 比較は INFO 行としてのみ出す（非 0 でも series を止めない。
  「出力 sha 一致/再現性はゲートではない。≥62k 非決定性は本 packet スコープ外」をログ行に明文化）。
  work2 のゲート判定自体は「2 回完走＋条件揃い＋raw 揃い」（post_check）であり、sha 一致を要求しない。

## 4. 受理条件④: 条件ヘッダ完備（env 8 変数・D3）

- 10_plan v1 の観察（「v3.1 conditions テンプレは旧 build_mode 文言・env 7 変数。S4-05 で追随更新」）どおりをこの step で実施（ドリフトでなく前提シート v1 記録補完への追随）:
  - `build_mode=JIT (owner-confirmed 2026-12-16)`（R1。p003 H1 と同一文言）
  - env 8 変数: 従来 7 + `ZES_ENABLE_SYSMAN=1`（R2。既定エクスポート＋`env=` 行に 8 項目）
  - `env8_note=…PROD-DIFF vs packet-003 series（env 7・ZES off 計測）` 行で packet-003 系列との差を conditions に名指し（D3 の要求）
- 目視でなく機械チェック: selftest が probe conditions から (a) build_mode 文言 (b) `env=` 行の `=` 個数=8
  (c) ZES の存在を grep 照合してはじく（`[P004R] OK ④` 実ログ・local/Arc 両 PASS）。
- 硬ゲート3 の他項目（モデル・KV `-ctk q8_0 -ctv q4_0`・`-sm tensor -ts 6,4`・`-b 4096 -ub 2048`・
  `-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192`・DFlash 行・bin_sha・notes）は v3.1 由来で揃う
  （`conditions-p004_default.txt` 実ファイル）。`-mg 0` は本番 environ の記録だが既定値 0 と同一なので
  argv 省略は挙動 no-op（`--main-gpu` default 0 を arg.cpp で実測確認）。この解釈は orch の ARM_NOTES に
  毎回乗せ、S4-06/S4-08 が conditions だけで追えるようにした。

## 5. 受理条件⑤: 出力パスの冪等（再実行可能）

- 出力は `$OUT/<arm>/` の固定パス（`session/` 配下のファイル名も固定様式）。
- v3.1 の requests.jsonl は run 内 append 設計のため、**dirty ディレクトリの再利用は冪等性を壊す**。
  対策として orch の `supersede` が再実行時に既存 dir を `<arm>.superseded-<UTC>` へ退避してから新規ツリーで走る
  （前 run の証拠は消さず保存。v3.1 機構本体には手を入れない）。
- 同一 replay の 2 回 run（S4-07）は別 arm 名（replay_r1/replay_r2）なので通常衝突しない。supersede は
  中断後の再走・手動再実行の安全弁。
- 注意（正直記録）: supersede/post_check の実行時検証は GPU run を要するため本 step では未実施（コードと
  `bash -n` のみ）。S4-06 のレビュー項目③に該当。退避は `mv` 1 行のロジック。

## 6. session 機構の改修 diff（D2: バイト同一が既定）

- diff: `harness-diff-vs-v3.1.patch`（正本 1032 行 → replay 版 1173 行。hunk **11 個**）:
  | hunk | 内容 | 機構への影響 |
  |---|---|---|
  | R0 | ヘッダ注記（p004-replay 版である旨・diff 一覧・gate3 インターフェース契約） | なし |
  | R1 | BUILD_MODE 既定 → JIT(owner-confirmed) | conditions 文言のみ |
  | R2×2 | ZES エクスポート＋conditions env 8 変数化・env8_note | サーバー env のみ（D3 の目的）。argv 不変 |
  | R4×2 | gate3.py 新規（PY_CMP の後に純粋な挿入）＋cmd_gate3 | compare.py は非変更 |
  | R3 | phase_session の**末尾に** checkpoint_events/fixture_shas/TOTAL_SESSION 後追記 | step 呼び出し・summarize は非変更 |
  | R5 | selftest に gate3 両面テスト追加 | 検証コードのみ |
  | R6×2 | usage 追記・case に gate3 追加 | 既存コマンド非変更 |
- **サーバー起動 argv は正本 v3.1 とバイト一致**を目視でなく実測: fake-binary argv プロブで
  canon_default（Arc の `s09-control/run-topk-mask-v3.sh`・sha `b1fea582…` 確認済み）と p004_default の
  45 語が一致（`arc_evidence/argvprobe/`・local sandbox でも同一結果）。
  = session 機構（初期 prefill→追記→decode→acceptance 抽出→TOTAL_SESSION）の改修はゼロ。
- 埋め込み python 6 種（fixtures/ask/summarize/slope/l0/compare）は非変更（patch に hunk なし）。gate3.py のみ新規。

## 7. on-host selftest PASS（GPU 非接触・共有ツリー非汚染）

`arc_evidence/selftest_arc.txt`（host=ryzen-5600、12:59:2xZ、`ARC-SELFTEST-RC=0`）:

- `bash -n`/`sh -n` OK・replay 版 harness sha が期待値 `e7640305…` と一致
- ハーネス内蔵 selftest（py_compile 6→7 種・fixtures 生成・synthetic compare 全 PASS・gate3 PASS/FAIL 両面・SELFTEST OK）
- L0 サンプラは実機動作（used=62,021,632 = アイドル基線。モジュール監査 B60 24 GiB + A770 16 GiB keep=1）
- argv プロブ: canon 45 語 == p004 45 語 BYTE-IDENTICAL
- ④機械チェック: build_mode/env 8/ZES/env8_note OK
- fixture-check: 再生成 10 ファイルが S-05 bundle 実ファイル sha256 と全一致（session-step0..3 含む）
- guards-check PASS（`guards_shas_audit_arc.txt`）: service=inactive / pgrep=none / fuser=empty / L0_used=62,017,536
- 前後監査: nest clone HEAD=`0adf435ae` 不変・共有ツリー HEAD=`431b7ccf4` 不変・llama-server プロセス 0・
  Arc 側スクリプト sha が workspace 版と一致。**git 書き込みゼロ**（`.packet002/p004-run/` は git 管理外の素のディレクトリ）

## 8. 見積の実測更新（根拠）

| 段階 | 計画見積 | 更新見積（根拠） |
|---|---|---|
| S4-05 自体 | 30–60分 | **~50 分**（作成・local selftest ~25 分＋Arc 接続〜証跡収集 ~25 分。無音なし） |
| S4-07 replay 1 本 | — | **17–21 分**（load 2–4 分＋session wall 739.6s=S-05 実測＋guards/supersede/teardown） |
| S4-07 replay2 | 35–50分 | **35–50 分**のまま（2 本＋sleep 20s＋INFO gate3 <1 分）。最長無音 ~7 分（load＋step0 62k pp 351.3s 実測） |
| selftest（S4-07 内 prep） | — | Arc 実測 ~1 分（fixtures 再生成込み） |

## 9. 逸脱・決定・教訓（Design Arbitration）

1. **gate3 の単独コマンド化**（R4）: v3.1 compare は gate1/2/capacity も要求するため「以後の packet が
   session 総時間だけ食べる」器として単独ゲートにした。ロジックは compare.py gate3 と同一パーサ・同一許容
   （header に契約明記）。compare.py 自体は非変更。
2. **gate3 の replay2 内利用は INFO のみ**: D5（決定性はゲートにしない）をコードで担保。work2 ゲートは
   post_check（完走＋条件＋raw）。sha は requests.jsonl content_sha256 と fixture_shas.txt に raw 記録。
3. **checkpoint イベントは「あるものを撮る」方針**（§1 注記）: verbosity を上げて TRC を出す案は
   計測対象（session 総時間）への摂動になるため不採用。設定証拠は argv プロブ＋conditions。
4. **冪等性は supersede（退避）で実装**（§5）: 上書き削除は証拠を壊すため不採用。
5. **dummy MODEL/DRAFTER は argvprobe 間で共有**（local 初回 selftest で `-m/-md` のパス差が diff に出て露見。
   機構差ではなくプロブ側の欠陥で、共有ディレクトリ化して解決。教訓: 同一性プロブは比較対象外の語を
   プロブ間で共有するか正規化してから diff を取る）。
6. **canon プロブは s09-control の正本コピー**（`b1fea582…` 実測一致）を既定とし、見つからない場合のみ
   WARN スキップ（S3-02 前例同様）。off-host では `CANON=` で workspace 正本を指せた（local 実測済み）。
7. 認証: Arc 機パスワードはオーナーが本セッション内で提供（前例運用）。`sshpass -e`＋SSH ControlMaster
   （作業後に `-O exit` 実査済み）。**認証情報は証跡・リポジトリ・ファイルに未記録**。

## 10. S4-06（レビュー）への申し送り

- レビュー対象: `run-p004-replay.sh`（=diff パッチの全 hunk R0〜R6）と `orch_p004_replay.sh`。
- 計画受理条件①〜⑤の対応箇所: ① §1（phase_session 本体非変更＋argv プロブ）② §2（post_check ゲート）
  ③ §3（正規表現・exit-code 契約・両面 selftest）④ §4（機械チェックログ）⑤ §5（supersede。実行時未検証＝正直記録）。
- 見るべき争点: (a) R3 の後追記が session_summary.txt の機械可読性を壊していないか（TOTAL_SESSION 行は
  正規表現アンカーで無傷。追記は末尾 2 行）(b) gate3.py と compare.py gate3 の等価性 (c) supersede の
  mv 競合（同一秒連打）(d) guards の read-only 性 (e) orch の env が run 時に 8 変数になる経路
  （harness R2 が export・orch も同じ既定で export）。
- S4-06 も GPU なし・読み取りのみで足りる。Arc 側は `.packet002/p004-run/`（selftest 生成物済み）。

## 11. S4-07（実測系列 B）への申し送り

1. Arc 機で: `cd /mnt/nvme/XeLlama.cpp/.packet002/p004-run && nohup bash orch_p004_replay.sh replay2 > replay2.out 2>&1 &`
   （`prep` が verify_bin→harness selftest→fixture-check を毎回先に走る。`SKIP_SELFTEST=1` は使わない）。
2. bin は bafter-p003 `3321b51e…3122f` 固定（D4）。ドリフト時は exit 4 → 基点フルビルドフォールバック
   （`BIN_OVERRIDE`/`BIN_SHA_OVERRIDE` で切替・切替事実を conditions notes に残す）。
3. run 前の service/消費者/アイドル確認は orch `guards` が S4-03 と同一手順で実施（検出して止まるだけ。
   本番起動・停止はしない）。**昇格後 restart 未確認の件（R1）も guards が検出**（active なら exit 2）。
4. ゲート判定はログで: 2 本の `session_summary.txt` に TOTAL_SESSION＋n_requests=4、conditions 8 変数、
   acceptance/mean len raw、checkpoint_event_lines、（INFO gate3 は判定に使わない・D5）。
5. 中断後の単腕再走は `bash orch_p004_replay.sh replay <arm名>`（supersede で前回分は退避される）。
