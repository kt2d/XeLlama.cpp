# packet-009 S9-04 — p009-probe 計器実装バンドル

作成: 2026-12-20 / TASK-S9-04 Implement。
**MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY**（削除はオーナーのみ）。

## 内容

| パス | 内容 |
|---|---|
| `src/p009_probe.hpp` | 計器本体（header-only）。Arc 側では `ggml/src/ggml-sycl/` に install |
| `src/p009_probe_README.md` | 計器 README（env・join key・skip gate 仕様。Arc では `p009_probe/README.md`） |
| `src/test_p009.cpp` | host unit 9 シナリオ（off/buckets/sub/skip1/skip2 + 不正 env 4） |
| `src/s904_smoke.cpp` | device micro-smoke（モデル無し 3 グラフ。TOP_K で B1 arming → 2 回目 graphA の skip を実 SYCL path で検証） |
| `scripts/apply_p009.py` | ggml-sycl.cpp への 5-hunk anchored patcher（anchor 不一致・二重適用は fail-closed） |
| `scripts/build_test_p009.sh` | unit スイートランナー（Arc では `p009_probe/build_test.sh`） |
| `scripts/s904_phaseA_arc.sh` | worktree reset → install → patch → 純加算検査 → cmake build → JIT before/after → bin 身元 |
| `scripts/s904_phaseB_arc.sh` | unit + smoke 5 腕 + fail-CLOSED 5 腕（rc=134）+ census 列不変検査 |
| `analysis/survival_analysis.md` | 受理条件③ get_sub_batch 生存解析 + p007-ablate W4 死の機構写像 |
| `analysis/shape_table.md` | 受理条件⑤ K3-A microbench 本番形状表（strict 3-op）+ JIT 期待値 |
| `arc_evidence/` | 実行走証拠（下記） |

## 結果サマリ（すべて下記 evidence に生ログあり）

- 純加算: `ggml-sycl.cpp` **+22 / -0**（apply_p009.py + git numstat で機械確認）。
  census TSV ヘッダは **packet-007 提出物とバイト単位一致**（`census-header-p009-off.txt`
  vs `campaign/.../packet-007/S7-02/arc_evidence/census/short_verify_on.tsv` 先頭行、567 B 同一）。
- ビルド: build 12990 @ `d29ab46d5`（IntelLLVM 2026.2.0）、rc=0 wall 240 s。
- JIT: NEO cache **398 files / 731,680 kB = ビルド前後同一**。smoke 5 腕の前後も同一
  （TOP_K は既存キャッシュヒットとのshape_table予測どおり、実行時 JIT 増 0）。
- unit: 9 シナリオ PASS（`FAILED=0`、`evid-B/unit.txt`）。
- smoke: off（sub 不作成・census 3 行）/ sub（CHK 自己照合 3 行全一致・skip 0）/
  skip1（skip 行 1・**seq 2 > top_k 行 seq 1** = B1 ゲート実 SYCL path で実証）/
  skip2（skip 行 3 = P1+P2+P3）/ census 53 列不変。
- fail-CLOSED: unit 4 + smoke 5 腕すべて **rc=134・ファイル不作成・CONFIG ERROR banner**。
- Arc ブランチ: `p009-probe` = `d29ab46d5` + commi **`2449a2a23`**（local のみ・push 禁止）。

## arc_evidence/ 行数台帳（raw 再数え）

| 行数 | ファイル |
|---|---|
| 44 | `phaseA-out.txt` |
| 68 | `phaseB-out.txt` |
| 168 | `evid-B/unit.txt` |
| 65 | `evid-B/arms.txt` |
| 282223 | `evid-A/build.txt.gz`（gzip 前 raw。警告のみ・error 0） |
| 85 | `evid-A/configure.txt` |
| 4（ヘッダ+3 行） | `evid-B/{off,sub,skip1,skip2}-census.tsv` |
| 19 / 20 / 22 | `evid-B/{sub,skip1,skip2}-sub.tsv`（# 7 行 + 計器行） |
| 1 | `census-header-p009-off.txt` |

注（S9-04C・C3）: `evid-B/arms.txt` は tee 追記もので、**前半に fork API 適修前（D-4 系
GGML_ASSERT 失敗・rc=134）の開発反復 3 ブロックを含む**。正準の合否記録は `phaseB-out.txt`
＋ per-arm 実物（`skip1-census.tsv` / `skip1-sub.tsv` / `sub-chk.txt` / `bad*.err`）である。

## 再走手順（Arc）

```
bash /mnt/nvme/XeLlama.cpp/.packet002/xfer-s904/scripts/s904_phaseA_arc.sh   # reset 含む・冪等
bash /mnt/nvme/XeLlama.cpp/.packet002/xfer-s904/scripts/s904_phaseB_arc.sh
```

## 前提訂正の帰属

本番バイナリ身元は 2026-12-20 オーナー裁定により **13015@`2badfc287`**
（`../PREMISE-CORRECTION.md` が正本）。本バンドルの計器身元申告は自前 sha
（phaseA-out.txt の `--version` + sha256 5 点）で、13014 を本番身元として照合に
使う箇所は無い。計器系譜（`p008-fa-meas`@`d29ab46d5` 切断・tip rebase 禁止）は不変。
