# S9-02 reuse_manifest — p007/p008 資産棚卸し（実測・2026-12-20）

- 実施: 2026-12-20（dispatch #90・Implement・desk・**GPU なし・Arc SSH なし・本番非接触**）
- 実測コマンドと全出力: `../raw/git_inventory.txt`（sha256 `a4302b39f964c17ad0dd640e9f73c4299e8e5583d6a616c9d1b8bbd8379b17c0`・読み取りのみ・ref 書き込みゼロを同ファイル末尾で実測）
- 教訓準守: 行数・件数は生再計数（requests.jsonl を直接集計）。**Arc パスへの `ls` は今 step 禁止**のため、Arc 実在の証跡は「コミット済 conditions/raw に記録された最終実測日」＋「S9-01 でライブ再ハッシュ済の 1 経路」で運搬し、**W1 窓頭の再実測を S9-05 受理条件②に接続**する（設計で閉じる）。

## 1. 計器ブランチ（git 身元・実測 2026-12-20 07:30 UTC）

| 資産 | ローカル ref（rev-parse 実測） | 状態 | bin 身元（コミット済 conditions/raw から転記） | Arc ビルド先（最終実測） |
|---|---|---|---|---|
| `p007-census2` | `54dfcb425089ee7ff5104aa758c6c2d5db0596d3` | **NOT-merged**（`merge-base --is-ancestor` 実測） | build **12988**@`54dfcb425` ＋ libllama.so `cecd3ee728f849fd…ed57ef`（S7-02 conditions 逐語） | `/mnt/nvme/XeLlama.cpp/.packet002/repo/p007census2/bin/`（S7-02 実測 2026-12-18） |
| `p007-ablate` | `7eca679bb94f32ce10cc2a048a5bd41638aa1458` | **NOT-merged**。census2 の**子**（祖先関係実測）。probe の系統には**入っていない**（§4 の逸脱発見） | build **12989**@`7eca679bb` ＋ libllama.so `922346dfea550a4d…5731`（S7-06 conditions 逐語） | `/mnt/nvme/XeLlama.cpp/.packet002/repo/p007ablate/bin/`（S7-06 実測 2026-12-18） |
| `p008-probe` | `9d4a7a986a5dcfbc334a77ac1388774228f931f0` | **NOT-merged**。census2 の子（census v2 + col 54–64） | build **12989**@`9d4a7a986` ＋ libllama.so `f92408eef76f9441…10ff1`・libggml-sycl `b3661657…d6cb`・llama-server `6880b78f…2260`（S8-03 conditions 逐語） | `/mnt/nvme/XeLlama.cpp/.packet002/wt-p008probe/p008probe/bin/`（S8-03 実測 2026-12-19） |
| `p008-fa` | `fa6f0e67fee5cc83670b77a8fb6fecf1fa4e9714` | **MERGED**（昇格 merge `1d0d5c21d`）。campaign tip の ggml/ と tree-identical を**本日再実測**（`git diff p008-fa campaign-2026-12 -- ggml/` = 0 行） | （計器でない・製品変更 174+/9−） | 昇格ビルドは下記 13014 系譜 |
| `p008-fa-meas` | `d29ab46d5f72546c16ba4ea5a015961713e28783` | **NOT-merged**（将来も NEVER MERGE）。= probe + fa cherry-pick。**p009-probe の親**（plan D1） | build **12990**@`d29ab46d5` ＋ libllama.so `a7236fb8a5c8c35e…572a`・libggml-sycl `303b4e04…6edc`・libllama-common `e555d8b3…5dfa`・llama-server `f4bb1f5e…2784`（S8-08/S8-09 conditions 逐語） | `/mnt/nvme/XeLlama.cpp/.packet002/wt-p008fameas/p008fa/bin/`（S8-08 実測 2026-12-19） |
| **本番昇格ビルド** | campaign tip（観測時 `86b78a932`）上の昇格 ops | bin **4/4 ライブ再ハッシュ一致済**（S9-01・2026-12-20 07:05 UTC＝**Arc 実在の最有力ライブ証跡**） | build **13014**@`1d0d5c21d` ＋ server `c09424aa…9031`/libllama `6c78c065…364d`/libggml-sycl `c004f0ec…53f4`/libllama-common `5d5aa1c4…b72e`（PROMOTION-RECORD §5） | `/mnt/nvme/XeLlama.cpp/.packet002/wt-p008merge/p008prom/bin/` |
| p006 系（参考） | `p006-gdn-fuse`=`bba7cbd4e`・`p006-probe`=`8e27b0df4`（rev-parse 実測） | 保持・非 merge（p006 NO-GO 確定済み）。census v1 の祖先 | — | microbench 出力は git 側（§3） |

remote-tracking ref の値も同ファイルに記録（`origin/campaign-2026-12`=`2badfc287` で 2 commit 遅れ＝push 未達のまま＝地図 §オーナー待ち。**本 step は push せず・fetch もせず**）。

## 2. greedy sha 系譜の生再計数（requests.jsonl 直接集計・2026-12-20）

正典 sha（result-008 §6 の全文字値と一致を raw で確認）と、その値を持つ**実行腕の実数**（教訓: 生再計数）:

| 文脈 | content_sha256（全文字） | S7 腕（S7-02/03） | S8 腕（S8-03/04/08/09） | 合計 |
|---|---|---|---|---|
| short | `ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630` | 4（short_verify_on/off・short_decode_on/off） | 6（w1_short_censoff/verify_on/decode_on・w2_short_censoff・**w3_short_base・w3_short_gate**） | **10** |
| 40k | `d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8` | 3（k40_verify_on/off・k40_decode_on） | 8（w1_k40_base_off/verify_on/decode_on・w3_k40_base/dbg_base/**gate**・w3_warm_dbg_gate＋superseded 1 本含む） | **11** |
| 108k | `a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72` | 4（k108_warm/verify_on/off・decode_on） | 6（w2_k108_warm_off/verify_on/decode_on・**w4_k108_base・w4_k108_gate**・w4_warm_gate） | **10** |

- 系譜外 sha 2 値も同ディレクトリに実在（誤読防止のため名指し）: `473020b7…`＝w3_needle_gate の needle 腕（3 リクエスト・別 fixture 系統）、`fc0d806d…`＝w1_short_verify_l2（**npred=8 の VERIFICATION-ONLY 腕**・conditions に "not a measurement arm" 明記）。**系譜判定に使いしない。**
- **QMAX=4 ゲート腕（gate 群）が S7 系譜 sha と完全一致**していることが S8 全窓の生データで再確認できた（canon の「同値継承」の実証基盤・詳細は `lineage_canon.md` §2）。

## 3. 分解手順・analyzer・ゲート・fixture の回収場所（`git ls-tree` で TRACKED 実測）

| 資産 | 所在（campaign-2026-12 追跡済） |
|---|---|
| 分解表正本（QMAX 未設定） | `logs/packet-007/S7-04/analysis/decomposition.txt`（生成器 `s704_decomposition.py`） |
| ceiling 算法 | `logs/packet-007/S7-06/analysis/{s706_ceiling.py,ceiling_w3.txt}`・`S7-07/analysis/{s707_ceiling.py,ceiling_w4.txt}` |
| run/batch スクリプト（W2 雛形） | `logs/packet-007/S7-02/scripts/{s702_run.sh,s702_batch.sh,s702_lib.sh,s702_phase0.sh}` |
| 108k 窓スクリプト（W3 雛形） | `logs/packet-007/S7-03/scripts/`（`s703_lib.sh` 実測）・108k gate 窓は `logs/packet-008/S8-09/scripts/`（`s809_{run,batch,lib,phase0_arc,postwindow_arc}.sh`・`s808_c1_gate.sh` 同梱） |
| ablation 窓スクリプト（W4/W5 雛形） | `logs/packet-007/S7-06/scripts/`・`S7-07/`（arm 構成は result-007 §4） |
| **Δ1 正典（dual-mode ゲート）** | **`logs/packet-008/S8-08/scripts/s808_c1_gate.sh`**（先頭に合法ペア表・FATAL 集合・exit 0/41/2 の仕様コメント。base/gate 2 モード） |
| census analyzer | `logs/packet-008/S8-04/analysis/s804_analyze.py`（列 54–64 対応・MEASURED-CORRECTION-2 の q_rows キー読み） |
| round 定義の文書正本 | result-007 §1-2（verify=decode 窓内連続 48 行／plain decode=target∧n_gdn=1∧n_gdn_replay=0 の 48 連続行）。S7-02 で検証済・S8 で再検証 |
| microbench（K3 候補②の前例） | `logs/packet-006/S6-04/scripts/s604_micro.sh` ＋ 出力 `arc_evidence/micro/microbench-b12987.{tsv,stderr}` |
| fixture 3 点（Arc 側・sha はコミット済証跡） | short `/mnt/nvme/XeLlama.cpp/.packet002/p005-run/s510/fixtures/greedy-a.txt` sha256 `57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626`／40k `.packet002/p006-run/s604/fixtures/s604-40k.txt` sha256 `136579bd7f13aca84fe12cd85677574a1f513f3d86c8365ec0519cb6f3e038fd`／108k `.packet002/p007-run/fixtures/s701-108k.txt` sha256 `a2324a90c3bbe5f2d11284405e222fe6fe2f386d3ca71216bc94c3ae72ebcd02`（109,158 tok）。W 窓頭で sha 再照合（run 手順の conditions 記録に含む） |
| 入口データ正典 | `result-007` §3/§4/§13・`result-008` §5/§6/§13/§14・`logs/packet-008/PROMOTION-RECORD.md` §3（env 全文字）/§5（bin 身元 4 点）/§4（restart runbook） |

## 4. 逸脱発見（実測・S9-04 への引継ぎ）

**plan §S9-09 の仮定「`p009-probe` の ablation レイヤー＝`P007_ABLATE` 系譜が meas に積んでいる」は実測で不成立。**

- 実測（`raw/git_inventory.txt` DRIFT CHECK 節）: `P007_ABLATE` を含むファイルは **p007-ablate の ggml/ に 2・p008-fa-meas の ggml/ に 0**。系統関係も `ablate NOT ancestor-of probe`（両者は census2 `54dfcb425` の**兄弟**）。
- 帰結: **W4/W5 の ablation を D1 の単一計器（p009-probe）でやるなら、S9-04 で ablate レイヤーを p009-probe に純加算で載せる作業が追加で必要**。積まずに W4 を組むと `P007_ABLATE` 設定が無視され（env 不正値扱いは fail-CLOSED にしないと黙って全腕 base 走になる）— 見逃すと ablation が全腕無効のまま窓を消化する事故になる。
- 載せ替えの見立て（実測サイズ）: ablate 層は census2 比 **ggml/ 2 files +259/−3**（`ggml-sycl.cpp` +44 と新ヘッダ `p007_ablate.hpp` 218 行）・全体 7 files +664/−3（`p007_ablate/` テスト一式含む）。p008 系譜も `ggml-sycl.cpp` を触るため cherry-pick 衝突はあり得るが小規模。**決定は S9-04（実装 step）の権限**で、S9-03 probe 設計と同時に見積もる。
- 代替案（比較のため・不採用主張ではない）: W4 だけ p007-ablate＋fa cherry-pick の別ビルド — D1 の単一系統原則に反するため第一案ではない。
- 影響範囲: W1（base 再現＋K3/K5 probe）・W2/W3（分解）は `P007_ABLATE` 不要で**無影響**。canon 設計（`lineage_canon.md`）も無影響。

## 5. 教訓運搬表（plan 受理条件④・W 手順への接続先）

| 教訓/正典 | 内容 | W 手順への接続先 |
|---|---|---|
| **C5** | `GGML_SYCL_SPARSE_FA=1` 欠落時 sparse 全死（既定 0）。QMAX だけ立てても無効 | 全腕 env 全文字（`lineage_canon.md` §4）に含める＋**各走起動後に qmax_dump 相当の env ダンプ行を実測記録**（S8-08/09 の `sparse_fa_qmax=ACTUAL` 前例） |
| **Δ1 ゲートモード** | 合法ペア表 `{q1:{1,2},q2:{1,8},q3:{1,9},q4:{1,9}}` ∧ sparse+{4..7} FATAL ∧ sparse∧4<q<32 FATAL。base モード（QMAX 未設定）は S8-04 canon 厳密（legacy q==1 のみ・sparse∧{8,9} FATAL） | p009 の計測腕は**すべて QMAX=4 → gate モード**が正本（`s808_c1_gate.sh TSV gate`）。base モードは sha 不一致時の F-02 切り分け（QMAX 未設定対照腕）でのみ使用 |
| **R1 読み** | anom 判定は FA 行（`fa_q_rows≠−1`）に読む。非 FA 行は anom∈{0,16} 許容 | 全窓の C1 ゲート実行時に gate スクリプトが実装済み（S8-04 以降の系譜）。analyzer 自作書き換え時に注意 |
| **MEASURED-CORRECTION-2** | dispatch は q_rows キー（108k verify の 15/191 prod 行は q=1 full-reject 丸の sparse 行） | 分解・発火数えの再実行時（S8-04 analyzer 準拠）。生再計数律と一体 |
| JIT 定常 | 398 files / 731,680 kB 不変（新規 kernel ゼロの機械検波器） | S9-04 受理③＋各窓前後 |
| 扰动比系列 | 1.343/1.552/1.256/1.207（census 水増し）。日跨ぎ ±0.1% 級（先例帯 +0.05〜0.27%） | S9-06 受理④（突合）・band 再計算（U_prod=U×r） |
| bin 身元 | `--version`＋libllama.so（＋libllama-common.so）の組。llama-server 単独 sha は不可 | 全窓前 MATCH 照合（S9-05 受理②） |
| Arc ops | ログインシェル dash / `LD_LIBRARY_PATH=` 前置き陷阱 / ssh stdout は初めから tee / tar 一括取得 / ハング系 harness cap / 窓前スモーク | W1〜W5 実装時のスクリプト規約（`SSHPASS=$(sh ap.sh)` 経路のみ・ヘルパを cat しない=S9-01 教訓） |
| git 安全 | `git add -A` 厳禁（path-scoped＋ファイル数ガード）/ push 禁止（読み取り remote 照会のみ可） | 本 commit 含む全証跡 commit |
