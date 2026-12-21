# 工作者提案（第 43 圈 B 路，M-04 第 (5) 步：R-10 判据试验）

- **步。** M-04 第 (5) 步中不改 `src/` 的部分：R-10 判据试验。本步只读代码、只写证据。
- **工作者。** Claude Opus 5.5，强度未向工作者报告，新起。
- **工作副本。** `prompt/output/lanes/lane-b`，分支 `claude/charming-noyce-71b73c-lane-b`，起点 `6fc6214`。
- **路径简写。**
  - 不带路径的文件名，指 `docs/write-surface-closure/evidence/cycle-43/lane-b/` 下的文件。
  - `$S` 指本角色的暂存子目录 `/private/tmp/claude-501/s/189661908435/scratchpad/c43b-worker`。

## 提交与范围

- **步提交 `df77769`。** 只改本目录，共 18 个文件：
  - `README.txt`、`criterion.md`；
  - `instrumentation/` 下：`c1.diff`、`make-tree.sh` 与三个打补丁脚本；
  - `full-tree/` 下：`run-full.sh`、`summarize.sh`、三份汇总、`W43` 去重计数、非目标事件表；
  - `probes/` 下：`probes-c43b.mbt.txt`、`run-probes.sh`，以及两份输出。
- **步提交 `312f0c4`（顾问之后的补正）。** 只改本目录，共 4 个文件：
  - `criterion.md`；
  - `probes/probes-c43b.mbt.txt`：探针 Q 增加 `again`、`syncreal`、`resolvedreal` 三步；
  - `probes/` 下的两份输出：在两棵树上重跑。
- **最后一个提交。** 本文件与 `retro-entry.md` 在其后单独提交。
- **范围。** `git diff --name-only 6fc6214 312f0c4` 列出的文件都在 `evidence/cycle-43/lane-b/` 之内，仓库的 `src/` 没有改动。插桩只在 `$S` 的克隆里做。

## 1. 交付的文件与条目

- **`criterion.md`。**
  - 第 1 节：候选判据 C1（写入账本）。
  - 第 2 节：各通道的核对点。通道有 OV-003、OV-010、OV-017 的两条路径、`compute_batch_incremental`、迁移重算、伪造的交互事件、`result_ids_json`；另有 `hook` 通道，只观察。
  - 第 3 节：全树结果，包括测试总数、各通道被核对与被拒的事件数、非目标记录事件，以及账本与交回列表的比较。
  - 第 4 节：伪造事件对照矩阵与内建非目标事件情形，附注 1（F4b）与注 2（A2 的对照）。
  - 第 5 节：R-10 分支。
- **`instrumentation/c1.diff`。** 相对 `6fc6214` 的插桩差异，8 个文件，+269/−14。
- **`probes/probes-c43b.mbt.txt`。** 新增五个探针：
  - P/T：内建形状的非目标事件，以及 T1 改内容、T2 重复、T3 重放；
  - R：`result_ids_json`；
  - Q：异步计算的三条事件路径（OV-010、OV-017 经 Resolved、OV-017 H）上的真实写对照，F4b 形状的重新完成，以及一个伪造；
  - B：`compute_batch_incremental`；
  - M：迁移重算。

## 2. 验证命令与退出码

1. **基线全量**，在 `$S/clone`（`6fc6214`）上：
   - `moon test --target native`：退出码 0，849 个测试，失败 0；
   - `moon test --target js`：退出码 0，816 个测试，失败 0。
   - 来源：`full-tree/summary-base.txt`。
2. **C1 全量**，在 `$S/inst`（`6fc6214` 加 `c1.diff`）上跑了三次（`c1`、`c1b`、`c1c`），每次两个目标的退出码都是 0：native 849/849，js 816/816。
   - 三次之间只增加了输出字段：`c1b` 加 `nt`，`c1c` 加 `ord`。拒绝逻辑没有变。
   - 入库的汇总取自 `c1c`：`full-tree/summary-c1-native.txt`、`full-tree/summary-c1-js.txt`。
3. **重建插桩树。** `bash instrumentation/make-tree.sh <本路工作副本> 6fc6214 $S/c1tree c1`：
   - `moon check --target native` 退出码 0，`moon check --target js` 退出码 0；
   - `diff -r`（排除构建输出）比较 `$S/inst` 与 `$S/c1tree`，无输出。
4. **探针。** 两棵树都由 `make-tree.sh` 导出，各跑一次（在 `312f0c4` 的探针源码上；之前在 `df77769` 的版本上也各跑过一次，退出码同为 0）：
   - `bash probes/run-probes.sh $S/basetree $S/pw-base`，退出码 0；
   - `bash probes/run-probes.sh $S/c1tree $S/pw-c1`，退出码 0；
   - 两次都是三个探针文件，各自退出码 0，分别为 3/3、2/2、5/5 个测试通过。
   - 输出：`probes/probes-output-base.txt`、`probes/probes-output-c1.txt`。
5. **两库比较。** 按「探针 [步] 接受或抛错类别」计数，每一步在 SQLite 与 PostgreSQL 上各出现一次，只有第 42 圈 A1 的 `setup` 一步例外（两棵树相同）。
6. **单文件归属。** 在 `$S/inst` 上运行 `moon test --target native src/now_ms_default_insert_paths_test.mbt`，36 个测试全部通过，打印的 `hook` 通道不匹配行与全量相同，共 2 行。
7. **项目基础检查。** 本步不改 `src/`，没有运行 `scripts/ci.sh`。

## 3. 进度量

- **`ungated-plumbing`：本步没有测量。** 本步不改 `src/`。状态头 `progress` 行当前末段为 `3, 1`（来源：设计状态头第 7 行）。
- **本步的计数**，来源见 `criterion.md` 第 3.2 节。下列数字写作 native / js：
  - 被核对的事件：四个强制通道合计 38118 / 38114；
  - 被判为不合格的事件：0 / 0；
  - 因此失败的既有测试：0 / 0。
- **实际投入。** 约 28 分钟活动墙钟，从 02:08 到 02:36 前后。时刻来源：
  - 本路分支 reflog：快进 02:06:38，步提交 02:29:18 与 02:35:08；
  - `$S/run-c1.out`：第一次 C1 全量开始于 02:13:35。

## 4. 下一步与复评请求

- **下一步。** 验收者按 `next-step` (e)：先写自己对各通道的判断，再复跑 (b)(c)。复跑入口：
  - `instrumentation/make-tree.sh`；
  - `full-tree/run-full.sh` 与 `full-tree/summarize.sh`；
  - `probes/run-probes.sh`。
- **与派发文字不一致的两点，原样交验收者**（`criterion.md` 第 4.1 节注 1、注 2）：
  - A2 的对照在 C1 下被拒；
  - F4b 在 C1 树上没有走到应用那一步。同一形状在探针 Q 的 `again` 步上另跑一次，两棵树都接受并重新应用。
- **复评或换量请求：** 无。

## 5. 向主 agent 提过的问题

- 无。
