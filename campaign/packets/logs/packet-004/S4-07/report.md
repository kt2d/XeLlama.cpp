# S4-07 — GPU 実測系列 B: replay 2 回 run（実施レポート）

- 実施: 2026-12-16 / Implement（Row dispatch launch #33）
- 受理条件の正本: `.workflow_doc/10_plan.md` v1 §Task Breakdown S4-07 行（D4/D5・R1/R5/R6 拘束）
- 入口: Arc 機 `/mnt/nvme/XeLlama.cpp/.packet002/p004-run/` で `bash orch_p004_replay.sh replay2` のみ
  （CR-03。ハーネス単体起動なし・`SKIP_SELFTEST` 不使用）。orch sha `0b5fc4d7…`・harness sha
  `e7640305…` は workspace 現物と一致実測（S4-05 実行版のまま無改変）。

## 結果の要旨

**2 回完走（rc=0×2）＋条件揃い＋raw 揃い = 作業2 ゲート充足。**
D4 フォールバック不要（bin sha ドリフトなし）。停止条件（R1 実測窓）非発火。
本番 llama-server は run 前/中/後すべて inactive、昇格後 restart なしの事実を実測で残した。

| Run | START→END (UTC) | rc | TOTAL_SESSION wall_s | n_requests | step0/1/2/3 (s) | checkpoint_event_lines |
|---|---|---|---|---|---|---|
| replay_r1 | 20:02:11 → 20:14:28 | 0 | **719.493** | 4 | 342.988 / 117.663 / 124.902 / 133.940 | 1 |
| replay_r2 | 20:14:48 → 20:27:03 | 0 | **718.087** | 4 | 342.337 / 117.500 / 124.760 / 133.490 | 1 |

replay2 全体 20:02:10 → 20:27:03 = **24 分 53 秒**（見積 35–50 分より速い。page cache warm で
load ≈16 秒/server、S4-03 教訓どおり）。無音最長は step0 pp ≈343 s（見積 ~7 分以内）。
S-05 前例（wall 739.6 s・step0 351.3 s）との差は −2.7% / −2.4%（計器同型の範囲内、INFO）。

## ① guards 実測（run 前 / 間 / 後）

同一手順 = `orch … guards-check`（read-only）。`arc_raw/S4-07_guards_pre.out` / `S4-07_replay2.out` / `S4-07_guards_post.out`。

| 時点 | service | pgrep llama-server | fuser /dev/dri | L0 used |
|---|---|---|---|---|
| 前 20:01:55Z | inactive | 0 | 空 | 62,021,632 B（≈62.0 MB・閾値 1 GiB） |
| 間 r1 20:02:11Z | inactive | 0 | 空 | 62,021,632 |
| 間 r2 20:14:48Z | inactive | 0 | 空 | 62,017,536 |
| 後 20:32:06Z | inactive | 0 | 空 | 62,021,632 |

R1 非発火（オーナー依頼なし）。後実測: teardown 済み（llama-server procs 0）、本番 service は
inactive のまま（restart しない）。共有ツリー `/mnt/nvme/XeLlama.cpp` HEAD は前後
`431b7ccf488da084f5689ec07ee78adc39789754` で不変・git 書き込みなし。

## ② bin sha 照合と D4 フォールバック

- 事前直接実測 19:58Z + orch `verify_bin` 20:02:10Z の 2 回とも
  `3321b51ee10c9da74afd7e726f46028e7828d05a59d45465f61f0d21b823122f` = D4 期待値と一致。
- **ドリフトなし → フォールバック（基点フルビルド）不使用**。nest clone HEAD `0adf435ae` 不変。

## ③ 完走状態と raw

各 run の `session/`: conditions.txt・requests.jsonl・acceptance_snapshots.tsv・acceptance_lines.txt・
checkpoint_events.txt・fixture_shas.txt・session_summary.txt（TOTAL_SESSION 機械可読行）・server.log(.gz)。
post_check（orch）が両腕で「raw齐」を宣言（`acc-snap rows=4, checkpoint_event_lines=1`）。

- acceptance / mean len raw（両腕・全 step）: `acceptance_snapshots.tsv`（例 r1: step0 0.63846/83/130/2.89 …）。
- checkpoint イベントは両腕 1 行 = `slot create_check … erasing old context checkpoint (pos 59908, 203.245 MiB)`
  の evict WRN（S-05 の実績 1 行と同型。S4-06 CR-02 の「N≥1 も普通・判定は raw が入っていること」）。
- server.log: GGML_ASSERT/abort 0。W は起動定型（API key・params_fit SPLIT・MTP 未使用 tensor）のみ。
- fixture sha: orch fixture_check が 10/10 == S-05 bundle bytes を run 前に照合済み。

## ④ 条件ヘッダの一致状況と出力 sha（raw 記録・判定ではない）

- conditions r1 vs r2 の diff は `arm=` / `date=` / notes 末尾の run-id の 3 箇所のみ（実質一致）。
  両腕 `build_mode=JIT (owner-confirmed 2026-12-16)`・`env=` 8 変数（機械計数 8、`ZES_ENABLE_SYSMAN=1` 含む）
  ・`env8_note` PROD-DIFF 記録・`bin_sha=3321b51e…` 全一致（再抽出:
  `diff arc_raw/replay_r1/session/conditions.txt arc_raw/replay_r2/session/conditions.txt`、
  `grep '^env=' …/conditions.txt | tail -1 | tr ' ' '\n' | grep -c '='` → 8）。
- 出力 content_sha256（r1 vs r2、`arc_raw/output_sha_compare.txt` に全 sha 生記録）:
  **step1・step2 は一致 / step0（62k 初期 prefill の decode）と step3 は相違**。
  D5 によりこれはゲート判定ではなく raw 記録のみ（≥62k の run-to-run 非決定性はスコープ外・R5）。
  相違パターンは packet-003 の既知非決定性（62k 超過経路）と整合的で、作業2 の不成立を意味しない。

## ⑤ ゲート確認行の実在（replay2.out より）

- supersede 行 ×2: `superseded previous replay_r{1,2} run dir -> …/replay_r{1,2}.superseded-20261216T200211Z / …T201448Z`
- post_check raw 揃い行 ×2（§③）
- gate3 INFO 行: `[P004R] INFO gate3 replay_r1 vs replay_r2 rc=0 (informational ONLY - D5 …)`、
  本体比較行 `[PASS] gate3 session total time 719.5s -> 718.1s (-0.20%, limit +2.0%) n_requests=4/4`
  （保存は replay2.out と `gate3_verdict.txt` の両方。verdict ファイルは `$OUT` ルートで replay2 ごとに上書きされる — 申し送り④）。
- 抽出ファイル: `arc_raw/gate_lines_extract.txt`（再抽出:
  `grep -E "superseded previous|post-check.*raw齐|INFO gate3|REPLAY2 done" arc_raw/S4-07_replay2.out`）。

## 方法の注記（開示）

- **supersede 経路の稼働検証**: replay 初走のため前回 dir が存在せず、supersede 行は自然には
  出なかった。ゲート確認項目（申し送り②）を満たすため、両腕に**ダミー dir を仕込んで**（中身は
  MARKER-dummy.txt のみ・run 証拠ゼロを明記）replay2 の正規経路で発火させた。移動先
  `replay_r{1,2}.superseded-<UTC>` は Arc 側に保持され、MARKER は `arc_raw/MARKER-r{1,2}-superseded-dummy.txt`
  に回収。その後 2 腕の実 run は新規 dir にクリーンに書かれている（requests.jsonl の追記汚染なし —
  n_requests=4 が各走で成立）。GPU コストゼロで冪等機構の実稼働証拠を得た方法として開示する。
- CR-01（同一 UTC 秒の supersede ネスト mv）: 2 回の supersede は約 12 分 37 秒差で、事象は観測されなかった。
- prep() の設計上、replay2 内 selftest はハーネス selftest（SELFTEST OK）までで、argv バイト同一
  プロブ（orch selftest 相当）は再走していない。実行版 2 スクリプトの sha が S4-05 記録・S4-06
  審査対象と一致しているため、バイト同一性の証明は S4-05/S4-06 が有効（機構は触れていない）。

## 逸脱

なし（本番形状・env 8 変数・既定 verbosity のまま。ログ解析用の追加腕なし）。

## 既知の限界

- needle_code_found は session 走では None（session fixture は needle 検索対象外の実装。raw のまま）。
- step1/2 sha 一致は「再現可能」の証明ではない（D5 の射程どおり、n=2・同一ホスト・連続 window のみ）。
  ゲート文言は「再実行可能」であり、その定義（2 回完走＋条件揃い＋raw 揃い）で判定した。

## 転記用ログ行（Row への提案。本 Agent は 00_project_state.md / 90_next_actions.md に書き込まない）

- 2026-12-16 S4-07 回収。replay 2 回完走（rc=0×2・TOTAL_SESSION 719.493/718.087 s・n=4・窓 24m53s）。
  guards 前/間/後すべて inactive+L0≈62MB（R1 非発火・teardown 確認）、bin sha 3321b51e… ドリフトなし
  （D4 フォールバック不使用）。条件ヘッダ arm/date/run-id 差分のみ一致・env 8 変数（ZES 込み）機械照合。
  出力 sha は step1/2 一致・step0(62k)/step3 相違を raw 記録（D5・ゲート非対象）。supersede 行×2
  （ダミー仕込みで経路稼働検証・MARKER 保存）・post_check raw 揃い行×2・gate3 INFO rc=0（−0.20%）実在。
  教訓: 入口 orch のみで 24 分 53 秒（見積 35–50 分）—warm cache load ≈16 秒。証跡=本 commit（campaign-2026-12・
  push なし。sha は TASK-S4-07.md と git log で確定させること—report 内への sha 自己参照は首絞めになるためしない）。
