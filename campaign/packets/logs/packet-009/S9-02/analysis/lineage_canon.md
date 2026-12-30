# S9-02 lineage_canon — QMAX=4 base 系譜 canon 設計（D2 の具体化）

- 実施: 2026-12-20（dispatch #90・Implement・desk・GPU なし・Arc 非接触・本番非接触）
- 正典: `10_plan.md` D2（方針）＋ §S9-02（内容必須②③④）・`packet-009` 条項 2・`PROMOTION-RECORD.md` §3/§5・`result-007` §1-2/§3・`result-008` §6
- 実測ベース: `../raw/git_inventory.txt`（git 身元・系譜関係・sha 系譜の生再計数）＋ `reuse_manifest.md`

## 0. この設計がやること・やらないこと

**やる**: QMAX=4 本番形状の base canon を `(greedy sha 値, bin 身元, env 全文字)` の**タプル宣言**として定義し、pre-gate（S7）系譜との対応表と、W1/W3 窓頭での**鎖締めの手順**（発動はしない＝sha 取得は窓の仕事）を設計する。

**やらない（発明禁止）**: 「観測された稼働実値」の捏造。S9-01 実測のとおり本番 llama-server は **inactive**（05:55:49 UTC・意図的 stop 签名）で、稼働プロセスからの env 実測は不能。**QMAX=4 稼働の直接証跡は等級 0**（unit `StandardOutput/StandardError=null`＝ログ経由証跡が構造的に不可能・Δ3 強化）。よって canon の env 要素は**宣言系譜**（PROMOTION-RECORD §3 env 全文字＋§5 bin 身元 4 点＝S9-01 でライブ再ハッシュ 4/4 一致済）とのタプル宣言であり、実走で締めるのは W1 以降の base 再現走まで。

## 1. canon タプルの定義

各文脈 `C ∈ {short, 40k, 108k}` について:

```text
QMAX4_CANON(C) := ( sha(C), BIN, ENV )
  sha(C) := S7 系譜の値そのもの（§2 対応表・新値の発明なし）
  BIN    := 2 層で持つ:
     (a) 本番 bin 身元 = build 13014@1d0d5c21d ＋ 4 点 sha（PROMOTION-RECORD §5。
         S9-01 が wt-p008merge でライブ再ハッシュ 4/4 一致＝canon の「対象」側の身元）
     (b) 計器 bin 身元 = p009-probe（S9-04 ビルド。親 p008-fa-meas@ d29ab46d5・
         build 12990 系譜。canon 鎖を実走で締める「実行」側の身元。
         ggml/ 製品層 = 本番製品層 + 計器層のみ は S9-04 受理④で機械再確認）
  ENV    := env8 + GGML_SYCL_SPARSE_FA_QMAX=4 の全文字（§4。PROMOTION-RECORD §3 が env 正本）
```

**同値継承の論拠（発明ではなく実測で支える宣言）**:
1. `result-008` §6: S8 の QMAX=4 実走腕（計器 build 12990・`d29ab46d5`）で greedy content sha が S7-03 系譜と**完全一致**。本 design で requests.jsonl を**生再計数**し直すと、ゲート腕を含む S8 腕 6〜8 本／文脈が系譜 sha と一致（§3 の対応表の列に実数）。特に **40k `w3_k40_gate`・108k `w4_k108_gate`** は sparse q4×352 ライドが実際に発火したゲート ON 腕（`sparse_fa_qmax=ACTUAL GGML_SYCL_SPARSE_FA_QMAX=4` の conditions 逐語・`raw/git_inventory.txt` に転記）で、sha は系譜と同一。
2. 機構注記（plan D2）: decode（q=1）路は QMAX 設計上不変。verify の multi-row ライドは選択不変が**複合証拠**（result-008 §7-1 の射程: 独立 digest 計器なし・byte-identity は単一コーパス seed 1234 実測で保証でない）。→ canon の射程として名指しで随行させる。
3. bin 層の接続: campaign tip の ggml/ は `p008-fa` と tree-identical（**本日再実測**・`git diff p008-fa campaign-2026-12 -- ggml/` = 0 行）。p009-probe はこの系譜に host 側計器層のみ加算（新規 SYCL kernel ゼロ）。よって計器 bin での sha 一致は本番製品層の greedy 等価の証拠になる（計器層の非干渉自体は OFF probe と greedy sha 一致で各窓実測＝S8 前例）。

## 2. S7 系譜 ↔ QMAX=4 対応表（受理条件②・result-008 §6 と全対応）

| 文脈 | pre-gate 系譜 sha（gate 前正典・変更しない） | 生成腕（S7・生再計数） | QMAX=4 実走一致腕（S8・生再計数） | W1/W3 鎖締めの期値 | fixture（sha256） | 封窗口 |
|---|---|---|---|---|---|---|
| short | `ae691a6e91373963d1196fa6ffddf49037d191d99c84e114719abbc5f5cc1630` | 4 腕（verify/decode×on/off・S7-02） | 6 腕（`w3_short_gate`・`w3_short_base` 含む） | 期値＝同値（完全一致で宣言） | `greedy-a.txt` `57c39b38…db626` | **W1** |
| 40k | `d17ff43c0e7de9f1427cf025cd5586978a05685c8d79bb50424b48f3753af5b8` | 3 腕（S7-02） | 8 腕（`w3_k40_gate`＝q4×352/q2×32 発火腕含む・superseded 1 本込み） | 同値（完全一致で宣言） | `s604-40k.txt` `136579bd…38fd` | **W1** |
| 108k | `a2433232ff18aa7c75d96def82f2a42f24a6edd4d2feef84059a0acbe7f3df72` | 4 腕（warm 含む・S7-03） | 6 腕（`w4_k108_gate`＝q4×352＋q1 leg 発火腕含む） | 同値（完全一致で宣言） | `s701-108k.txt` `a2324a90…bcd02` | **W3** |

- 系譜 sha の出典: result-008 §6（short/40k は全文字・108k は省略形で提示）→ 全文字値は S7-03/S7-07 の requests.jsonl と S8-04 の `s804_lib.sh`/`s804_analyze.py` 定数から確認（`raw/git_inventory.txt` の生再計数と突合済・乖離なし）。
- 分解文脈との対応: result-007 §3 の 6 腕（short_verify_on/short_decode_on/k40_*/k108_*）がそのまま §2 表の 3 文脈に対応（verify/plain decode を区別しない — greedy sha は同一腕群で全一致）。S8-03 の `w1_short_verify_l2`（npred=8・verification-only）と needle 腕（`473020b7…`）は**系譜判定に含めない**（§reuse_manifest 2 の名指しのとおり、reviewer の誤読防止）。
- K 記号系の読み替え（plan §1-2）: K2 は QMAX=4 形状では **K2′（ゲート ON 後の FA 残存シェア）**。系譜表そのものには影響しない。

## 3. W1 鎖締めの手順（canon の「発動」は窓の仕事。以下は窓頭手順の設計）

1. **窓開放判定（D5 新版 guards）**: `systemctl is-active llama-server` を読み取り記録。**active なら起動/停止せず窓保留→オーナー待ち**。inactive（S9-01 時点の実測状態）かつ L0 基線（~62 MB・閾値 1 GiB。S9-01 実測 62.0 MB）を確認できた場合のみ窓開放。外部 GPU 消費者確認（pgrep/fuser）は歴代どおり。
2. **bin 身元照合**: p009-probe の `--version`＋libllama.so（＋common）sha を S9-04 記録値と MATCH。併せて S9-04 受理④（製品層 diff 機械確認）が PASS 済であることを証跡参照で確認。
3. **base 再現走**（文脈=short・40k。W3 で 108k を追加）: 腕仕様 §4 run 表 A0。**env8+QMAX=4・census ON・probe 系 env すべて OFF/unset・greedy seed 1234・fixture sha 記録**。requests.jsonl の `content_sha256` を抽出。
4. **突合（機械）**: §2 表の期値との**完全一致**（string equality・許容範囲宣言なし）。一致 → その文脈の QMAX4_CANON を**発動**（宣言: 「同値継承は実走で閉じた」。以降の W2/W3 分解の分母・S7 差分表はこの締まった canon に紐づく）。
5. **gate 読み**: 全 census TSV に `s808_c1_gate.sh <TSV> gate`（QMAX=4 の正本モード・Δ1）。発火 signature（q4/q2 ライド行数）の生再計数もこの窓で。
6. 108k（W3）: 手順 1〜5 を 108k fixture で再実行（ウォーム非計測→計測）。期値 `a2433232…`。

## 4. 不一致時の停止条件（D2・裁定対象外）

- **sha 不一致 = 即停止**。probe 腕も ablation 腕も走らせない。TSV・conditions・stdout を保持（上書きしない）。
- 切り分けは **base 再現 control 手順**（S8 の F-02 正典 = README §5-1 系: 同一窓内で base 腕を再走し、①day-drift（先例帯 +0.05〜0.27%）・②計器起因（probe/census env を落として再走）・③製品起因 の順で切り分ける）。**切り分け完了前に再走・再実行をしない**。
- セッション内報告→オーナー待ち。sha の「許容範囲」を事後宣言することは禁止（S8 の教訓: 宣言不要は実測命題）。
- 関連して止まるもの: guards 赤・本番稼働検出（=窓保留）・正確性崩れ（needle/code）・前提ドリフト（env・bin・fixture が §1-1/昇格記録と食い違い）。

## 5. run 表（QMAX=4・W1〜W5・受理条件③）

**全腕共通 env 全文字**（本番準拠 = PROMOTION-RECORD §3。`GGML_SYCL_DEVICE_ARCH` 指定なし=JIT・`GGML_SYCL_SPARSE_FA_DEBUG` 設定禁止・不正値 fail-CLOSED）:

```text
GGML_SYCL_SPARSE_FA=1
GGML_SYCL_SPARSE_FA_QMAX=4
GGML_SYCL_FA_DPAS_SG8=1
GGML_SYCL_SPARSE_FA_PREFILL=32
GGML_SYCL_FA_ONEDNN=0
GGML_SYCL_DPAS_GEMM=0
LLAMA_SERVER_SLOTS_DEBUG=1
LLAMA_DFLASH_DEV=0
ZES_ENABLE_SYSMAN=1
```

**計器 env（腕別に付加・既定 OFF）**: `GGML_SYCL_GRAPH_CENSUS=<per-run tsv 絶対パス>`（census ON の腕のみ）・`GGML_SYCL_FA_PROBE=1`（probe L1。base 再現走では unset）・p009-probe の K3/K5 probe env（S9-04 で確定。既定 OFF・fail-CLOSED）・`P007_ABLATE=<class>`（W4/W5 のみ・**§4 要載せ替え**）。

**全腕共通の条件タグ**（S7 と同一 argv・dev 含む）: model UD-Q4_K_M QSA＋drafter DFlash ownhead・`-ctk q8_0 -ctv q4_0 -sm tensor -ts 6,4 -b 4096 -ub 2048 -c 262144 -np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192`（-mg 0 省略=既定）・dflash n-max 3 draft-ubatch 256 SYCL0(ngld 99)・`-lv 4`（S7-02 由来の宣言済 deviation）・greedy **seed 1234**。

| 窓 | 腕 ID | 内容 | census | probe/ablate | fixture→期値 sha | 備考 |
|---|---|---|---|---|---|---|
| **W1**（S9-05） | A0-short | base 再現・verify 形状 | ON | 全 OFF | greedy-a→`ae691a6e…` | §3 手順 3・4 |
| | A0-40k | base 再現 | ON | 全 OFF | s604-40k→`d17ff43c…` | 同 |
| | P1×{short,40k}×{verify,decode} | K3/K5 判別 probe | ON | p009 probe env ON | — | 腕最終集合は S9-03 設計メモで確定。ハング可能性腕は cap 12 分/試行で最後に回す |
| | OFF probe ×2 | census unset→出力ゼロ | OFF | — | 生 files ゼロ確認 | OFF 時完全非干渉の機械検収 |
| **W2**（S9-06） | S7-02 準拠 4 腕 | short/40k × {verify_on, decode_on(nospec)} | ON | OFF | 系譜一致継続（D2 鎖） | OFF probe 同窓。base 再現 1 本を W1 対照位置に |
| **W3**（S9-07） | 108k 群 | warm（非計測）→ verify → decode ＋ **base 再現 1 本（108k 鎖締め）** | ON | OFF | s701-108k→`a2433232…` | load 時間・VRAM peak 実測（S7-03/S8 帯と突合） |
| **W4**（S9-09） | base×{short,40k} ＋ ablate 選定成分 | S9-08 の band ≥5% 候補のみ | ON | `P007_ABLATE=<class>`（S9-04 で積む） | greedy sha は base と一致期待（計器非干渉） | 候補ゼロなら窓非発火 |
| **W5**（条件） | 108k ablation | W4 の band 残留/108k で 5% 跨ぎ兆候時のみ | ON | 同 | 同 | 非発火なら不発火理由の数値を記録 |

**S7（packet-007）からの差分**（手順不変の宣言のため明示）: ①env に `QMAX=4` の 1 変数（唯一の製品系統差）②計器 bin が p009-probe（p008-fa-meas 系譜。census 23→53→64 列の上位互換で analyzer は S8-04 系）③W1 に K3/K5 probe と cap が新設④guards が D5 新版（S9-01 で inactive 実測済みのため当面「stop 手順不要・active 検出で保留」）⑤fixture・seed・argv・round 定義・算法（median primary・span head→head・デバイス別）は**そのまま**。

## 6. 窓見積り更新（内容必須④・実績帯を根拠に）

実績（生申告の帯）: S7-02=**16.5 分**（無音 302.3 s）／S7-03=**56.9 分**（span 72.7・無音 16.9 分）／S7-06=**37.6 分**／S7-07=**42.7 分**／S8-08=**33.5 分完走**（占有 70.6・fail-safe 停止 2 試行込み）／S8-09=**51.7 分**（無音 1011.1 s）。

| 窓 | plan 見積り | 本 design の更新 | 根拠 |
|---|---|---|---|
| W1 | 30–50 分・無音 ~6 分 | **維持** | base 再現 2 走（S7-02 の部分集合 ≈8 分）＋ probe 腕 4＋OFF probe 2 ≒ S7-02 実 16.5 分＋probe 追加。上限は K3 ハング cap（+24 分）が支配。40k census-ON prefill 302 s は QMAX 非依存（prefill ゲート閾値 132,096 で prefill は dense のまま＝S8-01 の発火条件表）→ 無音見込み不変 |
| W2 | 15–30 分・無音 ~6 分 | **維持**（実績は下限側を見る見込み） | S7-02 実 16.5 分。QMAX=4 で 40k verify 腕の round が短くなる（+27.27%）ため実績は下振れ方向だが、env 変更による未知の形状変化を考慮し幅は維持 |
| W3 | 45–70 分・無音 ~17 分 | **維持** | S7-03 実 56.9（4 走）に base 再現 1 本を追加した形 ≈ 4〜5 走。108k prefill wall 1009–1012 s は QMAX 非依存 → 無音 ~17 分不変。超過は正直申告（S7-03 の 16.9 分前例） |
| W4 | 25–50 分・無音 ~6 分 | **維持** | S7-06 実 37.6 分。QMAX=4 分母で ablation 腕は短縮方向。選定成分数で振れるため幅維持 |
| W5 | 35–55 分・無音 ~17 分 | **維持** | S7-07 実 42.7 分＋108k prefill 非依存 |

→ 合計見積り（固定 115–200・最大 255）は**変更しない**。削減レバー（W4 単成分化・short desk 補間）も発火させない。D5 の状態変更（本番停止中）により、窓前の stop 手順待ち時間は当面ゼロ — ただし restart が挟まった瞬間から「窓前 stop 調整」が必要になる（§7）。

## 7. canon 設計上のオーナー裁定依存点（この設計が待っているもの）

| # | 依存点 | どの要素に効くか | 非依存の確認 |
|---|---|---|---|
| 1 | **restart の要否・時期**（地図 §オーナー待ち新規。runbook=PROMOTION-RECORD §4・オーナー/root のみ） | canon の**発動**（W1 鎖締め）は GPU 窓を要し、窓はエンベロープ承認＋窓運用裁定に依存。本番が稼働中に窓を開けねばならない局面では stop 調整も同様に依存 | canon の**宣言設計**（本ファイル）は restart 不要で成立 — desk で完了済 |
| 2 | **stop の主体確認・「常時稼働」前提の扱い**（plan §1-1/D5 の更新要否） | guards の窓開放条件（§3 手順 1 の分岐）が現実の運用と一致していること。当面は「inactive+L0 基線」で窓開放できる | 停止中であること自体は §3 手順 1 の非発火側なので窓実施自体は可能 |
| 3 | **env 実値の証跡等級の引上げ**（等級 0 の解消） | canon の ENV 要素を「宣言」から「ファイル証跡」に上げられる。オーナーが runbook 手順 3（起動コマンド/env ファイルの証跡化）を実施した場合のみ | 宣言系譜（裁定③＋PROMOTION-RECORD §3）での宣言完結は S9-01 受理済み。canon 設計は等級 0 のままでも有効（射程を名指しした宣言） |
| 4 | **restart 時に §1-1 と異なる形状**（QMAX≠4・argv 変更・別 bin）で立つ場合 | canon タプルの再定義が必要＝**前提ドリフトとして停止→本 step 系の再設計**（場当たり的な期値変更は禁止） | — |
| 5 | **前提シート追随**（env8→env9） | 結果扱い（S9-12 記録事項）。canon は昇格記録 §3 を env 正本として引用する方針不変 | 実体更新はオーナー/Jolly 側 |

**正直な射程宣言（判定文随行用）**: ①canon の sha 同値は「**計器 bin による実走証跡**」で締まり、**本番 bin そのものの稼働時の greedy 実測**は W1 でも得られない（本番ログは Δ3 で構造的にゼロ・プロセス env も権限壁）。製品層の一致は tree-identity（ggml/・実測）＋S9-04 製品層 diff 確認＋S8 全窓の sha 一致の複合。②seed 1234 単一コーパスの実測であって保証でない（result-008 §7-1/2 の射程を継承）。③QMAX=4 の「4」の値の正本は PROMOTION-RECORD §3（オーナー確認済み値）で、S8 全計測腕の実走値=4 と qmax_dump で整合。
