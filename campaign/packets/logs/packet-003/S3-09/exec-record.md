# S3-09 実行記録 — オーナー裁定 2 項目の実行（前提シート v1 記録補完・packet-003 commit）

- 実行: 2026-12-16 / Implement（当タスク・GPU なし・ローカル git のみ）
- 受理条件の正本: 2026-12-16 オーナー裁定（セッション内）原文 2 項目。
  - 裁定 1: 「Premise-sheet reflection of the 4 lines is approved as a v1
    record completion, no v2 issuance — these are missing facts and a note,
    not a premise change; date the completion.」
  - 裁定 2: 「Commit packet-003 to campaign-2026-12, same handling as
    packets 001/002.」
- 入力（正典）: 本目录 `reflection-input.md` v2（commit `a37ce0f1e`）。
- 成果 commit（`campaign-2026-12` 直接・D6・追記のみ・amend/force なし）:
  - `43de55aacb45dc0067857afb8f245b926cee04b4` — 前提シート v1 記録補完
  - `43de743625206ecbdb4ecf587b27bd319ef40ea0` — packet-003 commit
  - （when: 前者が 2 つ目。着手 ref = `0bc1b6cd7`）

## やったこと

### (2) packet-003 commit（先）

- `campaign/packets/packet-003-determinism-and-promotion-gate.md`
  （オーナー編集済み 56 行版）を**改変そのまま** commit。
- 先行実測に合わせた同一取り扱い: packet-001 は `6351069b7`、
  packet-002 は `ccbb308f8` で `campaign/packets/` 直下に通常追跡
  （`git ls-files` で確認。特殊なコミット形式・フックなし）。
  ここも `campaign:` 前題の英 1 行メッセージで同じ形式。
- sha256 不変の証跡（3 一致）:

```
$ sha256sum campaign/packets/packet-003-determinism-and-promotion-gate.md   # commit 前ディスク
594ddfdd8bbdfd574bb9b4a23b5efa5407fbf53e6b17094e72cdf8996b2f66f9
$ sha256sum ...                                                              # commit 後ディスク
594ddfdd8bbdfd574bb9b4a23b5efa5407fbf53e6b17094e72cdf8996b2f66f9
$ git show 4cde55aac:campaign/packets/packet-003-determinism-and-promotion-gate.md | sha256sum   # HEAD blob
594ddfdd8bbdfd574bb9b4a23b5efa5407fbf53e6b17094e72cdf8996b2f66f9
```

### (1) 前提シート反映 4 行（v1 記録補完・版発行なし・完了日付付き）

編集は下表 4 行分の反映と完了記録行のみ。diff は +11/−1（想定 4 hunk）。

| # | 反映 | 反映先 |
|---|---|---|
| ①(a) | JIT 確定 1 行（plan D7 指定文 verbatim） | §現在の本番前提 → env 項末尾 |
| ②(b1) | `ZES_ENABLE_SYSMAN=1`（確認日 2026-12-16 を分離） | env 項（下記体裁） |
| ③(b2) | ctx 262144=`-c` 指定なし・モデル既定（**注記のみ・値不変**） | 旧 29 行 ctx の直後 |
| ④(b3) | `-mg 0` フラグ列に新設（`-np 1` 項と同形式） | Drafter 項と env 項の間 |

- **b1 の日付分離の実装形**: env 項の締め「いずれも 2026-12-15 に本番
  environ で確認済み」に `。` を打って文を閉じ（= reflection-input 体裁注意の
  「確認済み文を 2 文にする」）、続行で「本番 llama-server の env に
  `ZES_ENABLE_SYSMAN=1` を含む（owner 確認 2026-12-16・出典 packet-003 作業1）」を
  同日分として日付明示の追加文にした。既存 7 変数の 12-15 確認日と混ざらない。
- **完了日付の記録位置**: シート §版規則（3–6 行「前提が変わったら版を上げ、
  変更点を1行で記録する」）の直属サブ 1 レコードとして
  「2026-12-16 オーナー裁定による v1 記録補完（版上げなし）: §現在の本番前提へ
  4 行反映（…出典 packet-003 作業1・reflection-input v2）」を追加。
  版宣言 `版: v1 / 2026-12-15`（3 行目）と packet 雛形 `前提シート版: v1` は**非触**。
- 版: **v1 のまま**（裁定 1 の no v2 issuance どおり。v2 発番なし）。
- シート sha256: 着手前 `3f2ccebbe025a3a8da9e4667c0239a3dae5c64d688beb7ca2688bdad91bfa5df`
  → 反映後 `e0a19a3f433190e1efd02262ec2fbdc6580b5a119944bb08a06917e6dceb7e2d`
  （着手前は S3-09 v2 が記録した値と一致）。
- 既存文への唯一の byte 変更は env 締めへの `。` 追記（b1 日付分離に必要な
  文区切り。reflection-input 体裁注意が要求する形式の実装の一部）。

## 制約順守の実測

- **S3-04 非接触**: 2 commit の union diff は `A packet-003.md` と
  `M premise-sheet.md` の 2 ファイルのみ（`git diff --name-status 0bc1b6cd7..HEAD`）。
  `git log 0bc1b6cd7..HEAD -- .../S3-04/` は 0 件。Arc 機 `.packet002/`
  （`p003-run/` 含む）へは ssh を含む一切のコマンドを実行していない
  （当セッションの全 shell はローカル git/ファイル操作のみ）。
- **commit 直前の ref 再確認**: 1 つ目直前 `HEAD=0bc1b6cd7`、
  2 つ目直前 `HEAD=43de74362`（ともにブランチ `campaign-2026-12`）。
  通常 commit のみ。amend・force なし。push は環境に認証なし（既知事実）で未実行。
- 地図・state・10_plan への書き込みなし（オーナー裁定 2026-12-16
  「destinations do not write the map or project state」）。
  前提シートへの書き込みは本タスク限定のオーナー裁定（裁定 1）の範囲のみ。
- 作業ツリーは最終的に clean。

## 逸脱・申し送り

- **本 `exec-record.md` は未 commit**。タスク指定「commit は 2 分割」の
  文字通り順守のため 3 つ目を自作せず。追踪可否は Row/次取り扱いの判断。
- 想定外の矛盾はなし（packet-001/002 は追跡済み・先行形式を確認できた）。
