# PREMISE-CORRECTION — 本番バイナリ身元の訂正（13014 → 13015）

作成: 2026-12-20 / TASK-S9-04 Implement。**新設ファイル**（append-only 律: 既存の
`lineage_canon.md` / `PROMOTION-RECORD.md` / TASK 報告には追記しない。本ファイルが
 packet-009 の全後続セッションに対する前提訂正の正本となり、上記文書の「本番 bin 身元」
 参照は本ファイルの宣言に読み替えられる）。帰属形式は packet-009 S9-02 バンドル準拠。

## (a) オーナー裁定（2026-12-20、セッション内通達・逐語趣旨）

- 本番バイナリの身元は確定として **build 13015・commit `2badfc287`**
  （campaign tip＝packet-008 merge 込み）。system_fingerprint
  `b13015-2badfc287`。`libggml-sycl.so` sha256
  `c4319491505889aa2b3e647d1c784ae621d051a276f920db79d0aaa17fbaf6ed`。
- `start-server.sh` に `GGML_SYCL_SPARSE_FA_QMAX=4` 入り。health スモーク PASS。
- 昇格記録の 13014@`1d0d5c21d`（`c004f0ec…`）は**merge コミットのビルド**であり、
  本番は tip でビルドされた。**差分は期待どおりで drift ではない**。
- 以前の `b12934-9c6d528dd` スモークは swap 前のもの。
- packet-009 は続行する。この件による premise drift 停止は不要（オーナー明示）。

## (b) 本番身元 新旧対照

| 項目 | 昇格記録（旧・packet-008 PROMOTION-RECORD） | 本番確定（オーナー裁定 2026-12-20） |
|---|---|---|
| build / commit | 13014 @ `1d0d5c21d` | **13015 @ `2badfc287`** |
| system_fingerprint | `b13014-1d0d5c21d` | **`b13015-2badfc287`** |
| libggml-sycl.so sha256 | `c004f0ec…`（4 点 sha の 1 点、正本は `campaign/packets/logs/packet-008/PROMOTION-RECORD.md`） | **`c4319491505889aa2b3e647d1c784ae621d051a276f920db79d0aaa17fbaf6ed`** |
| 取得元コミット | merge コミット | campaign tip（merge 込み） |
| 差分の解釈 | — | **期待差分**（ビルド対象コミットが異なる）。drift ではない |

差分が期待どおりである理由: 13014 は merge コミット時点のビルドで、本番はその後
（merge を含む）tip `2badfc287` でビルドされた。よって 4 点 sha・build 番号が異なる
ことは系譜上の矛盾を構成しない。

## (c) 系譜参照の読み替え宣言

`S9-02/analysis/lineage_canon.md`、`packet-008/PROMOTION-RECORD.md`、TASK-S9-01 が
参照する「本番 bin 身元」は、今後すべて **13015@`2badfc287`** を指すものと読み替える。

- W1 鎖締めの bin MATCH 対象も **13015@`2badfc287`**。照合重点是
  `libggml-sycl.so` = `c4319491…` ＋ system_fingerprint `b13015-2badfc287`。
- ただし **D1 系譜関係は不変**: 計器ブランチ `p009-probe` は
  `p008-fa-meas`@`d29ab46d5`（13014 昇格系譜の計器）から切断され、campaign tip への
  rebase は行わない（本番身元の更新は計器系譜の変更を意味しない）。
- 計器側バイナリの身元申告は従来どおり**自前 sha**（`--version` + 各 .so の sha256）で
  行う。13014/`c004f0ec…` を本番身元として照合に使う箇所は S9-04 実装内に存在しない
  （S9-04 は本番 bin と直接接触しない。読み替えは文書参照のみ）。

## (d) 05:55 UTC stop の位置づけ（オーナー確認）

S9-01 が検知した llama-server stop（05:55 UTC）は **swap 運用の一部**であったと
オーナーが確認。これにより「stop 主体・restart 裁定」に関するオーナー待ち項目は
クローズの根拠が揃った（S9-01 の観測記録自体は事実どおり保持、解釈のみ更新）。

## 証跡等級の注記（env 実値）

`start-server.sh` の `GGML_SYCL_SPARSE_FA_QMAX=4` はオーナー側ファイルで確認済み。
ただしこの確認は**オーナー申告による**等級であり（観測経路が変わったわけではない:
S9-01 の read-only 観測で直接取得した実測値に置き換わったのではない）、env9 canon の
等級表はこの旨を維持する。
