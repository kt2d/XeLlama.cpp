# S-02 ビルド証跡: 作業ブランチ + cherry-pick + 両腕フルビルド（GPU 不使用）

- 実施: 2026-12-15 / S-02（`10_plan.md` §Task Breakdown）/ packet-002 作業1
- 実行: Implement Agent（Implement2 dispatch）
- ワークスペース: `/workspaces/XeLlama.cpp`（統合ブランチ `campaign-2026-12`）
- ビルドホスト: Arc 機 `opencode@192.168.0.31`（ryzen-5600）/ `/mnt/nvme/XeLlama.cpp/.packet002/`（自前 clone。`.packet001/` は触っていない）

## 0. ビルドモードの前提（重要・JIT 假定の明示）

**S-01（本番 AOT/JIT 確認）は 2 連続起動で応答なし（`ECONNREFUSED`・成果物なし）で
ブロック中。** 地図（`90_next_actions.md` S-02 行）と `10_plan.md` D3 の許可どおり、
**JIT 既定**（`GGML_SYCL_DEVICE_ARCH` 未指定、packet-001 §6 再現コマンド）で着手した。
以下の全ビルドは JIT である（実測ログに `unset GGML_SYCL_DEVICE_ARCH => JIT default: [<unset>]`
と configure 出力 `GGML_SYCL_TARGET=INTEL`（spir64_gen の AOT 指定なし）を記録済み）。
**S-01 が本番 AOT を示した場合、D3/R3 に従い両腕を同一 arch 指定で再 configure してから
実測すること。** 腕間比較（本ステップの 2 腕）は同一ビルドモードなので有効。

## 1. ワークスペース側: 作業ブランチと cherry-pick

```
$ git branch top-k-mask 714a139ec            # campaign-2026-12 tip
$ git worktree add .scratch/p002-topk top-k-mask
$ git cherry-pick -x fd214da4e               # sycl : Implement top_k mask (#33697)
  CONFLICT (content): Merge conflict in ggml/src/ggml-sycl/ggml-sycl.cpp
  （競合は result-001 §2 #33697 表どおり ggml-sycl.cpp 3 hunk のみ）
```

結果コミット: `9b26302a8570023403c1d3b02c1ae82ff4026c6f`（`(cherry picked from commit
fd214da4eeec199b9455377676d2c378d71235d9)` トレーラ入り）

### 差分ファイル一覧（`git diff --name-status 714a139ec..top-k-mask`）

```
M	ggml/src/ggml-sycl/ggml-sycl.cpp
A	ggml/src/ggml-sycl/top-k-mask.cpp
A	ggml/src/ggml-sycl/top-k-mask.hpp
```

受理条件の限定（新設 `top-k-mask.{cpp,hpp}` + `ggml-sycl.cpp` 3 hunk）と一致。

### ggml-sycl.cpp の解決済み差分全文（`git diff 714a139ec..top-k-mask -- ggml/src/ggml-sycl/ggml-sycl.cpp`）

```diff
@@ -86,6 +86,7 @@
 #include "ggml-sycl/cumsum.hpp"
 #include "ggml-sycl/diag.hpp"
 #include "ggml-sycl/gated_delta_net.hpp"
+#include "ggml-sycl/top-k-mask.hpp"
 
@@ -6436,6 +6437,9 @@ static bool ggml_sycl_compute_forward(...)
         case GGML_OP_TOP_K:
             ggml_sycl_op_top_k(ctx, dst);
             break;
+        case GGML_OP_TOP_K_MASK:
+            ggml_sycl_op_top_k_mask(ctx, dst);
+            break;
         case GGML_OP_GATED_DELTA_NET:
             ggml_sycl_gated_delta_net(ctx, dst);
             break;
@@ -7735,6 +7739,8 @@ static bool do_ggml_backend_sycl_device_supports_op(...)
                 ggml_is_contiguous(src0) &&
                 k > 0 && k <= src0->ne[0];
         }
+        case GGML_OP_TOP_K_MASK:
+            return op->type == GGML_TYPE_F16 || op->type == GGML_TYPE_F32;
         case GGML_OP_ACC:
             return true;
```

### hunk ごとの競合解決（削除側優先・result-001 §2 #33697 表 / 10_plan.md D2 どおり）

| hunk | upstream の追加位置 | ours 側（削除済み） | 解決 |
|---|---|---|---|
| include（旧 94 行付近） | `pool.hpp`→`xmx-compat.hpp`→`cross_entropy_loss.hpp` のうしろ | 3 つの include とも削除済み（`xmx-compat.hpp` は #32728 未取り込みのため実ファイルすら無い） | 追加行 `top-k-mask.hpp` だけ生存 include（`gated_delta_net.hpp`）の隣へ移設。**pool.hpp / xmx-compat.hpp / cross_entropy_loss.hpp は復活させない**（packet-002 範囲・制約） |
| compute_forward（case 追加） | `TOP_K` のうしろ・`TIMESTEP_EMBEDDING` の前 | `TIMESTEP_EMBEDDING` case 削除済み（以下 hunk 内で theirs 側が文脈として再追加しようとした） | `TOP_K_MASK` case 3 行だけ残し、生存 `TOP_K` の直後（=upstream と同じ相対位置、`GATED_DELTA_NET` の前）へ。`TIMESTEP_EMBEDDING`/`RWKV_WKV6`/`RWKV_WKV7`/`GATED_LINEAR_ATTN` の case は**復活しない** |
| supports_op | `TOP_K` のうしろ・`POOL_2D`/`POOL_1D` の前 | `POOL_2D`/`POOL_1D` case 削除済み | `TOP_K_MASK` の return 2 行だけ残し、生存 `TOP_K` ブロック直後（`ACC` の前）へ。`POOL_2D`/`POOL_1D` ラベルは**復活しない** |

### 復活なしの機械検査

```
$ git diff 714a139ec..top-k-mask | grep -E '^\+.*(TIMESTEP_EMBEDDING|RWKV_WKV|GATED_LINEAR_ATTN|POOL_2D|POOL_1D|CROSS_ENTROPY|pool\.hpp|cross_entropy_loss\.hpp|xmx-compat)'
（該当なし / grep exit 1）
$ grep -n '#include' ggml/src/ggml-sycl/top-k-mask.hpp ggml/src/ggml-sycl/top-k-mask.cpp
top-k-mask.hpp:3:#include "common.hpp"        # top-k-mask.cpp: top-k-mask.hpp, <algorithm>, <cmath>, <cstdint>
```

新設ファイルが引く `common.hpp` は既存（自ツリー生存）。CMake は `ggml/src/ggml-sycl/CMakeLists.txt:27` の
`file(GLOB "*.cpp")` で拾うためビルド設定の変更は不要（#33697 本家が 3 ファイルのみ変更なのと一致）。

### push 状況（受理条件「push 済み」の達成本態と注記）

- **GitHub origin への push はこの実行環境から不可（認証情報なし）。** 実測:
  remote `origin` は `git@github-kt2d:kt2d/XeLlama.cpp`（このホストに `github-kt2d` の
  SSH 設定・鍵なし: `ssh: Could not resolve hostname github-kt2d`、`~/.ssh` に鍵なし、
  `ssh-add -l` は identities なし）。HTTPS は `https://github.com/kt2d/XeLlama.cpp` の
  匿名読み取りのみ成功（`ls-remote` OK）、push は `could not read Username`（VSCode
  credential helper も空）。**この環境には歴史的に GitHub への書き出し権がなく、
  origin の `campaign-2026-12` 自体が 3 コミット未 push（`8099914ec` で停止）である**
  （= GitHub への push は元来 owner 側の手順。10_plan.md §owner 待ち 3 の系）。
- 実施した publish:
  1. ワークスペースの正典リポジトリにブランチ `top-k-mask` としてコミット済み（`9b26302a8`）。
  2. ビルドホスト Arc の自前 clone へ **git bundle（`8099914ec..top-k-mask`・17,829 B）を
     scp → `git fetch` で同一 sha のブランチ ref として公開済み**（下記 §2、S-03/S-05 が
     Arc からも取得可能）。
- **owner 向け follow-up（推奨手順）**: 鍵のある自マシンのワークスペースで
  `git push origin top-k-mask`。**注意: 前提に `campaign-2026-12` の未 push 3 コミット
  （`3c14c4586`/`05b11ff5b`/`714a139ec`）が乗るため、同時に `git push origin campaign-2026-12`
  するのが自然**。

## 2. Arc 機側: 両腕フルビルド（GPU 不使用・ビルドのみ）

### 環境とセットアップ（再現コマンド）

```sh
# oneAPI（setvars.sh は sh source で PATH に入らない対策で直接 PATH 指定）
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
export ONEAPI_ROOT=/opt/intel/oneapi
# cmake 4.3.4 / Intel(R) oneAPI DPC++/C++ Compiler 2026.2.0 (2026.2.0.20261001)

# 共有ツリーでは git を動かさない（読み取りのみ）。自前 clone（ packet-001 方式 ）
mkdir -p /mnt/nvme/XeLlama.cpp/.packet002 && cd /mnt/nvme/XeLlama.cpp/.packet002
git clone --no-tags -b campaign-2026-12 /mnt/nvme/XeLlama.cpp repo   # hardlink  clone
git fetch ../p002-topk.bundle top-k-mask:top-k-mask                   # workspace から同梱 bundle
```

- clone 実測: **1 秒**（`2026-12-15T09:24:06Z` → `09:24:07Z`、hardlink。見積 2 分）
- 共有ツリーの branch ref は読み取りのみ（`cat .git/refs/heads/campaign-2026-12` = `8099914ec…`）。
  **共有ツリー内で git の書き込み動作は一切なし**。`.packet001/` は ls で存在確認しただけで非変更。
- 注: 共有ツリーの `campaign-2026-12` は `8099914ec` で、baseline（`714a139ec`）と after
  （`9b26302a8`）は上記 bundle 経由で導入（`git checkout --detach 714a139ec` / `git checkout top-k-mask`）。

### 両腕共通のビルド設定（D3: 両腕同一。JIT）

```sh
cmake -S . -B <bbase|bafter> -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON \
      -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx \
      -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF \
      -DLLAMA_BUILD_SERVER=ON
cmake --build <bbase|bafter> -j 8
```

- **`GGML_SYCL_DEVICE_ARCH` は未指定**（JIT 既定。§0 参照）。
- result-001 §6 再現コマンドからの**唯一の逸脱は `-DLLAMA_BUILD_SERVER=ON`**。
  理由: 受理条件が「フルビルド」であり、S-05 の GPU 実測は llama-server バイナリを
  両腕から使うため（停止窓内で再 configure するとビルドモード漂移のリスクが増える）。
  D3 の拘束（両腕同一・JIT）は維持。UI は oneAPI と無関係なネットワーク取得を伴うため
  §6 と同じく OFF。テスト・例も §6 と同じく OFF。
- GLOB 注意: `file(GLOB "*.cpp")` のためブランチ切替後に同一ビルドディレクトリを
  configure し直すと同ブランチの評価になる。**bbase=baseline 専用・bafter=after 専用**で
  configure 済み（S-05 では各ビルドディレクトリをそのまま使うこと）。

### 実行ログ（summary.txt 全文・verbatim）

**orchestrated by** `/mnt/nvme/XeLlama.cpp/.packet002/build_arms.sh`（当ステップ作成）。
 生ログ: 同ディレクトリの `bbase-configure.log` / `bbase-build.log` / `bafter-configure.log` /
 `bafter-build.log`。

```
[2026-12-15T09:31:02Z] === toolchain ===
cmake version 4.3.4
Intel(R) oneAPI DPC++/C++ Compiler 2026.2.0 (2026.2.0.20261001)
Target: x86_64-unknown-linux-gnu
InstalledDir: /opt/intel/oneapi/compiler/2026.2/bin/compiler
[2026-12-15T09:31:02Z] unset GGML_SYCL_DEVICE_ARCH => JIT default: [<unset>]
[2026-12-15T09:31:02Z] === ARM bbase checkout 714a139ec ===
[2026-12-15T09:31:02Z] HEAD now: 714a139ec363a973e94d046f6b64b9fb7a84d1b1
[2026-12-15T09:31:02Z] configure: cmake -S . -B bbase -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON
[2026-12-15T09:31:05Z] configure exit=0 in 3s (log: bbase-configure.log)
[2026-12-15T09:35:04Z] build exit=0 in 239s (~3min) (log: bbase-build.log)
[2026-12-15T09:35:04Z] build errors: 0 | warnings total: 15828 | top-k-mask.* warnings: 0
[2026-12-15T09:35:04Z] last build lines:
[100%] Built target llama-cli
[100%] Linking CXX executable ../bin/llama
[100%] Built target llama-app
[2026-12-15T09:35:04Z] sycl lib: bbase/bin/libggml-sycl.so (0)
[2026-12-15T09:35:04Z] nm top_k_mask in bbase/bin/libggml-sycl.so:
nm-grep-exit=1
[2026-12-15T09:35:04Z] llama-server binary: bbase/bin/llama-server
[2026-12-15T09:35:05Z] build dir size: 251M
[2026-12-15T09:35:05Z] === ARM bafter checkout top-k-mask ===
[2026-12-15T09:35:05Z] HEAD now: 9b26302a8570023403c1d3b02c1ae82ff4026c6f
[2026-12-15T09:35:05Z] configure: cmake -S . -B bafter -DCMAKE_BUILD_TYPE=Release -DGGML_SYCL=ON -DCMAKE_C_COMPILER=icx -DCMAKE_CXX_COMPILER=icpx -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON
[2026-12-15T09:35:08Z] configure exit=0 in 3s (log: bafter-configure.log)
[2026-12-15T09:39:08Z] build exit=0 in 240s (~4min) (log: bafter-build.log)
[2026-12-15T09:39:08Z] build errors: 0 | warnings total: 15823 | top-k-mask.* warnings: 0
[2026-12-15T09:39:08Z] last build lines:
[ 99%] Built target llama-cli
[100%] Linking CXX executable ../bin/llama
[100%] Built target llama-app
[2026-12-15T09:39:08Z] sycl lib: bafter/bin/libggml-sycl.so (0)
[2026-12-15T09:39:08Z] nm top_k_mask in bafter/bin/libggml-sycl.so:
00000000005724a0 T ggml_sycl_op_top_k_mask(ggml_backend_sycl_context&, ggml_tensor*)
0000000002cdc390 b guard variable for sycl::_V1::detail::getDeviceKernelInfo<top_k_mask_sycl<float>(ggml_backend_sycl_context&, ggml_tensor*)::{lambda(sycl::_V1::nd_item<1>)#1}>()::Info
0000000002cdc380 b guard variable for sycl::_V1::detail::getDeviceKernelInfo<top_k_mask_sycl<sycl::_V1::detail::half_impl::half>(ggml_backend_sycl_context&, ggml_tensor*)::{lambda(sycl::_V1::nd_item<1>)#1}>()::Info
0000000000574290 t sycl::_V1::detail::HostKernel<top_k_mask_sycl<float>(...) ...
...（HostKernel / HostKernelRef / getKernelParamDesc / CompileTimeKernelInfo / typeinfo / vtable の
   f32・f16 両 instantiate 計 30 行 + op シンボル 1 行。以下 mangled 版も同様）...
nm-grep-exit=0
[2026-12-15T09:39:08Z] llama-server binary: bafter/bin/llama-server
[2026-12-15T09:39:09Z] build dir size: 252M
[2026-12-15T09:39:09Z] === ALL DONE rc marker ===
```

（上の `...` は当ファイルでの省略で、リモートの `summary.txt` に全文が残る。
`nm` の f32/f16 の対応は次節で抽出する。）

### nm チェック（受理条件: `ggml_sycl_op_top_k_mask` と f32/f16 instantiate が after 腕にのみ存在）

| 検査 | baseline（bbase @ `714a139ec`） | after（bafter @ `9b26302a8`） |
|---|---|---|
| `nm -C bin/libggml-sycl.so \| grep -c top_k_mask` | **0**（`nm-grep-exit=1`） | **31**（`nm-grep-exit=0`） |
| op シンボル | なし | `00000000005724a0 T ggml_sycl_op_top_k_mask(ggml_backend_sycl_context&, ggml_tensor*)`（mangled: `_Z23ggml_sycl_op_top_k_maskR25ggml_backend_sycl_contextP11ggml_tensor`） |
| f32 カーネル instantiate | なし | `top_k_mask_sycl<float>` 15 シンボル行（HostKernel/HostKernelRef/getKernelParamDesc/CompileTimeKernelInfo/typeinfo/vtable/guard/Info） |
| f16 カーネル instantiate | なし | `top_k_mask_sycl<sycl::_V1::detail::half_impl::half>` 15 シンボル行（mangled 名は `top_k_mask_syclINS1_9half_impl4halfE…`。= 同数の f16 instantiate） |
| `top-k-mask.cpp.o` | 生成なし（`find bbase -name 'top-k-mask*'` → 0 件） | あり: `bafter/ggml/src/ggml-sycl/CMakeFiles/ggml-sycl.dir/top-k-mask.cpp.o`（ビルドログ 27604 行目 `[ 31%] Building CXX object …top-k-mask.cpp.o`） |

→ **after 腕にのみシンボルが生存。f32/f16 ともに instantiate**（result-001 §4 の
「`ggml_sycl_op_top_k_mask` と top_k_mask_sycl の 2 instantiate」と同型を確認）。

### ビルドの実在性と警告の内訳

- `Built target ggml-sycl`: bbase ログ 281,977 行目 `[ 37%]`、bafter ログ 282,008 行目 `[ 39%]`。
- SYCL ライブラリ本体: `bbase/bin/libggml-sycl.so.1.1.1` = 61,184,888 B /
  `bafter/bin/libggml-sycl.so.1.1.1` = 61,222,408 B（+37,520 B が本パケット分の実体）。
- 警告: baseline 15,828 / after 15,823（packet-001 が記録した既存 SYCL ノイズ 15,819 と同じ帯域）。
  **`top-k-mask.*` のファイル本体由来の `warning:` は 0 件**
  （`grep 'warning:' bafter-build.log | grep -E 'top-k-mask\.(cpp|hpp):'` → 0 件）。
  after ログに `top-k-mask.cpp` を含む include チェーンが見える行はあるが、警告本体は
  **既存の `common.hpp:1193`（`barrier` deprecated）で、baseline でも 109 回出る同一ノイズ**
  （after では 115 回。新 TU が同じ箇所をInstantiate した分の増減。両腕の合計は ±5 のノイズ帯）。

### 実測タイムライン（見積の更新）と最長無音

| 段階 | 見積（10_plan.md S-02 行） | 実測 2026-12-15 |
|---|---|---|
| clone（hardlink） | ~2 分 | **1 秒**（09:24:06Z→09:24:07Z） |
| baseline フルビルド | 20–40 分 | **239 秒（~4 分）**（configure 3s 含む別枠） |
| after フルビルド | 20–40 分 | **240 秒（~4 分）**（configure 3s 含む別枠） |
| Arc 側の全工程 | — | **~8 分**（09:31:02Z→09:39:09Z）+ clone/bundle ~1 分 |
| 最長無音 | ~10 分/ビルド | **~4 分**（各腕の configure 完了→ビルド完了間に外部イベントなし。要約タイムスタンプ由来） |

- 注記（事実として）: フルビルド 4 分は packet-001 の「ggml-sycl 単体 6 分」より短い。
  ccache/sccache は両腕とも未検出（`GGML_CCACHE_FOUND-NOTFOUND`）で、ビルドは実在する
  （282k 行のログ・61 MB のライブラリ・全ターゲット Built・ディスク使用 +502 MB）。
  12 スレッド機で `-j 8`。estimate 側の外挿（単体 6 分→フル 20–40 分）が保守側だった。
  再現実行時の値として S-05 の見積更新に使うこと。

## 3. 制約の順守

- **GPU 不使用・推論起動なし**（コンパイルとリンクのみ。生成した llama-server は実行していない）。
- **共有作業ツリー `/mnt/nvme/XeLlama.cpp` で git の書き込みなし**（clone の読み取り元 +
  ref ファイルの `cat` のみ）。`.packet001/` は非変更（削除も移動もしていない）。
- `solid-backends` / `main` / 本番サービスに非触。**merge なし**（作業ブランチのみ）。
- GitHub への push は認証 unavailable（§1 のとおり owner follow-up に回付）。

## 4. S-03 / S-05 への受け渡し

- **S-03 のレビュー対象 diff**: `714a139ec..9b26302a8`（上記 §1 に全文記載。
  リポジトリ: ワークスペースの `top-k-mask`、Arc の `.packet002/repo` にも同一 sha の ref あり）。
- **S-05 のビルド済みツリー（Arc）**: `/mnt/nvme/XeLlama.cpp/.packet002/repo/bbase`（baseline 腕）と
  `…/bafter`（after 腕）。`bin/llama-server` 両腕生成済み（各 1,101,800 B）。JIT 既定。
  各ビルドディレクトリは対応ブランチの GLOB 評価で configure 済み（切替・流用時の再評価に注意）。
- S-01 の AOT/JIT 回答が後から届いた場合: AOT なら D3/R3 に従い両腕を同一 arch で
  再 configure → 再ビルド → 実測（本ステップの JIT 腕はそのままでは本番とモード不一致）。

## 5. 受理条件との対応

| S-02 受理条件 | 結果 |
|---|---|
| `campaign-2026-12/top-k-mask`（作業ブランチ）が push 済み | **部分達成（注記付き）**: 正典リポジトリ（workspace）と Arc 実測機に同一 sha のブランチ ref を公開済み。GitHub origin への push はこの環境に認証情報がなく不能（owner 手順へ回付。§1） |
| 差分は新設 `top-k-mask.{cpp,hpp}` + `ggml-sycl.cpp` 3 hunk に限定 | **達成**（`git diff --name-status` が 3 ファイルのみ、§1） |
| 削除 op の case・include の復活なし | **達成**（機械 grep 0 件、解決表 §1。`pool.hpp`/`xmx-compat.hpp`/`cross_entropy_loss.hpp` とも落ちており、ビルド成功が裏付け） |
| 両腕フルビルド error 0 | **達成**（bbase: exit 0 / error 0・bafter: exit 0 / error 0。ビルドは UI/test/examples OFF・**server ON** のフルビルド。JIT 既定の注記済み） |
| `nm` で after 腕にのみ `ggml_sycl_op_top_k_mask` と f32/f16 instantiate | **達成**（baseline 0 件 / after op 1 + f32 15 + f16 15 シンボル、§2） |
| 共有ツリーで git 動作なし | **達成**（§3） |
| 推定の実測更新 | **達成**（§2 タイムライン: clone 1 秒・ビルド各 ~4 分・最長無音 ~4 分） |
