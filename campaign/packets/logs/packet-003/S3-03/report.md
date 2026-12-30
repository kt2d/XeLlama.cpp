# S3-03 レビュー報告 — 腕マトリクスと run スクリプト（GPU なし・読み取りのみ）

- 実施: 2026-12-16 / CodeReview（Row dispatch・読み取りのみ・GPU 接触ゼロ）
- 受理条件の正本: `10_plan.md` v2 §Task Breakdown S3-03 行（根拠行 ①〜⑤）
- 対象: `campaign/packets/logs/packet-003/S3-02/`（`run-p003-arms.sh` sha
  `8b4d17d2…018a533c` / `orch_p003.sh` / `p003_verdict.py` / diff パッチ /
  Arc selftest・guards・fixture・argv・conditions 証跡）
- 追加で受理: レビュー実施中に Row が運んだ packet-003 のオーナー再編集（50→56 行。
  本番起動構成 `ZES_ENABLE_SYSMAN=1` / `-c` なし・既定 ctx 262144 / `-mg 0`）。
  §C で裁定する。S3-09 入力（`logs/packet-003/S3-09/reflection-input.md`）の
  「S3-02 スクリプトへの反映要否は S3-03 の判定」も本報告が回答する。
- 制約順守: 正本ハーネス・前世代証跡・`.workflow_doc/` 三大文書へ書き込みなし
  （§D）。レビュー作業ファイルはすべて `/tmp`（報告後の commit は本 S3-03 目录のみ）。

## 結論: **PASS（①〜⑤ すべて）。S3-04（GPU 系列）は起動可**

fail 項目なし。却下すべき設計なし。以下、根拠行と、判断を要した争点の裁定、
S3-04/S3-06/S3-08 への助言（F-01〜F-05。すべて非阻害）。

---

## A. 受理条件の個別判定（根拠は行番号・再抽出コマンド付き）

### ① 1 変数 1 腕（第 2 の逸脱の混入なし）— **PASS**

- 腕マトリクス（dryrun 実測 10 本・`arc_evidence/selftest_arc.txt` L57-66）:
  phase1 4 本は逸脱 NONE（本番形状）、phase2 6 本は腕ごとに逸脱 1 件 + 「他ノブ=本番同一」。
- **デフォルト arm が正本 v3.1 と起動 argv バイト一致**（機構同一性の主証拠）:
  - 独立再現（レビュー実施者が今回実行）: 正本（workspace `campaign/run-topk-mask-v3.sh`
    sha `b1fea582…f51359` 実測）へ `harness-diff-vs-v3.1.patch` を当てると
    `run-p003-arms.sh` と sha256 完全一致（`8b4d17d2…`）。hunk は H0〜H4 のみ。
  - Arc 実測: canon_default と p003_default の argv 45 語が sha 一致
    （`EVIDENCE_SHA256.txt` で両者 `12d8dc53…`。`selftest_arc.txt` L52 BYTE-IDENTICAL）。
- 各腕の差分は argv/argv+env 上で**のみ**:
  - dfoff = drafter/spec 群 12 語の削除のみ（`diff p003_default p003_dfoff` = 3,14d2 のみ。
    45→33 語）
  - sdev = `-sm tensor -ts 6,4` → `-sm none -dev SYCL0` の 4 語置換のみ（18,20c18,20。45 語のまま）
  - spfa0 = argv 完全同一（`12d8dc53…`）、env 行の `GGML_SYCL_SPARSE_FA=0` のみ
    （`arc_evidence/conditions/conditions-p003_spfa0.txt` env 行で残り 6 変数=本番値を確認）
- 環境リーク遮断: `orch_p003.sh` が全 run で 3 ノブ + CTX を**明示指定**
  （phase1 `run_acc` L173、phase2 `run_step0_pair` L213。ハーネス側は H2 で
  `GGML_SYCL_SPARSE_FA:-1` 既定・arm ハーネス L111/L119/L140）。
  `run_acc` 4 本は `GGML_SYCL_SPARSE_FA=1` 上書きなので、起動シェルに残った env では汚染されない。
- ctx ラダー（sdev）は「単一逸脱の帰結」として conditions の `-c` 実測値・START 行・notes に名指し
  （`orch_p003.sh` L210/L212。10_plan S3-05 行の R1 規定どおり）。第 2 逸脱の隠蔽なし。
- **オーナー新事実（`ZES_ENABLE_SYSMAN` / `-mg 0` / `-c`）はどの腕にも第 2 の変数を注入しない**
  （全 run 共通で、うち 2 つは値の同値性をソースで実測。§C）。

### ② 腕バイナリ・fixture が S-05/S-09 と同一源（sha 参照）— **PASS**

- bbase sha `3047c467a399…ea04ed`（orch L85）== `S3-01/bin_identity.txt` の受け渡し値 ==
  S-05/S-09 conditions の bin_sha（S3-01 report の一致申告）。
  after sha `3321b51ee10c…3122f`（orch L87）== S3-01 新ビルド @`431b7ccf4`（build 12949 実測記録）。
- 各 phase 起動前に `verify_bins` が sha 再照合し、ドリフト exit 4（orch L106-115・prep L159）。R4 対応あり。
- fixture: orch の expected 7 sha（L145-151）が **S-05 バンドルのコミット済み実ファイルと全一致**
  （レビュー実施者が workspace で `sha256sum campaign/packets/logs/packet-002/S-05-run/run/fixtures/*` を再実行し照合。
  step0 `6516ad64…ba01` は S-09 report §2 と同値）。Arc 実生成も 7/7 OK（`fixture_check_arc.txt`）。
  `fixture_check` は毎 phase の prep で起動（L165）され、1 つでも狂えば run を走らせない。
- 正本ハーネスの同一源性: workspace 実 sha `b1fea5823ac4…f51359`（今回実測）== orch `CANON_SHA`（L81）。
  Arc 側コピー `CANON` 不在時は byte-identity プロブが SKIP になるだけで、その場合も
  `H_SHA_EXPECT`（L79/L344-346）で arm 版の同一性は担保される。

### ③ conditions ヘッダ必須項目が全 run 分埋まる — **PASS**

- `conditions()`（arm ハーネス L729-749）が全 phase・全 run で生成。必須項目との対応:
  model L737 / drafter L738 / **bin_sha** L739 / **build_mode** L740（語は
  `JIT (owner-confirmed 2026-12-16)` — H1 既定 + orch L95 の二重指定で確定。
  probe 実ファイル 4 本で実測。前世代の UNCONFIRMED 注記は不使用）/
  KV・**split(-ts)**・-b・**-ub**・-c L744（`$SPLIT_ARGS` 実体で echo。H3）/
  **-np**・ctx-checkpoints L745 / **DFlash** L746（`$DFLASH_DESC`。dfoff では
  `off (DRAFT_ON=0…)` を実測）/ **env 7 変数** L747。
- **acceptance/mean len raw**: accuracy 位相は正本から無変更（パッチに hunk なしを
  独立再現で証明）。session0（L894-）は正本 `phase_session` step0 の呼び出し行
  （ask.py L904-906 = 正本 L875-877 と同一・acc-snap L907 = L878 と同一）で、
  `acceptance_snapshots.tsv` / `acceptance_lines.txt` / `session_summary.txt`（summarize.py 無変更）に raw。
  dfoff 腕は acceptance 概念消滅を notes に明記（R5・orch L244）＝ NA が記録で示される。
- `git=` 行は意図的に出ない（cwd=$HOME・orch L72-74。S-09 F-05 の衛生的前例。身元は bin_sha が持つ）。
- sdev の `-c` は試行ごとの実値（探針ファイルでは probe 用 fake の bin_sha だが、
  実 run では conditions() が実 bin の sha256sum を実行する。L739）。

### ④ ≤34k 停止条件がコードとして入っている — **PASS**

- `p003_verdict.py phase1`: 腕内 run-to-run DIFFER → `OVERALL=UNSTABLE` **exit 3**（L122-125）、
  証拠欠測/ERR → `OVERALL=INCOMPLETE` **exit 4**（L119-121）。
  `selfcheck` が 0/3/4 と STABLE/MOVES/CANNOT-EVALUATE を synthetic で assert（L178-222。
  Arc 実測 OK: `selftest_arc.txt` L48）。
- orchestrator の受け取り: bb_rep2 直後に早期判定（L192。不安定なら after×2 を走らせない）、
  af_rep2 後に both 判定（L195）。非 0 で即 exit。
  **phase2 は `^OVERALL=STABLE` を grep ゲートとして必須化**（L240-241、exit 3。`all` も同一路地）。
  verdict ファイル欠如時 phase2=rc3・不正コマンド=rc64 を local 実測（report §4）。
- 留保 1 件（F-01・低・助言）: 早期「bbase のみ」判定が書いた `OVERALL=STABLE` が、
  af 腕 run のクラッシュ後に手動 phase2 を通しうる。計画どおり（nohup phase1→phase2）の
  シングルスレッド運用では発生しない（run_acc L176 の die で phase1/all 全体が止まる）。
  受理条件「停止条件がコードとして入っている」は満たすので fail にしない。

### ⑤ 本番 service・前世代証跡への書き込みなし — **PASS**

- `guards()`（orch L119-131）は `systemctl is-active` / `pgrep` / `fuser` / L0 sampler の
  **読み取りのみ**。両スクリプトに start/stop/kill/tee 対象外書き込みゼロ
  （grep 実測: systemctl は is-active のみ・L122）。
- 書き込み先は `$W2`（`.packet002/p003-run`）以下と probe 目录のみ（`mv` は `$OUT` 内のみ L223、
  `rm -rf` は probe 自己的路径のみ L262/L273）。S-05 fixture への書き込みは生成なし
  （`fixture_check` は `$OUT/fixtures` に再生成して `sha256sum -c` 照合のみ L137-155）。
- git 証跡: commit `dfca67144` の変更は `logs/packet-003/S3-02/` 配下のみ（`git show --stat` 実測）。
  正本ハーネス sha は今回実測でも `b1fea582…` のまま。packet-002 証跡・正本に触れた
  後続 commit なし（`git log -- campaign/run-topk-mask-v3.sh campaign/packets/logs/packet-002/` 実測）。
- Arc 側 selftest 前後で service inactive・llama-server 0・外部消費者なし（report §6、
  `guards_check_arc.txt` は read-only 実行の実測）。許可済みの `--list-devices` 1 回のみ。
- `EVIDENCE_SHA256.txt` の 20 ファイル整合性を今回再検証し全 OK。

## B. S3-02 争点 5 件の裁定（判断は当レビュー）

1. **各腕の逸脱 1 件性** → 確認（①の根拠。dryrun 表・argv プロブ・conditions excerpt の 3 点対応を独立照合）。
2. **verdict の exit-code 契約（0/3/4）の受け取り** → 適正（`verdict()` L180-184 が rc を透過、
   phase1 L192/195、phase2 verdict 失敗の die が rc を保持 L253、guards=2、usage=64）。
   留保は F-01（低）のみ。
3. **guards の read-only 性** → 確認（⑤）。is-active/pgrep/fuser/L0/who のみ。
4. **sdev の ctx ラダーと rep2 同一条件性** → 受理可。rep2 は `SDEV_CTX_USED`（rep1 が成功した ctx）
   **のみ**を試し、ラダーを再走しない（L207）。よって「rep1/rep2 が同一 ctx」か「腕ごと
   CANNOT-EVALUATE」の二択で、暗黙の条件ズレが構造的に起こらない。
   難あり箇所は文言のみ（F-04・情報）。
5. **phase2 の bin=bbase 固定** → **支持**。packet 作業3 は「同一バイナリ 2 回」で bin を指名せず、
   D4 の比較基準（≥62k 既存 3 サンプル）は bbase のみ。対象現象（F-01 決着 (b)）は
   baseline 自身の分布で、after を混ぜると「バイナリ×逸脱」の 2 変数混入（D2/D3 違反）。
   腕間（bbase vs after）の比較は phase1（≤34k）が担当し、S-05 で実施済みの範囲とも矛盾しない。
   計画本文との逸脱ではなく空所の妥当な充填と判定する。

## C. オーナー再編集（packet-003 50→56 行）の裁定 — 受理条件を動かし・S3-02 の改修を要さない

本番起動構成の新事実 3 点（owner 確認 2026-12-16）の実測腕への適用:

| 新事実 | 実測腕（v3.1 ベース） | 判定 |
|---|---|---|
| env `ZES_ENABLE_SYSMAN=1` | 全 run 設定なし（S-05/S-09 基準サンプルも同じ） | 意味は**GPU フリーメモリの照会サポート**のみ（当リポジトリ `docs/backend/SYCL.md:841`「get free memory of GPU by sycl::aspect::ext_intel_free_memory」、`ggml/src/ggml-sycl/dpct/helper.hpp:691` は未設定時の警告経路）。カーネル選択・スケジューリング・出力決定に影響する機構の証拠なし。全 run 共通なので**腕間・rep 間の比較結論に影響ゼロ**。絶対値の「本番そのまま性」の留保としてのみ残る（F-02・S3-08 で注記） |
| `-c` 指定なし・モデル既定 ctx 262144 | `-c 262144` 明示（orch L93） | **値同値**（owner が本番 `n_ctx: 262144` を確認済み）。実効同一 |
| `-mg 0` 付き | フラグなし | **値同値**: 本 fork の `-mg` は `--main-gpu`（`common/arg.cpp:2866`）で既定 `main_gpu = 0`（`common/common.h:503`）。実効同一 |

- 裁定: **S3-02 の 3 スクリプトに `ZES_ENABLE_SYSMAN` / `-mg 0` を追加しない**（S3-09 への回答）。
  追加は (a) D4 比較基準（S-05/S-09 の bbase 3 サンプル）と baseline をずらし、phase2 全腕と
  基準の差分を「逸脱 + env」の 2 変数化させる（D2/D4 違反的方向）、(b) D2 の byte-identity
  領域を広げレビュー対象を増やす、のいずれかで害が利益を上回る。オーナー指示
  「この差分を drift として止めるな・シート側を更新せよ」とも整合（止めるのも、run を
  改修して差分を作り直すのも取らない）。
- 硬ゲート 3（前提シート L150-151「実測条件の**明記**」）は conditions が実 env を正直に
  記録していることで充足。出典は S3-09 の申し送りどおり**シート更新が済む間は packet-003 作業1 現文**。

## D. 所見（全件 advisory。修正要求なし）

- **F-01（低・ゲート堅牢性）**: 早期判定（mode=bbase）が書いた `OVERALL=STABLE`
  （`p003_verdict.py` L119-130）は after 腕の証拠を含まないまま、phase2 の grep ゲート
  （`orch_p003.sh` L240）を通しうる。経路は「phase1 途中で af run がクラッシュ（run_acc L176 の
  die で全体は止まる）→ 運用者が手動で phase2」のみ。意図しない通過は計画フロー（phase1→
  phase2 の直列・`all`）では発生しない。
  助言: 早期判定は別語（例 `OVERALL=STABLE-BBASE-PARTIAL`）を書く、または phase2 ゲートを
  「after 腕の行も含む STABLE」の照合にする。実施するなら S3-04 起動前の小さな改修として
  同じ S3-02 証跡へ差分を残すこと（未実施でも S3-04 は走れる）。
- **F-02（情報・明記）**: §C の 3 点のうち実質差分は `ZES_ENABLE_SYSMAN` のみ。S3-04 は
  run ごとに ARM_NOTES かレポート冒頭へ 1 行の情報追記を推奨（例
  `PROD-DIFF(info): prod has ZES_ENABLE_SYSMAN=1 (free-mem query only, SYCL.md:841); runs
  keep v3.1/S-05/S-09 baseline shape by design`）。ARM_NOTES は conditions の notes= に
  そのまま載り、argv/env は触らない。S3-06 ゲート③と S3-08 の 10 行判定はこの留保と出典
  （packet 作業1）を明記すること。
- **F-03（情報・v3.1 継承）**: conditions はモデル/drafter GGUF の sha を持たない（パスと
  サイズのみ・L737-738）。S-05/S-09 と同一慣行なので本次元の fail 要因ではないが、run 窓とは
  別にホストでモデル sha を 1 回取って S3-04 証跡に添えると「同一源」の保証がモデルにまで
  届く（任意・run 機構は触らない）。
- **F-04（情報・文言）**: sdev が rep2 で再利用 ctx に失敗した場合、ログ L230 の
  「no ctx candidate in [ラダー全体]」という文言は実試行（rep1 成功 ctx の 1 値）とズレる。
  証拠ディレクトリ（loadfail）と verdict（CANNOT-EVALUATE）は正しく、判定は汚れない。
- **F-05（情報・運用）**: 腕間 DIFFER は packet の停止条件語（「run-to-run 不安定」）に忠実に
  GATE-REVIEW 情報行として扱い止まらない（S3-02 決定 3・`p003_verdict.py` L107-118）。
  これは packet のゲート条項（「両腕安定**と**腕間一致」）を S3-06 で審査する設計と整合するが、
  **GATE-REVIEW 行が出た場合、Row は S3-05 を起動する前に S3-06（またはオーナー）へ提示すべき**
  ——正確性ゲートの方法論に関わるから（packet 停止条件 2 項「前提ドリフトを見つけたら止めて報告」の類型的に含む）。

## E. 再抽出コマンド（主な数値）

```bash
# ① patch→arm ハーネス再現（D2）: /tmp で
sed '1s|.*|--- canon.sh|; 2s|.*|+++ arm.sh|' harness-diff-vs-v3.1.patch > d.patch
cp <repo>/campaign/run-topk-mask-v3.sh canon.sh && cp canon.sh applied.sh
patch applied.sh < d.patch && sha256sum applied.sh   # = 8b4d17d2…018a533c
# ② fixture 同一源（ワークスペース側）
sha256sum campaign/packets/logs/packet-002/S-05-run/run/fixtures/*   # orch L145-151 と全一致
# ① 腕差分（commit 済み argv プロブ）
cd campaign/packets/logs/packet-003/S3-02/arc_evidence/argvprobe
diff p003_default/argv.txt p003_dfoff/argv.txt   # 3,14d2（12 語削除）のみ
diff p003_default/argv.txt p003_sdev/argv.txt    # 18,20c18,20（4 語置換）のみ
# ④ 契約: python3 p003_verdict.py selfcheck        # 0/3/4 + STABLE/MOVES/CANNOT-EVALUATE を assert
# 証跡整合: cd …/S3-02 && sha256sum -c EVIDENCE_SHA256.txt   # 20/20 OK
```

## F. 次のアクションへの反映提案（判断は Row/次先）

1. 地図 S3-03 行を「回収済・PASS」へ（Row の持ち分）。S3-04 は起動可。
2. S3-04 起動時の引き継ぎに: F-02 の PROD-DIFF 情報行、F-05（GATE-REVIEW が出たら S3-05
   起動前に Row へ）、S3-01 からの既存申し送り（nest clone 正規・setvars 先頭）、
   見積（phase1 55–65 分・無音 ~4 分 / phase2 60–80 分・無音 6–10 分）。
3. S3-06 はゲート③の照合先を「前提シート現文 + packet 作業1（owner 確認 2026-12-16）」とし、
   F-02 の留保行の存在も照合項目に含める。
4. F-01（低）を実際に直すかは Implement の裁量。直すなら S3-04 起動前に差分のみ再提出
   （レビュー再回は軽微で足りるが、判断は Row）。
