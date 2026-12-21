# 工作者提案（第 44 圈 B 路，M-04 第 (2a) 步第三批与 trait 加边）

- **步与档位。** M-04 第 (2a) 步第三批，先按任务文件 P-22 补充结论 5 给 P1 的边表加 trait 派发边。属读码与派生档，不改 `src/`。
- **工作者。** Claude Opus 5.5，新起。
- **工作副本。** `prompt/output/lanes/lane-b`，分支 `claude/charming-noyce-71b73c-lane-b`，起点 `d7035e6`。
- **路径简写。**
  - 不带路径的文件名指 `docs/write-surface-closure/evidence/cycle-44/lane-b/` 下的文件；
  - `$S` 指本角色的暂存子目录 `/private/tmp/claude-501/s/189661908435/scratchpad/c44b-worker`。

## 提交与范围

- **步提交**（按先后）：
  - `2ec737e`：
    - `out/chain-step/`；
    - `p1t/`：派发边的派生与 P1 前后对照；
    - `probes/`：N10、N11，以及第 40 圈探针的重跑。
  - `2a530f7`：
    - `facts.md`；
    - `p1t/closures.py` 与它在 `run.sh` 里的一段；
    - 第 41 圈探针的重跑。
  - `61d7a87`，按顾问意见补做：
    - `p1t/driver_edges.py`：两个驱动 trait 的边；
    - 第 42 圈探针的重跑；
    - 本圈探针加第 4、5 步；
    - `out/chain-step/historic-reads.txt`；
    - `facts.md` 的相应修改。
    - `p1t-run.txt` 与各探针输出都在这一提交里以 `d7035e6` 为 rev 重跑。
- **本文件与 `retro-entry.md`** 在其后单独的最后一个提交里。
- **范围。**
  - 读的代码：`src/` 与 `d7035e6` 相同（`p1t/p1t-run.txt` 首行，退出码 0）。
  - 改动的文件：`git diff --name-only d7035e6 61d7a87` 中 `evidence/cycle-44/lane-b/` 之外的文件 0 个（已运行）。

## 1. 交付的文件

- `facts.md`：
  - 门禁；
  - 第三批的事实表；
  - 是否替计算写入；
  - 加边与 P1 的比对：前后对照、正对照、入口集合、闭包核对、本批行的状态、驱动 trait 的边；
  - 孪生与判断数；
  - B1 重算；
  - N3 重跑；
  - 给主 agent 的问题。
- `out/chain-step/`：
  - 在 `d7035e6` 上重新派生的 P1 输入表与链的日志；
  - `stale-check.txt`、`p1-output.txt`、`historic-reads.txt`；
  - `rerun.log` 被 `.gitignore` 忽略。
- `p1t/` 下的文件：
  - `dispatch_probe.py` 与 `dispatch/`：由编译器找出的派发点、实现与日志；
  - `dispatch_edges.py` 与 `tables-dispatch/`：加了派发边的表；
  - `driver_edges.py`：两个驱动 trait 的边，表只在运行时生成；
  - `p1t.py`：第 40 圈 `p1x.py` 的副本，基础组的入口规则多认包内写法；
  - `paths.py`、`rows.py`、`dispatch_reach.py`、`closures.py`：一次性的查询；
  - `exclusion.tsv`、`batch.txt`、`control.txt`：输入；
  - `run.sh`：入口；
  - `p1t-run.txt`：输出。
- `probes/` 下的文件：
  - `probes.mbt.txt`：N10、N11 与第 42 圈 F 的两条路，带对照；
  - `run.sh`：入口，同时原样重跑第 40、41、42 圈 B 路的探针；
  - `probes-output-native.txt`；
  - `c40-rerun-output-native.txt`、`c41-rerun-output-native.txt`、`c42-rerun-output-native.txt`。

## 2. 验证命令与退出码

1. **链。** `TMPDIR=$S/tmp bash docs/write-surface-closure/evidence/cycle-40/lane-b/chain/chain.sh d7035e6 docs/write-surface-closure/evidence/cycle-44/lane-b/out/chain-step HEAD`
   - 退出码 0，墙钟 2 分 53 秒；
   - 162 段中 138 段退出码 0、24 段退出码 1，`exit=128` 0 段。
2. **派发点。** `python3 -B docs/write-surface-closure/evidence/cycle-44/lane-b/p1t/dispatch_probe.py d7035e6 $S/dprobe docs/write-surface-closure/evidence/cycle-44/lane-b/p1t/dispatch`
   - native 6 轮、js 1 轮后 `moon check` 干净（`p1t/dispatch/log.txt`）。
3. **P1。** `TMPDIR=$S/tmp bash docs/write-surface-closure/evidence/cycle-44/lane-b/p1t/run.sh d7035e6`，`p1t/p1t-run.txt` 中 22 个命令：
   - 20 个退出码 0；
   - 2 个并集的 `diff` 退出码 1，表示两边不同。
4. **探针。** `bash docs/write-surface-closure/evidence/cycle-44/lane-b/probes/run.sh d7035e6 $S/probe`，退出码 0。
   - 本圈的探针 `failed: 0`。N10、N11 与第 4、5 步在 SQLite 与隔离的 PostgreSQL（`127.0.0.1:55439`）上各跑一次，两库输出相同。
   - 第 40、41 圈探针的重跑都是 `failed: 0`。
   - 第 42 圈探针的重跑 `failed: 1`，原因见 `facts.md` 第 2.1 节末。
5. **项目基础检查。** 本步不改 `src/`，没有运行 `scripts/ci.sh`。

## 3. 进度量

- `ungated-plumbing` 本步不变，仍为 3。
- 第 (2a) 步第三批交出 23 行事实，计 20 个判断（`facts.md` 第 5 节，含两组孪生都不成立时的数）。
- 移到下一批 9 行。
- **实际投入。** 约 40 分钟（03:08 到 03:48），见 `retro-entry.md`「活动墙钟」。

## 4. 下一步与 B1

- **B1。** 按 `facts.md` 第 6 节：
  - (2a) 剩余 9 行，得 1 步；
  - (2b) 剩余 0。
- **请主 agent 处理**：`facts.md` 第 8 节 Q1–Q5。
- **下一步。** 请验收者先写独立表，再读本步提交。

## 5. 向主 agent 提过的问题

- 本步没有发问、等待回答。
- 运行中收到主 agent 的一次告知，内容是两项：
  - D-19 P1「经 trait 方法的调用」一条的现行文字；
  - 补充结论 4 改定的列集。
- 按它补做了闭包核对与 N4 口径的说明，见 `facts.md` 第 4.4 节与开头。
