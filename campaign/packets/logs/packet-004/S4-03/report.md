# S4-03 報告 — GPU 実測系列 A: reserve 内訳取得＋slope 再確認（直列・先）

- 実施: 2026-12-16（Arc 機 ryzen-5600 / Arc 側 run 場 `/mnt/nvme/XeLlama.cpp/.packet002/s403/`）/ Implement（Row dispatch launch #30）
- 受理条件の正本: `.workflow_doc/10_plan.md` v1 §Task Breakdown S4-03 行（D3/D7・R1/R3/R6 拘束力あり）。replay run は行っていない（S4-07 との直列順守）
- 生証跡: 本ディレクトリ（`arc_raw/` = Arc 側ツリーの複写。以下「raw 所在」はこれに対するパス）
- GPU 窓の実績: A/B 13:50:07Z→13:58:26Z（8分19秒）＋ C/D 14:13:11Z→14:14:04Z（53秒）。計 ~9 分（見積 45–65 分を大きく下回った。教訓参照）

## 結論（先に）

1. **slope 再確認 PASS・無摂動**: patched 腕の slope は ub2048 **17.0740** / ub512 **1.0302** KiB/token。同一計器の bbase 参照（S-05 baseline 17.0736 / 1.0299）に対する乖離は **+0.0004 / +0.0003 KiB/token**（閾値 1 KiB/token → R3 非発火）。さらに厳しい照合として S-05 **after 腕**（bafter=`431b7ccf4`=p004log と製品同一＋ログ patch）の vram 8 サンプルと **±12 KiB（1–3 ページ）**で一致 — 37 行ログ patch の割り当てへの摂動は実測ゼロ。
2. **内訳ログ取得済み**（ub2048/ub512・テンソル別 8497 ノード・機械可読 TSV）。ただし **llama-server の既定 verbosity では内訳ログが物理的に出力されない**ことを突き止め、`-lv 4` の load 専用腕（C/D・単一名指の逸脱）で取得した（§Design-deviations-B）。
3. indexer KV・sel-mask・score の実測値の所在を raw に記録済み（§③c。`tensor_locations.txt` と `reserve_summary.json`）。
4. 停止条件 R1（稼働検出）・R3（乖離）・R4（sha ドリフト）いずれも**非発火**。run 後 teardown・service 状態実測済み。

## ① guards 実測（run 前 / run 後）

全 guards は読み取りのみ（`orch_p004_s403.sh` / `s403_breakdown.sh` に実装。手順は orch_p004_replay.sh と同一: service→pgrep→fuser→L0≤1 GiB）。raw: `arc_raw/window.out`、`arc_raw/breakdown.out`。

| 時点 | service | pgrep llama-server | fuser /dev/dri | L0 used（アイドル基線 ~62 MB） |
|---|---|---|---|---|
| pre-window（13:50:09） | inactive | 0 | 無 | 62,029,824 |
| pre-ub2048（13:50:09） | inactive | 0 | 無 | 62,021,632 |
| between-arms（13:54:16） | inactive | 0 | 無 | 62,025,728 |
| post-run（13:58:26） | inactive | 0 | 無 | 62,025,728（post_stop サンプル復帰済み） |
| breakdown-ub2048 前（14:13:11） | inactive | 0 | 無 | 62,021,632 |
| between-breakdown-arms（14:13:37） | inactive | 0 | 無 | 62,017,536 |
| **最終 teardown 記録（14:14:04）** | **inactive** | **0** | **無** | **62,017,536** |

R1 非発火（本番 llama-server は窓の前後を通じて inactive。昇格後 restart なしを実測）。各腕の teardown 後 VRAM は pre_load と同値に復帰（`vram_samples.tsv` post_stop 行）。

## ② 2 腕起動完了と bin sha 照合

- **p004log bin sha 再照合 2 回**（ssh 事前チェック＋orch pre-audit）: `47e6b477117d02f193eb173937ae66b8adb5874c2b049c8df40f4d8739b8c554` = S4-01 記録と一致。bbase `3047c467…ea04ed`・bafter-p003 `3321b51e…3122f`・ハーネス `run-p004-replay.sh` `e7640305…`・nest clone HEAD `0adf435ae`（ref `p004-capacity`）・共有ツリー HEAD `431b7ccf4` すべて非変更実測（`arc_raw/pre_audit.txt`）。R4 非発火。
- A/B 腕（probe・slope 用）: 正規ハーネス `run-p004-replay.sh vram`（v3.1 由来・無改変）で ub2048・ub512 を本番形状・env 8 変数（`ZES_ENABLE_SYSMAN=1` 含む・D3）で 1 起動ずつ。conditions ヘッダ完備（`run/p004log/vram/ub*/conditions.txt`: build_mode=JIT (owner-confirmed 2026-12-16)・bin_sha・env 8 変数実値・kv/ts/ub/ctx・dflash）。`LLAMA_RESERVE_TENSOR_LOG=1`（非空・F-01・両腕 ON・ON/OFF 混在なし）は conditions の notes と `observability_env.txt` に実値記録。
- C/D 腕（内訳用・load 専用）: 同一 argv に `-lv 4` のみ追加（§Deviation-B。argv を `breakdown/ub*/argv.txt` に記録、server 起動は `s403_breakdown.sh`）。load 完了＝health OK 確認後に停止。
- assert/UR エラー 0 を 4 腕すべてで実測（`assert_ur.txt`）。
- 観察（非阻害）: 起動ログの `git=campaign-2026-12@431b7ccf4` 行はハーネスが cwd（s403 は共有ツリー配下）で解決した**外側ツリー**の値。bin の出自は `bin_sha=47e6b477…` と notes の `bin=p004log@0adf435ae` が正本（S4-01 の --version 記録 build 12963 commit 0adf435ae と整合）。

## ③ 内訳ログの取得状況

### ③a A/B 腕では内訳ログが「出ない」（根因特定・生ログは証拠として保持）

A/B の server.log（verbosity 既定 3）には patch 出力ゼロ。原因はログ機構:
`common/common.cpp:415` が `common_log_default_callback` をインストールし、llama ライブラリの `GGML_LOG_LEVEL_INFO` を **LOG_LEVEL_TRACE(4)** に写す。既定閾値 3 では捨てる（`common/log.cpp:548-558`）。既存の `sched_reserve: reserving … / compute buffer size` INFO も**bbase の S-05 ログを含めて全 server ログに出ていない**（読み取り実測: `packet-002/S-05-run/run/baseline/vram/ub2048/server.log` に sched_reserve 系 INFO なし・WARN のみ）。つまり S4-02 の patch（INFO 出力）は挙動として正しく、llama-server の既定ログ設定で見えないだけ。A/B の空の `reserve_breakdown.tsv`/`reserve_summary.txt` はその証拠として保持。
**教訓: patch のログ有効性は「env 設定＋server.log 実在」では確認できない。ログ機構側の閾値まで含めて実挙動確認が必要（F-04 の「env ON 確認」は INFO 経路では不十分）。**

### ③b C/D 腕（`-lv 4`）で取得完了

- **kind=node 行数: 8497/腕**（BEGIN の宣言ノード数と完全一致。パース欠損 0・匿名ノード 0。パースは行頭 `kind=node`＋キー锚 idx=/op=/ne=/nbytes=・F-02 準拠。`parse_breakdown.py`）
- ブロック構成（sched_reserve 呼び出し 3 回＝対象モデル pp reserve＋drafter ctx reserve×2 と推定。解釈は S4-04）:

| block | 宣言=解析ノード数 | 名目 nbytes 和 @ub2048 | @ub512 | 実測 compute buffer（server.log の既存 INFO 行） |
|---|---|---|---|---|
| 0（対象モデル pp） | 7115/7115 | 213,743.49 MiB | 87,087.61 MiB | `Meta() compute buffer size = 3245.12 MiB` + `CPU 420.13 MiB`（@512: 1620.12 + 107.85） |
| 1・2（drafter） | 691/691 ×2 | 3,404.58 MiB ×2 | 同値（ub 非依存） | `SYCL0 274.90 MiB` + `SYCL_Host 6.13 MiB`（両腕同値） |

- **F-03 注記（必須）**: 「名目 nbytes 和」「nodes_total」は**上界**。ggml-alloc の alignment/reuse を反映しない（名目 213 GiB → 実割当 3.2 GiB）。突合表を作る S4-04 は実割当側（compute buffer size 実測・probe 増分）との対応を取ること。raw には無手当て。
- 機械可読生: `breakdown/ub*/reserve_breakdown.tsv`（block・idx・name・op・ne・nbytes）、集計 `reserve_summary.json`（top15・by-op）、ub 差分表 `breakdown/ub_compare_moving.tsv`（**ub で動くノード 3084 個**・同サイズ不変 5413 個。上位は `indexer_sel-*`（TOP_K_MASK `ne=[262144,2048]`=1073741824 B）と `kq_mask_qsa-*`（RESHAPE 同 shape）のペア、各 +805,306,368 B）

### ③c indexer KV・sel-mask・score の実測値の所在（raw 記録・帰属判断は S4-04）

- `breakdown/ub*/tensor_locations.txt`（server.log の line 番号付き grep: `indexer|index_kv|sel_?mask|score`）:
  - indexer KV cache 生成行: **`221: creating indexer KV cache, size = 262144 cells`**、対応バッファ実測 **`llama_kv_cache: Meta() KV buffer size = 1088.01 MiB`**（=1088.01×1024/262144 = **4.25 KiB/token**。シート §既知事実「indexer KV 約 4.25」と数値一致）
  - 本体 KV: `llama_kv_cache: Meta() KV buffer size = 4160.00 MiB`（drafter 側は non-SWA 262144 cells/SWA 2304 cells/`SYCL0 KV buffer size = 45.00 MiB`）
  - **sel-mask**: `indexer_sel-<layer>` op=TOP_K_MASK `ne=[262144,2048]` **1,073,741,824 B（1 GiB）/16 層**（@2048）、`ne=[262144,512]` 256 MiB/16 層（@512）。対になる `kq_mask_qsa-<layer>` RESHAPE も同サイズ
  - **score**: `indexer_score-<layer>` op=LIGHTNING_INDEXER `ne=[65600,2048]` **537,395,200 B（512.5 MiB）/16 層**（@2048）
  - indexer 設定（GGUF kv）: head_count=4・key_length=128・top_k=2048（`tensor_locations.txt` line 69-71）
- これらの数値の再抽出は `zgrep -n` を伴う（§再抽出コマンド）。上界注記（F-03）は score/sel-mask 行にも妥当。

## ④ probe 3 点×2 腕の slope と bbase 参照比

probe は pp 2k/8k/16k・vram_used 付き（`probes.jsonl`。prompt_tokens 3564/14256/28539 = S-05 と同一ワークロード、content_sha `3bd51ab9c14f…` 一致）。wall: ub2048 19.5/67.2/138.8 s、ub512 19.4/68.4/141.3 s（S-05 の 19.7/68.4/141.8 前例帯）。

| 腕 | patched slope（KiB/token, n=3, r2） | 同計器 bbase（S-05 baseline） | **乖離** | 閾値 | 判定 |
|---|---|---|---|---|---|
| ub2048 | **17.0740**（r2=0.675408） | 17.0736 | **+0.0004** | 1.0 | R3 非発火 PASS |
| ub512 | **1.0302**（r2=0.674940） | 1.0299 | **+0.0003** | 1.0 | R3 非発火 PASS |

bbase 参照の位置づけ（D7・計画 R3 の計器問題の解消。→ §Design-deviations-A）:
- **シート 3 値 42.6/39.7/37.4 は参照引用**（単体 B60 の判別計器。S-05 README:53-55 が「絶対値比較不可」と裁定済み。bbase 自身がこの probe 計器で 17.07/10.81/1.03 を出すため、42.6 との差（ub2048 で −25.5・ub512 で −36.4 KiB/token）は計器差であって摂動の指標にできない）。`arc_raw/slope_check.txt` に両方の乖離を生記録。
- 補強照合（S-05 **after 腕**=`431b7ccf4`（p004log と製品同一）の同一計器サンプル比）:

| サンプル | S-05 after ub2048 | p004log ub2048 | Δ | S-05 after ub512 | p004log ub512 | Δ |
|---|---|---|---|---|---|---|
| loaded | 35,168,219,136 | 35,168,231,424 | +12 KiB | 31,760,338,944 | 31,760,330,752 | −8 KiB |
| probe_2048 | 36,385,742,848 | 36,385,746,944 | +4 KiB | 32,530,718,720 | 32,530,710,528 | −8 KiB |
| probe_8192 | 36,847,398,912 | 36,847,407,104 | +8 KiB | 32,558,583,808 | 32,558,583,808 | 0 |
| probe_16384 | 36,847,529,984 | 36,847,534,080 | +4 KiB | 32,558,587,904 | 32,558,575,616 | −12 KiB |

slope: after 17.0740/1.0304 vs patched 17.0740/1.0302。**patch 由来の差分はページ単位（≤12 KiB）以内**。
- **観察（S4-04・S4-09 へ）**: bbase（S-05 baseline）との loaded 比較では ub2048 −2,610,294,784 B（−2489 MiB）・ub512 −491,859,968 B。これは **bbase@`714a139ec` → `431b7ccf4` の製品差（fused TOP_K_MASK: `ggml-sycl.cpp`・`top-k-mask.{cpp,hpp}` の 3 ファイル、workspace 実測 `git diff --name-only 714a139ec 431b7ccf4`）に一致**。after 腕比で ±12 KiB である以上、**ログ patch でも ZES でもない**（上の表）。
- **ZES（D3）の割り当て影響は実測ゼロ**: p004log は env 8 変数（ZES=1）で、S-05 after 腕は env 7。全サンプル ±12 KiB 一致 → 本番形状（明示 `-c 262144`）では `llama_params_fit` 経由の割り当て変化は起きなかった（packet-003 F-10 の「割り当て圧は除外されていない」に対する、この条件での消極的実証）。

## ⑤ 停止条件の非発火確認

- **R1**（本番稼働で停止報告）: 発火せず。全 guards green（§①）。run 後の service 状態も実測（inactive）。
- **R3**（slope 乖離 >1 KiB/token）: 発火せず（+0.0004/+0.0003。§④）。
- **R4 系**（bin/HEAD sha ドリフト）: 発火せず（§②。run 前 2 回実測一致）。
- ハーネス die（probe 失敗・server 起動失敗）: なし（全 rc=0、probe 6/6 完走、assert/UR 0）。

## Design-deviations（実装一存の裁定・Design Arbitration）

**A. R3 照合対象を「同計器 bbase」に解決した**（計画 R3/D7 の文言は bbase 3 値=42.6/39.7/37.4 と読める）。根拠: 42.6/39.7/37.4 は単体 B60 判別計器で、本 step の probe 計器（2-GPU 分割・1 起動 3 点 OLS）とは絶対値比較不可が S-05 README の裁定（bbase 実測 17.07/10.81/1.03）。**リファレンス binaries 自身が不合格になる閾値は摂動検出器として機能しない**ため、R3 の趣旨（計測器が測定対象を触ったか）に沿って同計器 bbase（17.0736/1.0299）+ 閾値 1 KiB/token をゲートとし、加えて同製品系の after 腕と ±12 KiB 照合を実施（上の表）。シート 3 値との乖離も `slope_check.txt` に並記し、参照引用の扱いを raw で不明瞭にしなかった。判定結果（非発火）はどちらの読みでも変わらない（42.6 比の乖離は計器差として説明済み・bbase 実測自体が同じ乖離を示す）。

**B. 内訳ログ取得に `-lv 4` の load 専用腕（C/D）を追加した**。llama-server の既定 verbosity(3) では llama-lib INFO がログ機構で捨てられる（§③a・コード根拠付き）。A/B の argv は本番形状のまま（slope 証拠の純度）を優先し、内訳のみ単一名指の逸脱（`-lv 4` はログ閾値のみ。割当経路ゼロ diff・conditions.txt に逸脱として明記）で取得した。S4-08 の硬ゲート3 照合では「単一逸脱＝-lv 4（observability-only・C/D 腕のみ）」として名指し済み。A/B（slope/R3 の証拠）に逸脱なし。

## 制約順守

- 触った場所: Arc `.packet002/s403/`（新規）と同 nest clone の読み取りのみ。nest clone の git 状態は不変（HEAD `0adf435ae` のまま・再実測）。**共有ツリー `/mnt/nvme/XeLlama.cpp` への git 書き込みゼロ**（HEAD `431b7ccf4` 前後一致実測・`pre_audit.txt`）。
- 本番サービス非接触（inactive 実測のみ）・前提シート/地図/state への書き込みなし・merge/push/tag なし。前世代証跡（packet-002/003）読み取りのみ。
- SSH 資格情報はファイル・証跡・コミットに書き出し済みゼロ（ControlMaster ソケットと環境変数のみ。セッション終了時に `-O exit`）。
- GPU は A/B→C/D の単一直列。replay run 非実施。

## 見積と実測（R6: 無音区間の実績）

- A/B 窓 8分19秒（ub あたり load ~2.5 分＋probe 3 点 ~230 秒＋teardown）。C/D 窓 53 秒（page cache 温存で load ~20 秒）。最長無音は probe-16k の ~139–141 秒（16k pp 141.8s 前例どおり）。orchestrator は行単位で progress を出し続けた（`window.out`/`breakdown.out`）。
- 計画見積 45–65 分に対し実績 ~9 分（**教訓: 同一セッション内で page cache が温まっていると load は 20 秒台。見積は cold 基準で、warm 時は大幅下回りを報告に明記**）。

## 再抽出コマンド

```sh
# workspace（/workspaces/XeLlama.cpp/campaign/packets/logs/packet-004/S4-03）
cat arc_raw/slope_check.txt                                             # ④の全乖離
cat arc_raw/run/p004log/vram/ub2048/slope.txt arc_raw/run/p004log/vram/ub512/slope.txt
grep -h guards arc_raw/window.out arc_raw/breakdown.out                  # ①の全 guards
python3 - <<'PY'   # 内訳ノード数・ブロック和（C/D）
import json
for ub in ('2048','512'):
    s = json.load(open('arc_raw/breakdown/ub%s/reserve_summary.json' % ub))
    print('ub'+ub, [(b['BEGIN_n_nodes'], b['parsed_nodes'], b['parsed_MiB'], b['END_nodes_total_MiB']) for b in s['blocks']])
PY
grep -c "" arc_raw/breakdown/ub2048/reserve_breakdown.tsv   # 8498 = 8497 ノード + header
head -4 arc_raw/breakdown/ub_compare_moving.tsv              # indexer_sel/kq_mask_qsa が最大 delta
grep -m2 -E "KV buffer size|indexer KV" arc_raw/breakdown/ub2048/tensor_locations.txt
zgrep -c "kind=node " arc_raw/breakdown/ub2048/server.log.gz  # 8497（生ログ側の再計算）
# slope の再計算（probes.jsonl から）: python3 ../../packet-002/S-05-run/run/tools/slope.py <probes.jsonl> /dev/stdout
# Arc 機（bin 同一性の現在実測）:
# sha256sum /mnt/nvme/XeLlama.cpp/.packet002/repo/p004log/bin/llama-server   # 47e6b477…b8c554
```

## 成果物一覧

`report.md`（本ファイル）・`arc_raw/`（= Arc 側 s403 ツリーの複写。orch/breakdown 各スクリプト・window.out/breakdown.out/pre_audit.txt/slope_check.txt・A/B = `run/p004log/vram/ub*/`（conditions/probes/probe txt/slope/vram_samples/l0 audit/server.log.gz/observability_env/assert_ur/空 reserve_* = ③a の証拠）・C/D = `breakdown/ub*/`（conditions/argv/reserve_breakdown.tsv/reserve_summary.json/tensor_locations/vram_l0_audit/assert_ur/server.log.gz）＋ `breakdown/ub_compare_moving.tsv`。ハーネス `run-p004-replay.sh`（sha `e7640305…`）は S4-05 バンドルの正本と同一物のコピーで、raw に含まれる）・`EVIDENCE_SHA256.txt`（manifest）
