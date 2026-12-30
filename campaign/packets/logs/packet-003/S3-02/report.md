# S3-02 報告 — run スクリプトと腕マトリクスの作成（GPU 実行禁止・on-host selftest のみ）

- 実施: 2026-12-16 00:31Z〜01:02Z / Implement（Row dispatch）
- 受理条件の正本: `10_plan.md` v2 §Task Breakdown S3-02 行（Requirements/Constraints/D2/D3/Risks 拘束力あり）
- 証跡: `campaign/packets/logs/packet-003/S3-02/`（本ファイルが地図。commit `dfca67144` on `campaign-2026-12`、
  D6 直接・push 不能でよい）。Arc 生ログ所在: `/mnt/nvme/XeLlama.cpp/.packet002/p003-run/`
- **GPU 接触ゼロ**（モデル読み込み・推論・ポートバインドなし。列挙のみ許可済み項目は §5 を参照）

## 0. 成果物一覧（何が実行されるものか）

| ファイル | 中身 |
|---|---|
| `run-p003-arms.sh` | ハーネス正本 v3.1 のコピー＋文書化した最小 diff（H1〜H4）。sha256 `8b4d17d2…018a533c`。**正本 `campaign/run-topk-mask-v3.sh`（b1fea582…）は非変更** |
| `orch_p003.sh` | オーケストレーター（selftest/dryrun/phase1/phase2 他）。受理条件①〜④はこのファイルがコード |
| `p003_verdict.py` | 判定スクリプト。≤34k 停止条件（exit 3）と不完全証拠（exit 4）と ≥62k 腕別 STABLE/MOVES 表。`selfcheck` サブコマンドで exit-code 契約をそれ自体が検証 |
| `harness-diff-vs-v3.1.patch` |正本 vs p003 版の unified diff（S3-03 のレビュー対象。全 hunk = H0 ヘッダ注記＋H1〜H4 のみ） |
| `arc_evidence/` | Arc 機での on-host selftest・guards・fixture 検証・list-devices の生ログ＋ argv/conditions プロブ実ファイル |
| `selftest_local.txt` | workspace 側 sandbox の selftest 生ログ（Arc 証跡の下支え） |

Arc 機 `/mnt/nvme/XeLlama.cpp/.packet002/p003-run/` に 3 スクリプトを scp 済み（sha 一致は
`arc_evidence/selftest_arc.txt` のハッシュ行と転送時実測。実行時に同ディレクトリ `run/` へ
tools/fixtures を生成する（生成済み）。

## 1. 受理条件①: accuracy repeat-control のカバー

- `orch_p003.sh phase1` = **bbase×2（bb_rep1/2）・after×2（af_rep1/2）** をハーネス `accuracy` 位相で直列実行。
  腕 bin と sha は S3-01 受け渡し値（bbase `3047c467…ea04ed` / after-p003 `3321b51e…3122f`）。
  各 run 前に `verify_bins`（sha256 再照合、ドリフトで exit 4）＋ §3 の guards。
- 4 本とも**逸脱ゼロの本番形状**（ARM_NOTES に「NO deviation」を明記、conditions に反映）。
- 腕内判定は bb_rep1 vs bb_rep2 / af_rep1 vs af_rep2（全 6 ID の content_sha256）、
  腕間は bb_rep1 vs af_rep1 を**情報行**として verdict に記録（.packet 停止条件は「run-to-run 不安定」であり
  腕間不一致はゲート審査事項＝S3-04/S3-06 判断、よこしまな回避をしない）。
- bb の対は bb_rep2 直後に早期判定（不安定なら after×2 を走らせない＝「その時点で止める」）。

## 2. 受理条件②: 62k step0 単独 run ×3腕×2回

- 新ハーネスコマンド `session0`（diff の H4）= step0 単独。呼び出し経路は `phase_session` の step0 と同一
  （同一 ask.py 呼び出し・同一 start_server・同一 acceptance snapshot。append を走らせないだけ）。
- **3 腕 ×2回 = 6 run**、全て **bbase** バイナリ。
  - 決定（Design Arbitration）: フェーズ2 のバイナリを bbase に固定した根拠 —
    D4 の参照が「既存 bbase 3 サンプル（S-05 baseline + S-09 ctrl1/ctrl2、再走しない）」であり、
    参照との比較可能性はバイナリ同一を要求する。F-01 は (b) 決着済みで、対象現象は baseline 自身のもの。
    after 腕を混ぜると「バイナリ＋逸脱」の 2 変数混入になり D2/D3 に反する。
- 単一逸脱マトリクス（dryrun 表の実測出力が `arc_evidence/selftest_arc.txt` に証跡として残る）:

| 腕 | 逸脱 1 件 | 他ノブ |
|---|---|---|
| dfoff | DFlash off（`DRAFT_ON=0` → drafter/spec 引数のみ消える。argv プロブで 12 語の削除を確認。acceptance 概念消滅＝R5 より sha 安定性のみに使用） | 本番同一 |
| sdev | テンソル分割→単一デバイス（`-sm tensor -ts 6,4` → `-sm none -dev SYCL0`。argv プロブで該当 4 語の置換のみを確認。**SYCL0 = Arc Pro B60 24 GB は `--list-devices` で実測確定**） | 本番同一 |
| spfa0 | `GGML_SYCL_SPARSE_FA=0`（argv は本番と同一。env 行のみ変化。diff の H2 で上書き可能化） | 本番同一 |

- **R1（sdev が 62k で収まらない）のコード化**: ctx ラダー `262144→131072→98304→81920→73728→65536`
  の降順試行（65536 = step0 61,961+128 の下限）。失敗ごとに `run/sdev_<rep>_loadfail_ctx<c>/` として
  OOM 証拠を保持し、**初めて収まった ctx が実測最大**として conditions/START 行に残る。
  rep2 は rep1 の収まった ctx を同一条件として再利用。全滅なら腕を落とさず
  「CANNOT-EVALUATE＋証拠」で verdict に書く（p003_verdict.py phase2）。
- 全 run の conditions はハーネス `conditions()` 生成（モデル・KV・split・ub・ctx・env 7 変数・
  dflash 行・`build_mode=JIT (owner-confirmed 2026-12-16)`・bin_sha・notes）。
  acceptance/mean len は session0 でも summary/acceptance_snapshots で raw 記録（dfoff 腕は NA 行＝R5どおり）。

## 3. 受理条件③: 各 run 前の確認（guards 関数・on-host 実測 PASS）

`s3-run/orch_p003.sh guards-check` として単独実行可能。Arc 実測（`arc_evidence/guards_check_arc.txt`）:

```
guards[manual-check] OK: service=inactive pgrep=none fuser=empty L0_used=62025728 who=[]
```

- `systemctl is-active llama-server.service` が active なら exit 2（起動・停止は一切しない。read-only）
- `pgrep -x llama-server` 在れば exit 2（ハーネス内部の同一ガードと二重）
- `fuser /dev/dri/*` 出力在れば exit 2
- L0 サンプラ（ハーネス内蔵 l0_vram.py）が `OK used=` を返さず、used ≤ 1 GiB（アイドル基線 62.0 MB =
  S-05/S-09 と同値。24 GB B60 + 16 GB A770 の 2 モジュール認識をログで確認済み）

## 4. 受理条件④: 停止条件のコード化

- `p003_verdict.py phase1` : 腕内 run-to-run 不安定 → **exit 3**、証拠不完全 → **exit 4**。
  orchestrator は bb_rep2 直後と af_rep2 後にこれを見て、非 0 なら即 exit（以降の run を走らせない）。
- `orch_p003.sh phase2` : `phase1_verdict.txt` の `OVERALL=STABLE` を**必須ゲート**として grep 照合。
  無い/不安定なら exit 3（`all` でも同じ。D5 の単一直列の強制）。
- 判定スクリプト自身の契約は `python3 p003_verdict.py selfcheck`（synthetic stable/unstable/incomplete で
  0/3/4 と STABLE/MOVES/CANNOT-EVALUATE の再現を assert。local・Arc 両方で OK）。
- orchestrator のゲート自体も local で実測: verdict 欠如時の phase2 は `rc=3`、不正コマンドは `rc=64`。

## 5. 機構バイト同一性の diff 証拠（D2）

- diff 実ファイル: `harness-diff-vs-v3.1.patch`（正本 1032 行 → p003 版）。**hunk は
  H0（ヘッダ注記）・H1（build_mode 既定語）・H2（SPARSE_FA 上書き可・既定 1 不変）・
  H3（draft/split 引数の組み立て変数化）・H4（session0 追加）のみ**で、
  accuracy/fallback/session/vram の phase 本体と埋め込み python 6 種（fixtures/ask/summarize/slope/l0/compare）
  には 1 hunk も入っていない。
- ただし「差分が入っていない」だけでは示せないので、**fake-binary argv プロブ**で実機同士の
  起動コマンド列を突き合わせた（モデル読み込みなし。`arc_evidence/argvprobe/*/argv.txt`）:
  - canon_default（正本 v3.1・Arc の b1fea582… 実ファイル）と p003_default の argv 45 語が**バイト一致**
    （workspace sandbox でも同一結果: `selftest_local.txt`「BYTE-IDENTICAL」）
  - dfoff = 12 語（drafter/spec 群）の削除のみ、sdev = 4 語の置換のみ、spfa0 = argv 同一（env のみ）
- 教訓（S3-01 逸脱2）対応: **orchestrator は先頭（set -u 直後）で setvars を source**。
  ハーネス側は元々 setvars を前提スクリプト（selftest を orchestrator の `prep` が各 phase 起動時に実行）。

## 6. on-host selftest PASS（GPU 非接触）

`arc_evidence/selftest_arc.txt`（RC=0、host=ryzen-5600、00:58:10Z→00:58:12Z）:

- `bash -n`/`sh -n` OK、ハーネス p003 版 sha が期待値と一致
- ハーネス内蔵 selftest（py_compile・fixtures・synthetic compare 全 PASS・SELFTEST OK）
- verdict selfcheck OK、argv プロブ byte-identity PASS、dryrun 表出力
- L0 サンプラは実機動作（used=62,021,632 = アイドル基線。モジュール監査 24 GB+16 GB を KEEP 確認）
- 実行前後で llama-server プロセス 0・service inactive・外部消费者なし（§3 と同じ実測）
- 許可済み追加実行: `--list-devices` 1 回のみ（`arc_evidence/list_devices_arc.txt`。
  SYCL0=B60 24 GB / SYCL1=A770 16 GB。列挙のみ・モデルロードなし）

## 7. fixture 同一性（比較可能性）

`orch_p003.sh fixture-check`（Arc 実測 `arc_evidence/fixture_check_arc.txt`）:
accuracy 6 種＋session-step0 の再生命成が **S-05 bundle 実ファイルの sha256 と全一致**
（step0 `6516ad64…ba01` は S-09 report §2 の値と同値）。phase1/phase2 の `prep` が毎朝に実行し、
1 つでも狂えば exit する（`p003_verdict` とは別の、run 起動を走らせないゲート）。
S3-05 は「sha 一致確認してコピー」で S-05 実ファイルを使っていたが、p003 は
**生成の決定性を証明した上で生成物を使用**する経路（同じ sha であることをゲートで保証）。

## 8. 見積の実測更新（前世代実測からの算出根拠つき）

| 段階 | 計画見積 | S3-02 の更新見積（根拠） |
|---|---|---|
| S3-02 自体 | 30–60分 | **~30 分**（作成・local 検証 ~20 分＋Arc 接続〜収集 ~10 分。無音なし） |
| S3-04 phase1 | 65–75分 | **55–65分**（accuracy 1 本 ~12–15 分 ×4：S-05 実測 14m16s/12m10s＋guards/sleep15s×3。bb 早期判定で停止時は 2 本で打ち切り） |
| S3-05 phase2 | 60–75分 | **60–80分**（step0 単独 9–11 分 ×6。sdev の load 失敗試行が +1–2 分/回（fast-fail。load が死なない場合は 12 分の health タイムアウト上限）。sdev が全滅なら逆に短縮） |
| 最長無音 | ≤4分 / 6–8分 | 不変（34k pp 231s・62k pp 351s・単一デバイス最大 ~10 分 R6） |

## 9. 逸脱・決定・教訓（Design Arbitration）

1. **ハーネス改修 H1〜H4**（D2 手続きどおり diff 化・S3-03 のレビュー対象。未加工の正本は非変更）。
2. **フェーズ2 バイナリ = bbase 固定**（§2 の根拠。計画本文は「同一バイナリ2回」で bin を指名していない）。
3. **腕間一致は停止条件ではなく情報行**（packet 停止条件の語「run-to-run 不安定」に忠実。
   腕間 DIFFER は GATE-REVIEW として verdict に prominent に残し、判断は S3-04/S3-06 へ）。
4. **sdev の ctx ラダー**（「収まる範囲」の実装。ctx 縮小は単一逸脱の帰結として conditions に実測長を名指し。
   黙って 62k 腕にしない）。下限 65536 未満は step0 を含まないので候補化しない。
5. `session0`（step0 単独）は新規機構ではなく phase_session の step0 呼び出しパスの複製（H4）。
   v3.1 に step0-only コマンドが無かったことへの最小解。SESSION_APPENDS 下限 2 の既定は触らない。
6. `orch_p003.sh` の `bash -n` が `cd $HOME` のせいで自己パス解決に失敗していた（初回 Arc selftest で露見、
   修正して再実行・再証跡）。教訓: セルフチェックは**実行対象の自己パスに依存する処理を cd より前に**固定する。
7. 認証: Arc 機パスワードはオーナーがセッション内で提供（S3-01 と同じ運用）。`sshpass -e` ＋
   SSH ControlMaster（作業後に `-O exit` で実査済み）。**認証情報は証跡・リポジトリ・ファイルに未記録**。

## 10. S3-03（レビュー）への申し送り

- レビュー対象: `run-p003-arms.sh`（diff パッチ）、`orch_p003.sh`、`p003_verdict.py`。
- 見るべき争点: ①各腕の逸脱が 1 件か（dryrun 表と argv プロブと conditions excerpt が対応しているか）
  ②verdict の exit-code 契約（3=停止/4=不完全）と orchestrator の受け取り ③guards の read-only 性
  ④sdev ラダーと rep2 再利用の同一条件性 ⑤フェーズ2 bin=bbase 決定（§2）の是非。
- S3-03 時点でも GPU run 不可。読み取りのみ。Arc 側は `.packet002/p003-run/`（生ログ・tools・fixtures 生成済み）。

## 11. S3-04/S3-05 への申し送り

1. Arc 機で: `cd /mnt/nvme/XeLlama.cpp/.packet002/p003-run && nohup bash orch_p003.sh phase1 > matrix_phase1.out 2>&1 &`
   （`prep` が verify_bins→harness selftest→fixture-check を毎回先に走る。`SKIP_SELFTEST=1` は使わない）。
2. phase2 は phase1 verdict が STABLE のときだけ起動可（それ以外は exit 3 で止まる＝停止条件）。
3. sdev の DEV_TARGET は既定 SYCL0 のまま（=B60 24 GB を list-devices で確認済み）。
4. verdict ファイルは `run/phase1_verdict.txt` / `run/phase2_verdict.txt`。
   server.log 生は run/<arm>/session0/server.log に残る（バンドル時は S-09 流儀で gz）。
5. 推定所要（§8 更新値）と最長無音を dispatch 引き渡しに書くこと（Constraints）。
6. 本番 service は引き続きオーナーのみ。orchestrator は検出（active/pgrep/fuser/L0）して止まるだけ。
