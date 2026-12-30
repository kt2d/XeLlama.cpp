# S3-05 報告 — GPU 実測系列 第2相: ≥62k 非決定性切り分け（phase2 実行 + dfoff 3rd rep）

- 実施: 2026-12-16 05:44:51Z〜06:39:56Z（Arc 機 ryzen-5600）/ Implement（Row dispatch）
- 受理条件の正本: `10_plan.md` v2 §Task Breakdown S3-05 行（Requirements/Risks R1/R2・D3/D4 拘束力あり）
  ＋ packet-003 作業3
- 実行: Arc 機 `/mnt/nvme/XeLlama.cpp/.packet002/p003-run` で `bash orch_p003.sh phase2`
  （nohup、`matrix_phase2.out`）。phase2 ゲート（`run/phase1_verdict.txt` の
  `OVERALL=STABLE`）は起動前に grep 確認済み（S3-04 §0/§10）
- **追加 run**: dfoff 腕の 3 回目（D4 のオプション裁量。§6。驱动 `s305_dfoff_r3.sh`、
  orch は非改修・sha `47060aee…` 不変）
- 証跡: 本ディレクトリ（§9）。Arc 現場は `.packet002/p003-run/` に保持・非削除

## 0. 結論（腕ごとの安定/不安定。packet 作業3 の目的=粗い切り分け）

| 腕（単一逸脱） | 契約判定 r1 vs r2（n=2） | D4 追加 r3（dfoff のみ） | 判定文 |
|---|---|---|---|
| dfoff（DFlash off） | **STABLE**（`bbdc4739…` = `bbdc4739…`） | r3=`998035f1…` ≠ r1/r2 | **n=2 では STABLE だったが n=3 で MOVES**。純 greedy（drafter なし・spec なし）でも ≥62k の run-to-run 非決定性は消えない |
| sdev（単一デバイス SYCL0） | **MOVES**（`bbdc4739…` vs `84bccc3c…`） | — | 単一デバイス化でも MOVES（ctx=98304・§4） |
| spfa0（`GGML_SYCL_SPARSE_FA=0`） | **MOVES**（`998035f1…` vs `bbdc4739…`） | — | sparse FA off でも MOVES |

- **phase2 verdict の OVERALL 相当**: `run/phase2_verdict.txt` は 3 腕すべて評価可能で
  書き上がり（exit 0。`OVERALL=NO-EVIDENCE`=4 は出なかった。この判定スクリプトは全腕
  CANNOT のときのみ OVERALL 行を出す設計・S3-02 §4）。CANNOT-EVALUATE 腕はゼロ。
- **参照（再走しない bbase 3 サンプル）**: 本番形状 step0 = `521e718f…`（S-05 baseline）/
  `126c8bf3…`（S-09 ctrl1）/ `ca3ec80b…`（ctrl2）の **3/3 別値 = MOVES**（S-09 sha_matrix）。
  本次元の 3 腕はすべてこの「本番形状の不安定」を再現した形で、**どの単一逸脱も不安定を
  解消しない**。つまり packet 作業3 の切り分け答えは**3 候補すべての仮説に対する陰性**
  （「DFlash の入れ物」「デバイス間通信」「sparse FA kernel」のいずれか 1 つを切っても消えない）。
  層の完全特定はスコープ外（S-09 §6 継承）。
- n=2 の弱さ（D4）が実証された: dfoff の STABLE は n=3 で覆った。逆に MOVES 判定は
  1 回の別値出現で成立するので n=2 で十分（非決定性の証明は存在証明で足りる）。
  dfoff の r3 を打たなかった場合、**誤った STABLE（偽陰性）が sole-安定候補として
  下流（S3-07/S3-08）に渡っていた** — D4 のオプション行使は実施して正解だった。

## 1. step0 sha 行列（完全 64 桁は `sha_matrix.tsv`・要約はここ）

| run | 腕 | step0 content_sha256 | prompt_n | pred_n |
|---|---|---|---|---|
| dfoff_r1 | dfoff | `bbdc4739fcc6d2ce…f350e` | 61961 | 128 |
| dfoff_r2 | dfoff | `bbdc4739fcc6d2ce…f350e`（一致） | 61961 | 128 |
| **dfoff_r3** | dfoff | `998035f1916fe5f0…da277c`（**相異**） | 61961 | 128 |
| sdev_r1 | sdev | `bbdc4739fcc6d2ce…f350e` | 61961 | 128 |
| sdev_r2 | sdev | `84bccc3c64cf0587…982d478` | 61961 | 128 |
| spfa0_r1 | spfa0 | `998035f1916fe5f0…da277c` | 61961 | 128 |
| spfa0_r2 | spfa0 | `bbdc4739fcc6d2ce…f350e` | 61961 | 128 |

腕内判定（契約）: dfoff=一致/一致（r1-r2）、sdev=相異、spfa0=相異。r3 追加で dfoff は 2 値/3 run。

**値の分布観察（bbase step0 全 10 サンプル = 参照 3 + 本次元 7。S3-07/S3-08 向け事実、判定は汚さない）**:

| step0 sha（12 桁） | 出現 | どの run |
|---|---|---|
| `bbdc4739fcc6` | 4 | dfoff_r1, dfoff_r2, sdev_r1, spfa0_r2（**== S-05 `after` 腕 step0 sha**。S-09 sha_matrix と全文字一致 §8） |
| `998035f1916f` | 2 | dfoff_r3, spfa0_r1 |
| `84bccc3c64cf` | 1 | sdev_r2 |
| `521e718f…` / `126c8bf3…` / `ca3ec80b…` | 各 1 | 本番形状参照 3（S-05 baseline / ctrl1 / ctrl2） |

- 6 値 / 10 run。出力は一様ランダムではなく**少数の「アトラクター」値に収束する**傾向
  （`bbdc4739…` が最頻 4 回）。特に `bbdc4739…` は**逸脱設定の異なる 3 腕にまたがって**出現し、
  しかも packet-002 の after バイナリ（#33697 適用後）が S-05 で出した値と同値。
  ≤34k（phase1: bbase==after 全 6 ID 一致）と整合する旁証: #33697 の kernel は出力分布を
  変えていない。本番形状の 3 参照値は本次元 7 run と 1 値も共有しない（窓・日の効果の可能性は
  交絡として S3-07 へ。判定文への影響なし）。
- 注意（誤用防止）: 腕をまたいだ同値出現は**判定ロジックには不使用**（判定は腕内 r1 vs r2 と
  r3 のみ）。観察は機構手がかりとして S3-07 の反証対象に渡す。

## 2. 所要時間の実測（見積 60–80 分 → phase2 本体 42分07秒 + 追加 r3 5分51秒）

launch 05:44:51Z → `PHASE2 done` 06:27:58Z = **42分07秒**（S3-02 更新見積 60–80 分より速い。
S3-04 の phase1 と同じ傾向 — 前世代見積は S-05 の遅い側分布ベース）。追加 r3 込みの GPU 実働 ≈ 48 分。

| run | 開始→終了 (UTC) | 実走 | rc |
|---|---|---|---|
| dfoff_r1 | 05:44:52→05:50:43 | 5m51s | 0 |
| dfoff_r2 | 05:51:03→05:56:54 | 5m51s | 0 |
| sdev_r1 ctx=262144 | 05:57:14→05:57:18 | 4s（load 失敗） | 1 |
| sdev_r1 ctx=131072 | 05:57:18→05:57:55 | 37s（load 失敗） | 1 |
| sdev_r1 ctx=98304 | 05:57:55→06:06:10 | 8m15s | 0 |
| sdev_r2 ctx=98304 | 06:06:30→06:14:44 | 8m14s | 0 |
| spfa0_r1 | 06:15:04→06:21:11 | 6m07s | 0 |
| spfa0_r2 | 06:21:32→06:27:38 | 6m06s | 0 |
| dfoff_r3（追加） | 06:34:05→06:39:56 | 5m51s | 0 |

無音区間実測: step0 prefill wall **336.5〜350.3s（~5.6〜6.2 分）**×全 run で見積（6–8 分）内。
単一デバイス腕は収まってから（ctx=98304）pp wall 348.9s で R6 の 10 分見込みは出なかった。
sdev の load 失敗 2 回は fast-fail（4s/37s。見積 +1–2 分/回の範囲内）。

## 3. guards・前提同一性（前提ドリフト点検 = なし）

- 各 run 前 guards 8 回すべて OK（`service=inactive pgrep=none fuser=empty L0_used≈62.0 MB 台`
  = S-05/S-09/S3-04 アイドル基線と同値。R2 の競合検出は一度も発火せず、本番 service は終始
  inactive。起動・停止・書込みなし）
- bin（orch `verify_bins` + 追加 r3 前に実測再確認）: bbase `3047c467a399…ea04ed` ドリフトなし。
  **phase2 全 6 run は bbase 固定**（S3-02 §2 決定・S3-03 §B-5 支持どおり）
- run 起動時 script sha: orch `47060aee…`（= S3-04 F-02 版）・harness `8b4d17d2…018a533c`・
  verdict `e78c4c0c…`（いずれもレビュー済み証跡と一致）。run 後も不変（`script_shas_postrun.txt`）
- fixture: `session-step0.txt` sha `6516ad6423c587…ba01` を workspace 実ファイルで再確認。
  run 側は prep の fixture-check ゲート（毎 phase。S3-02 §7 の決定性生成==S-05 バンドル一致）を通過
- 実測窓: open（本番停止中）。認証はセッション内でオーナー提供（§7 教訓。証跡・リポジトリ未記録）

## 4. R1（単一デバイスが 62k に収まらない）の実測帰結 — 腕は落ちた、ctx 実測長を名指し

- ctx ラダー 262144→131072→98304（降順）の試行。**初収容 ctx = 98304**（rep1 8m15s rc=0）。
  rep2 は同一 ctx=98304 を再利用（S3-03 §B-4 の「rep2 は rep1 収容 ctx のみ」挙動を実ログで確認。
  ラダー再走なし → rep 間同一条件）。
- loadfail 証拠（保持・本目录に同梱）:
  - `run/sdev_r1_loadfail_ctx262144/`: `cannot allocate 4309 MiB: 22789 MiB already allocated,
    1543 MiB usable (1543 free of 24480 MiB)`（事前 VRAM チェック）→ `failed to create context`
  - `run/sdev_r1_loadfail_ctx131072/`: `level_zero backend failed with error: 39
    (UR_RESULT_ERROR_OUT_OF_DEVICE_MEMORY)` at `ggml_sycl_pool_vmm::alloc`（ggml-sycl.cpp:2241）
- **逸脱の帰結としての ctx 縮小は conditions の `-c 98304`・START 行・notes に名指し済み**
  （黙って 62k 腕にしない = R1 規定）。腕内判定（同一 ctx での r1 vs r2）には無影響。
  ただし**参照 3 サンプル（ctx 262144）との絶対比較は 2 要因（配置+ctx）開きがある** —
  sdev 判定は腕内比較のみが証拠であり、参照との sha 一致/不一致に因果を読まないこと（S3-07 向け）。
  98304 > step0 61,961+128 なので step0 全長の実測はできている（prompt_n=61961・全 run）。

## 5. conditions・単一逸脱・acceptance raw（全 run 分を本証跡に同梱）

- 全 9 conditions.txt（run 7 + loadfail 2）に必須項目。うち **7 run 全分の
  `build_mode=JIT (owner-confirmed 2026-12-16)`** を grep で実測確認（§8 コマンド）。
  F-02 の PROD-DIFF 情報行（ZES）は notes に全 run 載っている（S3-03 §C/§F-2・S3-04 §5 の形踏襲・
  orch は F-02 版そのままなので機構は無変更）。
- 単一逸脱の名指し（conditions notes 実測）: dfoff=`dflash=off (DRAFT_ON=0…)`（3 run）/
  sdev=`-sm none -dev SYCL0`（2 run。kv 行で実測確認）/ spfa0=env 行 `GGML_SYCL_SPARSE_FA=0`
  （2 run。残り 6 変数は本番値）。他ノブ（env 7・ub 2048・ctx・seed・temp 0・fixture・cwd）は
  S-09 本番形状で共通（D3）。
- acceptance / mean len raw: `run/*/session0/acceptance_lines.txt`。dfoff 3 run は空
  （acceptance 概念消滅 = R5。sha 安定性判定のみ使用）。DFlash-on 4 run の値は raw のまま
  （例 spfa0_r1 `0.72269 (86/119) meanlen 3.15`、spfa0_r2 `0.63846 (83/130) meanlen 2.89`）。
  acceptance 変動は本次元の判定材料ではない（R5。S3-07 の交絡候補へ）。
- assert/UR error lines: 全 run 0（session_summary / r3 ログ）。

## 6. dfoff 3 回目（D4 裁量）の実施方法と単一条件性の証明

- orch は phase2 全体を再走すると r1/r2 を踏みつぶすため、orch は触らず
  `s305_dfoff_r3.sh`（本目录に同梱・sha `4c49733295cc…fed4b8`）で **run_step0_pair の dfoff と
  同一の呼び出し**を再現: setvars 先頭 source → `GGML_SYCL_DEVICE_ARCH` unset → `cd $HOME` →
  同一 exports（MODEL/DRAFTER/PORT/OUT/CTX=262144/SESSION_APPENDS=3/BUILD_MODE）→
  `ARM=dfoff_r3 BIN=bbase ARM_NOTES=<dfoff notes>…(rep r3, ctx 262144)… PROD-DIFF(info)…`
  `DRAFT_ON=0 SPLIT_ARGS="-sm tensor -ts 6,4" GGML_SYCL_SPARSE_FA=1 CTX=262144 sh run-p003-arms.sh session0`
- 実行前: `bash -n` OK・bin sha 再実測 OK・`orch_p003.sh guards-check` OK。
- **条件同一性の証明**: `dfoff_r1` vs `dfoff_r3` の conditions.txt 差分は arm/date 行と notes の
  rep マーカー（`rep r1`→`rep r3` と 3rd-rep 追記）のみ。env 7 変数・kv・-np・dflash=off・
  bin_sha は差分ゼロ（§8 コマンドで再現）。
- 判定契約への影響: `phase2_verdict.txt`（r1 vs r2 の契約成果物）は**そのまま保持**。
  r3 は verdict スクリプトの読まない `dfoff_r3/` に分離格納し、§0 の表で「n=2 STABLE は
  n=3 で MOVES に覆った」として報告する（契約と追加証拠を混在させない）。

## 7. 逸脱・決定（Design Arbitration）

1. **dfoff の 3rd rep を実行**（D4 が S3-05 の裁量として明示したオプション。根拠: dfoff の
   STABLE が 3 腕で唯一の安定候補＝切り分け結論の要であり、n=2 の偽陰性リスクを ~6 分で
   潰せる。結果は §0 のとおり覆りで、行使しなければ下流に誤判定が渡るところだった）。
   orch 非改修・新驱动スクリプト 1 本（§6）。run 系列は phase2 完走後に追加（dryrun 表の外
   だが逸脱マトリクス同一）。
2. **報告書に「値の分布観察」（§1）を載せた**: 判定ロジックは腕内比較のみで不変。
   アトラクター的再出現と S-05-after との一致は機構手がかりとして S3-07/S3-08 に渡す
   観察であり、STABLE/MOVES 判定の根拠には使用しない。
3. 認証: Arc 機パスワードはオーナーが本セッション内で提供（S3-01〜S3-04 と同運用）。
   `sshpass -e` + ControlMaster のみで使用。証跡・リポジトリ・ログに未記録。
   ControlMaster socket（`/tmp/opencode/.arc-cm`）は作業後に `-O exit` で実査済み（§8）。

## 8. 再抽出コマンド

```bash
# 腕別 step0 sha 行列（workspace、本目录。sha_matrix.tsv と同じ表が出る）
python3 - <<'EOF'
import json
def step0(p):
    for l in open(p):
        d=json.loads(l)
        if d.get("id")=="step0": return d["content_sha256"], d.get("prompt_tokens")
for r in ("dfoff_r1","dfoff_r2","dfoff_r3","sdev_r1","sdev_r2","spfa0_r1","spfa0_r2"):
    print(r, step0("run/%s/session0/requests.jsonl"%r))
EOF
# 参照 3 サンプルとの突き合わせ（bbdc4739… が S-05 after と全文字一致することを含む）
grep reference sha_matrix.tsv | cut -f1,4
python3 - <<'EOF'
m={l.split("\t")[0]: l.split("\t")[3] for l in open("sha_matrix.tsv").read().splitlines()[1:]}
after=[l for l in open("../../packet-002/S-09-control/sha_matrix.tsv") if l.startswith("step0\tS05-after")]
sha=after[0].split("\t")[2].strip()
assert m["S05-after(ref-context)"]==sha, (m["S05-after(ref-context)"], sha)
same=[r for r in ("dfoff_r1","dfoff_r2","dfoff_r3","sdev_r1","sdev_r2","spfa0_r1","spfa0_r2") if m[r]==sha]
print("runs == S-05 after sha:", same)
EOF
# 条件の実測（build_mode 全 7 run・単一逸脱・dfoff の acceptance 空）
grep -h "^build_mode" run/*/session0/conditions.txt | sed 's/notes=.*//' | sort | uniq -c
grep -H "kv=" run/sdev_r*/session0/conditions.txt | cut -c1-160
grep -h "^env=" run/spfa0_r1/session0/conditions.txt | cut -c1-40
# 3rd rep の条件同一性（差分は arm/date/rep マーカーのみ）
diff run/dfoff_r1/session0/conditions.txt run/dfoff_r3/session0/conditions.txt
# verdict 再現（Arc 機・オフライン。GPU 非接触。run/phase2_verdict.txt が同じ内容で再生成される）
cd /mnt/nvme/XeLlama.cpp/.packet002/p003-run && python3 p003_verdict.py run phase2; echo rc=$?
# 証跡整合（本目录）
cd campaign/packets/logs/packet-003/S3-05 && sha256sum -c EVIDENCE_SHA256.txt
```

## 9. 証跡一覧と所在

- 本目录: `report.md`／`matrix_phase2.out`（orchestrator 全ログ）／`run/phase2_verdict.txt`
  （契約 verdict。r3 前のものとして原文保持）／`sha_matrix.tsv`（7 run + 参照 4 行・完全 64 桁）／
  `s305_dfoff_r3.sh`・`r3_dfoff.out`（3rd rep の驱动と実ログ）／
  `run/{dfoff_r1,dfoff_r2,dfoff_r3,sdev_r1,sdev_r2,spfa0_r1,spfa0_r2}/session0/`
  × {conditions.txt, requests.jsonl, session_summary.txt, acceptance_lines.txt,
  acceptance_snapshots.tsv, server.log.gz}／
  `run/sdev_r1_loadfail_ctx{262144,131072}/session0/`（OOM 証拠）／`script_shas_postrun.txt`／
  `EVIDENCE_SHA256.txt`
- Arc 機の現場（保持・非削除）: `.packet002/p003-run/`（生 server.log・run ディレクトリ一式）。
  `/tmp/s305_bundle.tgz` は収集用写し（削除可）

## 10. S3-06 / S3-07 / S3-08 への申し送り

- S3-06 ゲート②: 3 腕の判定は「dfoff n=2 STABLE → **n=3 で MOVES**」「sdev MOVES」「spfa0 MOVES」。
  契約成果物（`phase2_verdict.txt`）の dfoff=STABLE 行と本報告 §0 の n=3 覆りが並存するので、
  ゲート審査は**packet 条項「腕ごとに判定できていること」の充足**として扱い、判定内容の
  最終形は本報告（r3 込み）としてください。数値は §8 のコマンドで再抽出可能。
  ゲート③: build_mode 実値 `JIT (owner-confirmed 2026-12-16)` 7/7 run・F-02 PROD-DIFF 行・
  acceptance raw（dfoff は空=R5）で照合を。
- S3-07（反証）への交絡候補: ①dfoff n=3 の 1 回だけで「DFlash off でも MOVES」と言ってよいか
  （対して sdev/spfa0 は n=2 で MOVES 確定済み・3 腕合成では「どの設定でも MOVES」の n=7 run・6 値）
  ②値のアトラクター化（`bbdc4739…` 4 回）と S-05-after との一致の意味 ③本番形状 3 参照（別日の窓）と
  本次元 7 run の値集合が素集合 ④sdev の ctx=98304 と参照 262144 の 2 要因開き（腕内判定のみが証拠）
  ⑤acceptance 変動（0.638〜0.723）が DFlash-on 腕の MOVES と無関係と言えるか。
- S3-08（10 行判定）へ: 「≥62k の非決定性は 3 つの単一逸脱（DFlash off / 単一デバイス /
  sparse FA off）のいずれでも消えず — 3 候補での『層の切り分け』は全陰性。DFlash off は
  n=2 でのみ安定（n=3 で MOVES）」。R1 帰結（単一デバイスは ctx 98304 が実測最大収容）。
  n の弱さの定式化: MOVES=別値 1 回で成立（強い）、STABLE=n に依存（dfoff が実例）。
- JIT（owner-confirmed）前提で次世代も run 可能。実測窓は本次元後も open・本番終始 inactive。
