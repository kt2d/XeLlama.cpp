# S3-06 ゲート検証 — packet-003 昇格ゲート3項目（オフラインログ照合・GPU run なし）

- 実施: 2026-12-16 / Test（Row dispatch・受理条件の正本 = `10_plan.md` v2 §Task Breakdown S3-06 行）
- 方式: `logs/packet-003/S3-04/`（phase1）と `logs/packet-003/S3-05/`（phase2）のバンドルを
  read-only で独立再抽出。**GPU 接触ゼロ・新規 run ゼロ・Arc 機未接触・前世代証跡/正本/
  三大文書への書込みゼロ**。全カウンタは verdict 申告を信じず生 `requests.jsonl` /
  `conditions.txt` / `server.log.gz` から再計算した（各節の再抽出コマンドで再現）。
- 証跡整合（受理前の健全性確認）: `S3-04 && sha256sum -c EVIDENCE_SHA256.txt` = 28/28 OK、
  `S3-05` = 55/55 OK（いずれも rc=0）。
- 前提ドリフト点検: **新規なし**（§Gate 3 の留保は S3-03 §C 裁定済みの既知項目。 packet 作業1 の
  オーナー指示どおり前提シート v1 記録補完 [commit 4cde55aac] で解消済みとして整合）。
  硬ゲート1（版一致）: packet-003 L3「前提シート v1」== premise-sheet.md L3「版: v1」✓。

## 判定サマリ

| # | packet-003 ゲート | 判定 | 根拠（行番号は下記の実ファイル） |
|---|---|---|---|
| 1 | 正確性: ≤34k repeat-control で両腕安定・腕間一致 | **PASS** | 生 requests.jsonl より bbase 腕内 6/6・after 腕内 6/6・腕間 6/6（rep1・rep2 双方の組で）。`phase1_verdict.txt:9,16,24` = STABLE / exit 0。GATE-REVIEW 行は全ログに不在 |
| 2 | 切り分け: ≥62k の安定/不安定が腕ごとに判定済み | **PASS** | 3 腕すべて判定（dfoff: n=2 STABLE → **n=3 で MOVES**、sdev: MOVES、spfa0: MOVES）。CANNOT-EVALUATE 腕ゼロ。`run/phase2_verdict.txt:3-5` + `sha_matrix.tsv` r3 行 = 生ログと一致 |
| 3 | 測定条件 = 前提シートの本番形状（硬ゲート3。acceptance/mean len raw） | **PASS**（留保1件つき・記録済み） | 13/13 conditions が本番形状（モデル/KV/-ts/-ub/-np/checkpoints/env7/DFlash）。build_mode=JIT (owner-confirmed 2026-12-16) 13/13。切り分け腕は単一逸脱のみを名指し。acceptance/mean len raw（dfoff は空=R5）。留保: ZES_ENABLE_SYSMAN は S3-03 §C 裁定どおり PROD-DIFF(info) 情報行で全 run 記録済み・ゲート判定は動かさない（下記 §Gate 3） |

**不能項目なし。** 3項目とも既存ログ束のみで判定可能だった。再走窓は不要。

---

## Gate 1 — 正確性（≤34k repeat-control）: PASS

ゲート条項: 「≤34k の repeat-control で両腕とも安定し、腕間一致が保たれること」（packet L41）。

独立再抽出（生 `run/{bb_rep1,bb_rep2,af_rep1,af_rep2}/accuracy/requests.jsonl`、各 6 ID）:

- 腕内 run-to-run: bbase（bb_rep1 vs bb_rep2）**6/6 identical → STABLE**、
  after（af_rep1 vs af_rep2）**6/6 identical → STABLE**
- 腕間: bb_rep1 vs af_rep1 **6/6 AGREE**（verdict 契約の組）。加算確認として
  bb_rep2 vs af_rep2 も **6/6 AGREE**（verdict 要求より強い）
- `sha_matrix.tsv` の 24 sha は生ログと 24/24 一致（表が実測の忠実な派生物であること）
- verdict 契約: `phase1_verdict.txt:9` `bbase: within-arm run-to-run = STABLE (6/6 identical)`、
  `:16` after 同上、`:17-22` crossarm AGREE×6、`:24` `OVERALL=STABLE (exit 0: >=62k phase2 allowed)`。
  `phase1_verdict_rerun.txt` 末尾一致、`matrix_phase1.out` 末尾 `PHASE1 done OVERALL=STABLE`
- **GATE-REVIEW 行は不在**（`grep -rn GATE-REVIEW S3-04/` は report.md の「出ていない」申告文 2 件のみヒット。
  verdict・orchestrator ログ・summary に 1 件もなし）→ S3-03 F-05 の Row エスカレ事象なし
- 停止条件（≤34k run-to-run 不安定で停止）は発火せず 4 本完走（rc=0×4）
- 範囲: 全 24 サンプルのプロンプト最大 33,989 ≤ 34k。异常域は needle-late-long / needle-early-long
  の 33,989（> 28,672、前提シート §既知事実）を含む。3 ID とも sha `473020b79dea..` に一致
- assert/UR error lines: 4 run とも 0（`run/*/accuracy/summary.txt` 末尾）
- 旁証（判定を汚さない範囲。`sha_matrix.tsv` の s05_baseline_same / s05_after_same 列が全 True =
  全 6 ID の sha が packet-002 S-05 の baseline・after 実測と一致。≤34k の安定は 3 日連続・3 バイナリで再現）

ゲート①は充足。ただし判定強度の注記（S3-07/S3-08 向け・fail 要因ではない）:
n=2 と needle 3 ID が同一 sha（完了 10 token）共有のため sha 単体の識別力は低い。
識別力の主眼は greedy 3 ID と世代間一致にある。

```sh
# 再抽出（workspace。python3 のみ・GPU 非接触）
cd campaign/packets/logs/packet-003/S3-04
python3 - <<'EOF'
import json
def load(p):
    d={}
    for l in open(p):
        if l.strip():
            j=json.loads(l); d[j["id"]]=j["content_sha256"]
    return d
g={r:load(f"run/{r}/accuracy/requests.jsonl") for r in ("bb_rep1","bb_rep2","af_rep1","af_rep2")}
ids=sorted(g["bb_rep1"])
print("bbase within :", sum(g["bb_rep1"][i]==g["bb_rep2"][i] for i in ids), "/6")
print("after  within:", sum(g["af_rep1"][i]==g["af_rep2"][i] for i in ids), "/6")
print("crossarm r1  :", sum(g["bb_rep1"][i]==g["af_rep1"][i] for i in ids), "/6")
print("crossarm r2  :", sum(g["bb_rep2"][i]==g["af_rep2"][i] for i in ids), "/6")
print("max prompt_n :", max(json.loads(l)["prompt_tokens"] for r in g for l in open(f"run/{r}/accuracy/requests.jsonl") if l.strip()))
EOF
grep -rn GATE-REVIEW . | grep -v report.md   # 0 件
```

## Gate 2 — 切り分け（≥62k 腕ごとの安定/不安定）: PASS

ゲート条項: 「≥62k の安定/不安定が腕ごとに判定できていること」（packet L42）。
判定契約（S3-02/S3-03 確定）: 腕内 r1 vs r2 の step0 content_sha256 一致→STABLE / 相異→MOVES、
積載失敗時は CANNOT-EVALUATE + 証拠保持（R1）。**判定可能性が条項であり、STABLE の多寡ではない。**

独立再抽出（生 `run/{dfoff,sdev,spfa0}_r*/session0/requests.jsonl`、step0、全 run prompt_n=61961・pred_n=128）:

| 腕 | r1 | r2 | 契約判定（n=2） | 追加 r3 | 最終判定（本報告の採用） |
|---|---|---|---|---|---|
| dfoff（DFlash off） | `bbdc4739..` | `bbdc4739..` | STABLE | `998035f1..` ≠ r1 | **MOVES（n=3）** — n=2 STABLE は偽陰性だった |
| sdev（単一デバイス SYCL0） | `bbdc4739..` | `84bccc3c..` | **MOVES** | — | MOVES |
| spfa0（SPARSE_FA=0） | `998035f1..` | `bbdc4739..` | **MOVES** | — | MOVES |

- `run/phase2_verdict.txt:3-5`（契約成果物）は生ログと 3 腕一致。`:6` 参照行 = 本番形状 bbase
  3 サンプル（S-05 baseline `521e718f..` / S-09 ctrl1 `126c8bf3..` / ctrl2 `ca3ec80b..`、
  `packet-002/S-09-control/sha_matrix.tsv` L2,10,14 で独立確認。**3/3 別値 = MOVES**）
- **CANNOT-EVALUATE 腕ゼロ**（`phase2_verdict.txt` 内で語が現れるのは L2 のルール文言のみ）
- `sha_matrix.tsv` の 7 run sha は生ログと 7/7 一致。参照 4 行は S-09 tsv と全文字一致
  （`bbdc4739..` == S-05 `after` 腕 sha、S-09 tsv L6 で確認）
- R1 の sdev 収容証拠（腕は落ちず ctx 実測長を名指し）:
  loadfail ctx262144 = `cannot allocate 4309 MiB … failed to create context`、
  loadfail ctx131072 = `UR_RESULT_ERROR_OUT_OF_DEVICE_MEMORY`（両 server.log.gz に該当行実在）。
  初収容 ctx=98304・r1/r2 同 ctx（`run/sdev_r{1,2}/session0/conditions.txt` kv 行に `-c 98304`）→ 腕内比較は同一条件
- D4 の 3 回目（dfoff_r3）の条件同一性: `diff dfoff_r1 vs dfoff_r3 conditions.txt` は
  arm/date 行と notes の rep マーカーのみ（env7・kv・dflash=off・bin_sha 差分ゼロを実測で再確認）。
  契約 verdict は r1/r2 のまま原文保持・r3 は別目录分離 — 契約と追加証拠の混在なし
- 分布観察（Row 申告どおり・判定ロジック不使用の確認済み）: bbase step0 全 10 サンプル
  （本次元 7 run + 本番形状参照 3）で **6 値・最頻 `bbdc4739..` ×4**（dfoff_r1/r2・sdev_r1・spfa0_r2）。
  実測再現は下記の 2 番目のコマンド

判定内容の帰結（ゲート②の充足事項）: **3 つの単一逸脱（DFlash off / 単一デバイス / sparse FA off）では
≥62k の run-to-run 非決定性は消えない**（3 候補の切り分けは全陰性。層の完全特定はスコープ外・S-09 §6 継承）。
强度の非対称に注意（S3-08 の 10 行判定へ）: MOVES は別値 1 回の存在証明で成立（強い）、STABLE は n に依存
（dfoff が実例。R1 帰結の ctx 98304 と参照 262144 の 2 要因開きから、sdev は腕内比較のみが証拠）。

```sh
# 再抽出（workspace）
cd campaign/packets/logs/packet-003/S3-05
python3 - <<'EOF'
import json, collections
def s0(p):
    for l in open(p):
        j=json.loads(l) if l.strip() else None
        if j and j.get("id")=="step0": return j["content_sha256"], j.get("prompt_tokens")
runs=["dfoff_r1","dfoff_r2","dfoff_r3","sdev_r1","sdev_r2","spfa0_r1","spfa0_r2"]
g={r:s0(f"run/{r}/session0/requests.jsonl") for r in runs}
for r in runs: print(r, g[r][0][:12], g[r][1])
print("dfoff n=2:", "STABLE" if g["dfoff_r1"][0]==g["dfoff_r2"][0] else "MOVES",
      "| +r3:", "STABLE" if g["dfoff_r3"][0]==g["dfoff_r1"][0] else "MOVES")
print("sdev :", "STABLE" if g["sdev_r1"][0]==g["sdev_r2"][0] else "MOVES")
print("spfa0:", "STABLE" if g["spfa0_r1"][0]==g["spfa0_r2"][0] else "MOVES")
c=collections.Counter(v[0] for v in g.values())
for l in open("sha_matrix.tsv").read().splitlines()[1:]:
    f=l.split("\t")
    if f[1]=="reference" and "after" not in f[0]: c[f[3]]+=1
print("distinct/10 samples:", len(c), "| mode:", c.most_common(1)[0][0][:12], "x", c.most_common(1)[0][1])
EOF
grep -n CANNOT-EVALUATE run/phase2_verdict.txt   # L2（ルール文言）のみヒット = 該当腕ゼロ
diff run/dfoff_r1/session0/conditions.txt run/dfoff_r3/session0/conditions.txt  # arm/date/rep マーカーのみ
```

## Gate 3 — 測定条件の明記（前提シートの本番形状・硬ゲート3）: PASS（留保は記録済み）

ゲート条項: 「測定条件は前提シートの本番形状に一致させること（硬ゲート3）。
acceptance / mean len は raw 記録」（packet L43-44）＋硬ゲート3 の項目列挙（前提シート L160-161）。

照合先は S3-03 §F-3 の指示どおり「前提シート現文（v1・2026-12-16 記録補完済み）＋ packet 作業1 現文」。
**全 13 conditions.txt**（S3-04 accuracy 4 + S3-05 session 7 + sdev loadfail 2。S3-05 の loadfail 2 本は
積載失敗だが条件記録あり・正直性として算入）を生ログで機械照合し、以下を実測:

- **build_mode**: `JIT (owner-confirmed 2026-12-16)` **13/13**（前世代の UNCONFIRMED 語なし）
- **本番形状との一致**（前提シート §現在の本番前提 L30-47 と全 run 突合）:
  モデル `Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf` / drafter `…DFlash2…ownhead` /
  KV `-ctk q8_0 -ctv q4_0` / `-b 4096 -ub 2048` / `-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192` /
  DFlash `draft-dflash n-max 3 draft-ubatch 256 dev SYCL0` / ctx 262144（`-c` 明示＝値同値）/
  env 7 変数の値が本番と一致 — **accuracy 4 本・dfoff 3 本・sdev 2 本・spfa0 を除く env**は完全一致
- **単一逸脱の名指し**（S3-05・D3）: 各 arm の conditions `notes=SINGLE DEVIATION…` に 1 件ずつ。
  機械照合で逸脱は各腕ちょうど 1 ノブと実測: dfoff = dflash off のみ（他ノブ本番値）、
  sdev = `-sm none -dev SYCL0`＋その帰結の ctx 98304（R1 規定どおり実測値を条件行に名指し）、
  spfa0 = `GGML_SYCL_SPARSE_FA=0` のみ（残り 6 変数は本番値・7/7 変数存在を program 照合）
- **bin 同一性**: phase2 全 7 run + loadfail 2 本 = bbase `3047c467a399…ea04ed`（≥62k 参照サンプルと同一バイナリ）。
  phase1 = bbase 2 本 / after `3321b51ee10c…3122f` 2 本。モデル・drafter GGUF sha は
  `S3-04/model_shas.txt`（run 窓外のホスト実測・F-03）
- **acceptance / mean len raw**: accuracy 4 本 = 各 6 行（`acceptance_lines_raw.txt`。例 0.76471 (39/51) meanlen 3.29）。
  session の DFlash-on 4 run = raw 1 行ずつ（0.72269 (86/119) ml 3.15、0.63846 (83/130) ml 2.89、
  sdev 2 本も raw 保持）。**dfoff 3 run = 空ファイル**（drafter なしで acceptance 概念消滅 = R5。
  conditions notes に明記済みで「欠測」ではなく「NA の記録」）。判定は sha 安定性のみに依存し acceptance を使っていない
- **assert/UR error lines: 0** = phase1 4 本 + phase2 7 本すべて（summary / session_summary / r3 ログ）
- **guards**: `service=inactive pgrep=none` 4 回（phase1）+ 8 回（phase2・loadfail 試行込み）すべて OK、
  L0 アイドル記録あり。本番 service は終始 inactive

**留保（ゲートを動かさない・記録済み項目）**:

1. `ZES_ENABLE_SYSMAN=1` は本番 env にあるが全 run の env にない。S3-03 §C の裁定（GPU フリーメモリ
   照会のみの機構・出力決定への影響証拠なし）と packet 作業1 のオーナー指示（差分として止めない）に
   従い、**PROD-DIFF(info) 情報行が 13/13 の conditions に存在することを照合項目として確認**（実在 13/13）。
   硬ゲート3 は「実測条件の明記」であり、run の実 env を正直に記録 + 留保を名指し = 充足。
2. `-mg 0` は argv なし = フラグ既定値同値（S3-03 §C: `main_gpu` 既定 0）。`-c` 明示は値同値（262144）。
3. sdev の ctx 98304 は単一逸脱の容量帰結（R1）として名指し済み。参照 262144 との絶対比較には
   2 要因開きがあるため、Gate 2 の項で sdev は腕内比較のみ証拠と明記（§Gate 2）。

→ 新規の前提ドリフトは発見せず。3 留保はいずれも S3-03 §C / packet 作業1 で既に裁定済みの範囲。

```sh
# 再抽出（workspace）
cd campaign/packets/logs/packet-003
grep -h "^build_mode" S3-04/run/*/accuracy/conditions.txt S3-05/run/*/session0/conditions.txt \
  | cut -d= -f2- | cut -c1-32 | sort | uniq -c            # 13 × JIT (owner-confirmed 2026-12-16)
grep -l "PROD-DIFF(info)" S3-04/run/*/accuracy/conditions.txt S3-05/run/*/session0/conditions.txt | wc -l  # 13
grep -h "^env=" S3-05/run/spfa0_r1/session0/conditions.txt | tr ' ' '\n' | grep -cE '^(env=)?(GGML|LLAMA)_[A-Z_0-9]+='  # 7（逸脱は SPARSE_FA=0 のみ）
grep -h "assert/UR" S3-04/run/*/accuracy/summary.txt S3-05/run/*/session0/session_summary.txt | sort | uniq -c  # 11 × 0
wc -l S3-05/run/*/session0/acceptance_lines.txt            # dfoff 3 本 = 0（R5）、DFlash-on 4 本 = raw
```

---

## S3-08 / G3-B への申し送り（判断はせず観測のみ）

- ゲート3項目は**すべて PASS**。昇格可否の判断（G3-B）は packet-003 の定めに従い owner + Jolly。
- 10 行判定に織り込むべき強度の事実（本検証で実測確認済み）:
  - ≤34k: 両腕 n=2 安定・腕間一致・世代間（S-05 比）一致。needle sha の識別力低い（注記向け）
  - ≥62k: dfoff の n=2 STABLE は n=3 で覆った**偽陰性実例**。MOVES 判定は存在証明で強い。
    3 単一逸脱での切り分けは全陰性（「DFlash の入れ物 / デバイス間通信 / sparse FA kernel」の
    いずれか 1 つを切っても消えない）
  - build_mode=JIT (owner-confirmed 2026-12-16) を判定文に明記（全 run 実測値）
  - n=2 の弱さの明記（D4）— dfoff 実例を伴いと説得力が高い
- S3-07（反証）向けは S3-05 §10 の交絡候補 5 件に加え、本検証の独立再抽出は全数一致で
  verdict 申告との乖離ゼロを報告する（交絡ではなく測定の健全性側の確認）。

## 証跡一覧

- 本目录: `gate-verification.md`（本ファイル）／ `EVIDENCE_SHA256.txt`
- 照合したバンドル（非変更・読み取りのみ）: `../S3-04/`（28/28 OK）・`../S3-05/`（55/55 OK）
