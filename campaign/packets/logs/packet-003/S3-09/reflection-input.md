# S3-09 前提シート反映入力 — JIT 確定（packet-003 作業1 の残務）

- 作成: 2026-12-16 / Implement（S3-09・GPU なし・読み取りのみ）
- 性格: **このファイルが成果物そのもの**。前提シート `campaign/premise-sheet.md`
  への書き込みも、版の発番もしていない（D7・Required。書き込みと発番は owner+Jolly の役目）。
- 受理条件の正本: `.workflow_doc/10_plan.md` v2 §Task Breakdown S3-09 行 ＋ D7・D6。
- 事実の出典: `campaign/packets/packet-003-determinism-and-promotion-gate.md` **作業1 の現文
  （オーナー編集済み・18–21 行目）** を正本とする（verbatim を下に引用）。
  ※ 背景節 14 行目「本番 AOT/JIT（S-01）は未確定のまま記録」は作業1 の編集に未追随で
  packet 内部で矛盾しているが、packet の編集権はオーナーなので本作業は触らない
  （地図 §オーナー待ち の別項目。plan v2 Planning Notes と同一判断）。

## 事実の出典（packet-003 作業1 現文のverbatim）

> 1. **S-01 回収済み**: owner 確認 2026-12-16、本番に
>    `GGML_SYCL_DEVICE_ARCH` の指定なし = **JIT 確定**。
>    前提シートへその旨を反映すること。実測窓は開けたまま
>    （本番停止中）でよい。owner 判断済み。

## ① 反映文（1 行・plan D7 の指定文をそのまま使用）

```
本番 llama-server に `GGML_SYCL_DEVICE_ARCH` の指定なし = JIT 確定（owner 確認 2026-12-16・出典 packet-003 作業1）
```

## ② 反映先

- ファイル: `campaign/premise-sheet.md`
- 節: **§現在の本番前提** → 本番構成（b12887 系 main）→ **env 項**
  （現 HEAD で 33–37 行目。env 7 変数の列挙の末尾が
  「いずれも 2026-12-15 に本番 environ で確認済み」）
- 追加位置の推奨: その env 項の末尾（「確認済み」文に続けて）に ① の 1 行を追記する。
  体裁（同一項への追記か独立行か）は owner+Jolly の決定。参考形の一例:

  ```
    - env: `GGML_SYCL_SPARSE_FA=1`、`GGML_SYCL_FA_DPAS_SG8=1`、
      `GGML_SYCL_SPARSE_FA_PREFILL=32`、`GGML_SYCL_FA_ONEDNN=0`（MKL FA 経路）、
      `GGML_SYCL_DPAS_GEMM=0`（既定は1なので明示が必須）、
      `LLAMA_SERVER_SLOTS_DEBUG=1`、`LLAMA_DFLASH_DEV=0`。
      いずれも 2026-12-15 に本番 environ で確認済み。
      本番 llama-server に `GGML_SYCL_DEVICE_ARCH` の指定なし = JIT 確定
      （owner 確認 2026-12-16・出典 packet-003 作業1）
  ```

- 対象箇所の現状確認値（作業前実測・非接触の証跡）:
  `campaign/premise-sheet.md` sha256
  `3f2ccebbe025a3a8da9e4667c0239a3dae5c64d688beb7ca2688bdad91bfa5df`
  （コミット前後で同一。下記 §検証 参照）

## ③ 版扱いの質問文（owner+Jolly 向け・束ね版。Row はそのまま §オーナー待ち 1 へ）

> **質問**: 前提シート env 項に関する未反映の編集 2 件を、**v1 への記録補完で足りるか、
> それとも v2 を発番するか**（束ねて 1 判断）。
>
> - (a) `714a139ec`（2026-12-15）: 本番 env 表記の補完（`GGML_SYCL_DPAS_GEMM=0` ら 4 変数）。
>       シート編集済み・版は v1 のまま。**前世代からオーナー判断保留中の観察項目**
>       （前地図 §オーナー待ち / 前 10_plan §オーナー待ち 4）。
> - (b) 本 S3-09 の JIT 確定反映（① の 1 行。owner 確認 2026-12-16・packet-003 作業1）。
>
> 判断に効く事実（判断そのものは owner+Jolly）:
> - §版規則は「前提が変わったら版を上げ、変更点を 1 行で記録する」。(a)(b) はいずれも
>   **既存の本番事実の表記補完・確認の記録**であり、運転されている前提そのものは変わっていない
>   と読めば記録補完、(b) の JIT 確定を「AOT/JIT 未確定 → 確定」という前提状態の変化と
>   読めば v2 発番、の分岐になる。
> - §硬いゲート 1「前提シートの版が合っている」に対し、packet-003 は冒頭で「前提シート v1」とし、
>   plan D7/§オーナー待ち 1 の設計で**実測系列（S3-04〜S3-08）はシート v1 のまま進行中**
>   （goal を止めない）。v2 を発番する場合は、v1 参照で走っている／走る run の版参照の
>   扱い（さかのぼりの言い換え要否）も同時に決まる形でよい。
> - 束ね先の地図項目: 現 §オーナー待ち 1「P-003 / 前提シートへの JIT 確定の反映と版扱い」
>   （前世代観察項目「`714a139ec` の env 表記補完時の版扱い」と同一問題として同項目に統合済みのため、
>   この質問文で 2 件 1 判断が可能）。
> - 付随（同判断で可なら可・独立でも可）: packet-003 背景節 14 行目の追随編集（§オーナー待ち 2）は
>   シート反映と同日・同判断でやると packet 内の矛盾が同時に解消される。

## §オーナー待ち 1 への差し替え依頼文（Row が地図を書くための 1 行・判断ではない）

「S3-09 入力入手済（`logs/packet-003/S3-09/reflection-input.md`）。反映先=前提シート §現在の本番前提 env 項。
判断待ち物は上の ③ 質問文（(a) 714a139ec + (b) JIT 確定 の束ね）に確定。」

## result-003 への受け渡し（S3-08 が受ける注記）

- S3-08 行の受理条件どおり、result-003 の判定文には
  「JIT 確定（owner 確認 2026-12-16）」を明記する。**出典は本ファイルの ①/② と packet-003 作業1 現文**。
  シートの反映・版発行の可否にかかわらず、判定文の JIT 明記は確定事項としてよい
  （シートは判定の前提条件ではなく、反映は owner+Jolly の並行作業）。

## 検証（前提シート非書・版非発番の実測）

```
$ sha256sum campaign/premise-sheet.md          # 着手前 = 3f2cebba…fa5df（上記）
$ git diff --quiet HEAD -- campaign/premise-sheet.md && echo clean   # clean
$ grep -n "版:" campaign/premise-sheet.md
3:- 版: v1 / 2026-12-15
164:前提シート版: v1
```

（コミット後は `git show --stat HEAD` が `S3-09/` 専用であることと、
`git diff <parent> HEAD -- campaign/premise-sheet.md` が空であることで追証。
実装報告 `.workflow_doc/30_implement/TASK-S3-09.md` に記録。）

## 制約順守

- 前提シート・地図・state・10_plan・packet への**書き込みなし**（読み取りのみ）。
- 版発行なし。GPU 不使用。本番 service 非触。前世代・当世代の既存証跡非変更
  （新証跡のみ本 `S3-09/`）。
- commit は `campaign-2026-12` へ直接（D6）。push は環境に認証なし（前世代からの既知事実）。
