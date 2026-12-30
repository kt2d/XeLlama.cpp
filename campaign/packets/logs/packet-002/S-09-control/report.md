# S-09 control run — F-01 determinism control (baseline binary ×2 on S-05 session fixtures)

- 実施: 2026-12-15 / S-09（Implement。オーナー 2026-12-15 指示「Control run first, then
  merge」= G-B の前段。S-07 F-01 指名の control、定義は `../S-07-challenge-findings.md`
  :37-83・routing :258-260）
- 目的: S-05 で **腕間**に観察された ≥62k の greedy sha 割れ（step0/step3）が
  (a) fused kernel 固有の選択変化か (b) 既存の run-to-run 非決定かを、
  **baseline バイナリ（bbase）だけ**で同一 session fixture を 2 回走らせて判別する。
- 判定（S-07 の決着規則 :77-82 の語で）: **UNSTABLE（sha が動く）= (b) 側の決着**。
  同一バイナリでもセッション長の greedy 出力は run-to-run で再現しない。
  腕間 sha 差は baseline 自身のばらつき範囲内に収まる（step3 で直接確認、下記）。
  → S-07 の語どおり「long context の腕間 sha 主張は全般に意味を持たない」。**merge 判断
  への解釈は行わない**（G-B はオーナー）。

## 1. 結果（content_sha256・12 文字 prefix。全長は `sha_matrix.tsv`）

| step (prompt_n) | S-05 baseline | S-05 after | ctrl1 | ctrl2 | bbase 3 サンプル distinct / ctrl1 vs ctrl2 |
|---|---|---|---|---|---|
| step0 (61,961)  | `521e718fd2f5` | `bbdc4739fcc6` | `126c8bf3ead7` | `ca3ec80bb864` | **3/3 で別値 / MOVES** |
| step1 (77,478)  | `4da1cb1772ae` | `4da1cb1772ae` | `4da1cb1772ae` | `1dc83889fff0` | **2 値 / MOVES** |
| step2 (92,958)  | `24aa68069837` | `24aa68069837` | `24aa68069837` | `24aa68069837` | 1 値 / STABLE |
| step3 (108,438) | `bbcb3832e70c` | `f95bc86d61fc` | `bbcb3832e70c` | **`f95bc86d61fc`** | **2 値 / MOVES** |

読み（事実に限る。解釈は S-07 の語の範囲のみ）:

- **step0**: bbase の 3 回（S-05 + ctrl1 + ctrl2）が**全部別 sha**。S-07 F-01 の
  腕間割れ (`521e718f` vs `bbdc4739`) と同じ土俵で、**対照なしの 1 回実行では sha 一致も
  不一致も証拠にならない**ことが実証された。
- **step3**: ctrl2（baseline バイナリ）が **S-05 で after 腕の sha とされた
  `f95bc86d61fc` をそのまま再現**した。= 腕間差として観測された値の片側が、
  baseline 自身の run-to-run 分布の内部に現れた（1/3）。
- **step1**: 3 回中 1 回 (`1dc83889fff0`) が動く。61,961 を超える 77,478 でも非決定。
- **step2**: 4 回一致。ただし一致した 1 ステップが非決定の不存在を証明しない
  （step0 で 3/3 が動く以上、どこで一致しても 1 サンプルの一致だけでは決定論の証明にならない）。
  → 決定論の保証はステップごとに別実験が必要で、campaign は現在その手順を持っていない
  （S-07 F-01 (b) の主張どおり）。
- acceptance（DFlash・同一バイナリ 2 回でも変動）: step0 accepted/generated
  = S-05 baseline 80/135 → ctrl1 82/131 → ctrl2 83/128。draft 路径自体が
  run-to-run で揺れる（S-07 F-01 の corroborate 節と同一方向）。
- 総時間（内容と timings の分離）: TOTAL_SESSION **738.364 s / 735.713 s**
  （S-05 baseline 739.639 s に対し −0.17% / −0.53%）。**タイミングは安定、内容は非再現**
  — F-03 の「総時間は robust」側と矛盾しない。

## 2. 条件と同一性（comparability）

- **ビルドモード: JIT 既定**（`GGML_SYCL_DEVICE_ARCH` 未設定。orchestrator が
  `before unset = [UNSET]` を control.out に記録し、明示 unset 後に実行。
  conditions ヘッダ 2 本とも `build_mode=JIT (…S-01 blocked…UNCONFIRMED - assumption)`）。
  S-05 と同一。
- **腕バイナリ**: `bbase` = `/mnt/nvme/XeLlama.cpp/.packet002/repo/bbase/bin/llama-server`
  sha256 `3047c467a399…ea04ed`（S-05 baseline と**同一**。`--version` =
  `build 12943, commit 714a139ec` → `bbase_version.txt`）。after 腕には触れていない。
- **fixture: S-05 の実ファイルをコピー**（生成し直しではない）。sha256 一致確認済み
  （step0 `6516ad64…ba01` / step1 `47a4bd68…b041` / step2 `186deb29…8572` /
  step3 `a74ba72a…fb1b`。S-05 側も同値 = `cp -a` もともとの実物）。
  S-05 bundle の `run/fixtures/` は**非変更**（append-only）。
- **ハーネス**: 正本 `campaign/run-topk-mask-v3.sh` v3.1
  sha256 `b1fea5823ac42571857f7ba26f7f140f16d021953ec98d195890944967f51359`
  （Arc 機へ scp 後 sha 一致確認）。S-05 pinned v3 (`84104ed0…`) との差分は
  mechanism ゲートとドキュメントのみで、`phase_session` / `ask.py` /
  `summarize.py` はバイト同一（セッション機構は同一）。**初回利用前に on-host selftest
  実行**（result-002 §8.4 の運用。`selftest_host.txt`、SELFTEST OK・GPU 接触なし）。
- サーバ起動引数・env 7 変数・ub=2048・ctx 262144・seed 1234・temperature 0・
  `debug=plain` は S-05 session と同一（conditions ヘッダを同梱）。
  ctrl1/ctrl2 の conditions 差は arm/date 行のみ。
- 起動 cwd を git ツリー外（/home/opencode）にしたため、conditions の stale な
  `git=` 行は**そもそも出力されていない**（F-05 衛生対策の徹底。腕同一性は
  bin_sha + notes で持つ）。

## 3. 実行タイムライン・環境（`control.out` が正）

```
14:43:49Z orchestrator start（host ryzen-5600、service=inactive 確認、ARCH=UNSET）
14:43:50Z ctrl1 session START   pre-GPU used=62,021,632 B（アイドル基線）
14:56:26Z ctrl1 END rc=0        (12m36s)   12m37s (S-05 baseline と同規模)
14:56:46Z ctrl2 session START   pre-GPU used=62,017,536 B
15:09:18Z ctrl2 END rc=0        (12m32s)
15:09:39Z all done              post-GPU used=62,021,632 B（リークなし）
```

- **本番 llama-server は非接触**: 開始前に `llama-server.service = inactive`、
  終了後も inactive（orchestrator は service を起動も停止もしない。全 llama-server
  プロセスはハーネス自前のもので、post で 0 を確認）。
- **外部 GPU 消費者なし**: 起動前チェック（pgrep / who / fuser /dev/dri すべて空）+
  各 run 前の L0 サンプラ 62 MB（= S-05 のアイドル値）。kent のプロセスなし。
- **異常なし**: 両 run rc=0、クラッシュ/タイムアウトなし、
  `zgrep -c -E 'GGML_ASSERT|UR_RESULT_ERROR' run/ctrl{1,2}/session/server.log.gz` = **0 / 0**。
  per-step cache_n = 0 / 59,909 / 75,426 / 90,906（S-05 と同一 = 増分 prefill の
  ワークロード一性）。フォールバック関連のノイズなし（session は debug=plain）。
- 実行環境: Arc 機 `opencode@192.168.0.31`（oneAPI 2026.2、setvars source）。
  ホスト側作業ツリー `/mnt/nvme/XeLlama.cpp/.packet002/s09-control/`（証跡生ログ所在）。
  共有 git ツリーには書き込みなし。

## 4. 再抽出コマンド

```sh
cd campaign/packets/logs/packet-002/S-09-control
python3 sha_matrix.py        # 全長 sha 行列 + distinct/MOVES 判定（sha_matrix.tsv が出力）
grep -E "^RES" control.out   # 実行中サマリ（12 文字 sha・wall・cache_n）
grep TOTAL_SESSION run/ctrl*/session/session_summary.txt
cat run/ctrl1/session/acceptance_snapshots.tsv run/ctrl2/session/acceptance_snapshots.tsv
zgrep -c -E "GGML_ASSERT|UR_RESULT_ERROR" run/ctrl1/session/server.log.gz run/ctrl2/session/server.log.gz  # 0 / 0
head -8 run/ctrl1/session/conditions.txt   # JIT 注記 + bin_sha（ctrl2 も同一性）
```

S-05 側の対照値の再抽出（変更されていない bundle からの読み取りのみ）:

```sh
cd ../S-05-run/run
python3 -c 'import json
for a in ("baseline","after"):
    print(a, [(r["id"], r["content_sha256"][:12]) for r in map(json.loads, open(a+"/session/requests.jsonl"))])'
```

## 5. 成果物一覧（このディレクトリ）

`report.md`（本ファイル）・`control.out`（オーケストレータ証跡）
・`orch_s09.sh`（実行スクリプト）
・`run/ctrl{1,2}/session/{conditions.txt,requests.jsonl,session_summary.txt,acceptance_lines.txt,acceptance_snapshots.tsv}`
  と `server.log.gz`（サーバ生ログ。rep 用の `server.log` 生ファイルは `.gitignore` の
  `*.log` に含まれるためバンドルは gz のみ。ホストには生が所在）
・`sha_matrix.py` / `sha_matrix.tsv`（sha 行列抽出）
・`bbase_version.txt`（build 12943 @ 714a139ec）・`selftest_host.txt`（v3.1 on-host selftest PASS）
・`EVIDENCE_SHA256.txt`（ホスト側で生成した証跡 sha マニフェスト）

## 6. 限界

- 対照は bbase の**追加 2 回**（S-05 の 1 回と合わせて 3 サンプル）。非決定の存在は
  step0 の 3/3 distinct で決定的に示せたが、非決定の**発生率や機序**（どのカーネルの
  何が順序非依存か）は本 control のスコープ外で、ここでは特定しない。
- after 腕の run-to-run 対照は走らせていない（S-07 の定義は baseline ×2 で、それで
  判別は成立するため）。
- ≤34k（精度フェートの範囲）の決定論は本実行で**検証していない**。≥62k で非決定が
  確認された以上、≤34k の 6/6 AGREE も「run-to-run 対照を伴わない一致」として
  弱い証拠である点は、方法論の含みとして S-07 の表記どおり残る。
- GitHub push は実行環境に認証情報がなく不能（従前どおり）。本番 restart は
  non-touch のまま（owner 手順）。
