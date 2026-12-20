# S9-01 本番観測記録 — **停止条件発火（本番 llama-server が inactive）**

- 実施: 2026-12-20 07:03–07:06 UTC（dispatch #89・Implement S9-01・読み取りのみ）
- 経路: Arc SSH（packet-009 限定承認・`opencode@192.168.0.31`・known_hosts 検証）。生証跡: `raw/readonly_evidence_full.txt`（sha256 `005e8da898db5d5a63f5f97f6cd694ffda940b2d170dd9d2336ffb411c0d391a`）
- **宣言: 本観測で本番への書き込み・start/stop/restart・設定変更・GPU を張る処理はゼロ。**
  実行コマンドは `systemctl is-active/status/show/cat`、`pgrep`/`ps`、`ss -tln`、`curl GET /health`（接続失敗）、`journalctl`（権限壁）、L0 VRAM 読み、既存ビルドツリーの `sha256sum`（読み取り）のみ。

## 0. 結論（先出し）

**S9-01 の前提「本番 llama-server は QMAX=4 で稼働中」が実測と不一致。停止条件発火 → 観測は即停止し、取れた証跡のみを本ファイルに固定した。修復・起動・停止の操作は一切行っていない。オーナー判断待ち。**

## 1. 実測状態（2026-12-20 07:05:03 UTC 時点）

| 項目 | 実測 | 前提との差分 |
|---|---|---|
| `systemctl is-active llama-server`(.service・含 計 5 回) | **inactive（rc=3）× 5 回すべて**（冒頭 3・中盤 1・末尾 1。前後一致） | 前提=active → **不一致** |
| `pgrep -a/-c llama-server` | **0 プロセス**（実測 2 回） | 前提=稼働中 → **不一致** |
| `ss -tln` | llama のリッスンなし（ssh/dns のみ） | 不一致 |
| `curl http://127.0.0.1:8080/health`・8081 | 接続拒否（curl rc=7）×2 | health 疎通=**不能**（対象なし） |
| L0 VRAM（`l0_vram.py`） | **`OK used=62025728 total=42748346368`**（62.0 MB） | 本番常駐ゼロ＝ guards 歴代の**アイドル基線と一致** |
| 機械稼働 | up since 2026-12-14 08:07:36（**再起動なし**） | 再起動による消失ではない |
| 特権 | `sudo -n` 拒否・`/home/kent` `drwxr-x--- kent kent`（P-002/#87 と同型の壁・不変） | — |

## 2. サーブの最期（読み取りで取れた範囲の事実）

`systemctl show` / `systemctl status` 実測（JST=UTC+9）:

```text
ExecMainStartTimestamp / ActiveEnterTimestamp = Sun 2026-12-20 13:43:42 JST = 04:43:42 UTC
ActiveExitTimestamp = Sun 2026-12-20 13:55:49 JST = 05:55:49 UTC   （稼働 12 min 6.870 s）
Main PID 570652 ExecStart=/home/kent/XeLlama.cpp/start-server.sh (code=killed, signal=TERM)
ExecMainCode=2 / ExecMainStatus=15（SIGTERM） / Result=success / NRestarts=0
UnitFileState=enabled / Mem peak: 19G / CPU 23.236s
```

- **シグネチャの読み（解釈・断りは明記）**: SIGTERM + `Result=success` + `Restart=always`（unit 記載）なのに自動再起動なし（NRestarts=0・以後 69 分間 inactive 継続）は、systemd の**意図的な stop（`systemctl stop` 相当）の標準的な签名**。プロセスクラッシュ（SEGV 等）や GGML_ABORT（rc=134 系）の签名ではない。
- 稼働窓 04:43:42→05:55:49 UTC は、昇格 ops（02:27–02:45 UTC）より後。**「オーナーによる QMAX=4 restart＋health スモーク（裁定③）→ その後の意図的 stop」と時間的に整合するが、stop の主体・目的は本観測では確定不能**（オーナー事項）。
- **教訓 Δ3 の強化事実**: unit に `StandardOutput=null` / `StandardError=null` — **server の stdout/stderr は journal にすら残らない設定**（実測: journalctl は opencode には「-- No entries --」。adm/systemd-journal 以外で読める経路なし）。bin 身元・env 実値をログから取る経路は**構造的に存在しない**。

## 3. 受理条件対応表（plan §S9-01）

| # | 受理条件 | 結果 |
|---|---|---|
| ① | is-active／health／VRAM の実測記録（raw 保存） | **記録済**（raw 保存・sha256 上記）。ただし記録された状態は**異常（inactive）**。is-active 5 測全部 inactive・health 2 測 connection refused・VRAM 62.0 MB |
| ② | env 証拠の所在判定 | 判定=**観測対象なし**（プロセスなし → `/proc/<pid>/environ` は原理的に不能。追加壁: `/home/kent` 750 で start-server.sh・EnvironmentFile 経路も読取不可。unit 自体に Environment/EnvironmentFile なしと実測）。→ **env 正典は PROMOTION-RECORD §3（env8 + `GGML_SYCL_SPARSE_FA_QMAX=4`）＋オーナー裁定③（restart 時 health スモーク PASS）の引用で確定**と宣言。QMAX=4 行の逐語実機確認は**今回かなわなかった** |
| ③ | 異常検出時の停止手順の非発火確認 | **発火**（前提「稼働中」の実測不一致＝停止条件「本番稼働不可」系統）。観測即停止→本記録固定→セッション内報告→オーナー待ち。rollback（QMAX=1）判断には触れていない |
| ④ | 書き込み・停止・設定変更ゼロの宣言と実測（前後 is-active 一致） | **PASS**。冒頭/末尾 for 計 5 測すべて `inactive rc=3` 同値。書き込み系コマンド実行ゼロ（§0 宣言） |

## 4. 本番 bin 身元 vs 昇格記録 §5 宣言の突合

- **宣言側（自己検証・PASS）**: 昇格ビルド（13014@`1d0d5c21d`）の実体 4 点を実パスで**ライブ再ハッシュ**（`wt-p008merge/p008prom/bin/`。生ログ raw 内）:
  llama-server `c09424aa…d29031`／libllama.so `6c78c065…86364d`／libggml-sycl.so `c004f0ec…c853f4`／libllama-common.so `5d5aa1c4…7bb72e` — **PROMOTION-RECORD §5 の 4/4 と完全一致**（`version.txt` も `build 13014, commit 1d0d5c21d` 一致）。
- **稼働側**: **照合不能（観察対象ゼロ）**。プロセスなし・`/home/kent`（デプロイツリー）読取不可・stdout=null でバージョン行取得経路なし。よって「本番で 13014 系譜が**動いていた/いる**」は**観測では裏づけできない**（動いていたこと自体は §2 の 12 分稼働＋オーナー報告と時間的に整合するレベル）。
- **QMAX=4 が稼働プロセスで有効だった/であることの証跡等級**: **等級 0（現状、直接証拠なし）**。取りうる最善は間接証拠のみ — (a) オーナー裁定③の申告（restart 時 health スモーク PASS・start-server.sh に追記）、(b) PROMOTION-RECORD §3 正典、(c) §2 の稼働時刻の整合。**server は ggml init dump を出さず（Δ3）、unit が stdout/stderr を捨てる（本観測で新規実測）ため、稼働がいかなる env 値でも同じ観測結果になる** — env 実値の自己検証はファイル側証跡（オーナー側）が必要。

## 5. 異常の有無と所在（まとめ）

- **異常 1 件**: 本番 llama-server=inactive（前提と矛盾）。所在=`systemctl status/show`（raw 25–43 行）。签名は意図的 stop。機械は稼働・VRAM アイドル基線。
- 観測の継続可否: S9-01 の目的（QMAX=4 本番の稼働実測）は**現状態で継続しても果たせない**（対象が動いていない）。completion 1 本も対象なし（curl 拒否のみ記録）。
- オーナー候補アクション（判断はオーナーのみ・本 step では実行しない）: ①stop の主体・目的の確認 ②`systemctl restart llama-server`（runbook=PROMOTION-RECORD §4）による再開＋その後の観測再走 ③窓調整との統合。

## 6. raw ファイル注記

- `readonly_evidence_full.txt` = 3 回の読み取り専用 SSH セッションの全 stdout（tee）。先頭の `permission wall recheck` セクションは 1 回目がローカル側の `head` による SIGPIPE で途中終了したため、同一内容の再走が末尾に完全形で入っている（二重ヘッダはそのため）。
- 行数生再計数: is-active 出力 `inactive` **5** 行（=実施 5 回）／`rc=3` **5** 行／セクションヘッダ **19** 個。
