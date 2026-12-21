# 工作者提案（第 42 圈 B 路，M-04 第 (2b) 步）

- **步与档位。** M-04 第 (2b) 步（事件通道与异步引擎），读码档，不改 `src/`。
- **工作者。** Claude Opus 5.5，强度未向工作者报告，新起。
- **工作副本。** `prompt/output/lanes/lane-b`，分支 `claude/charming-noyce-71b73c-lane-b`，起点 `2ffeee0`。
- **路径简写。** 不带路径的文件名指 `docs/write-surface-closure/evidence/cycle-42/lane-b/` 下的文件；`$S` 指本角色的暂存子目录 `/private/tmp/claude-501/s/189661908435/scratchpad/c42b-worker`。

## 提交与范围

- **步提交。**
  - `3a3c22d`：`facts.md`、`probes/`。
  - `86ee029`：探针在 `3a3c22d` 上重跑后的输出，`facts.md` 写明两库的比较方式。
  - `7e574dd`：按顾问意见的补正（见 `retro-entry.md`「顾问」）：探针 F 加第 4b、6、7 步，`facts.md` 相应改写，并逐条核对 `文件:行`。
  - `4128fcc`：探针在 `7e574dd` 上重跑后的输出；`facts.md` 首段写入该提交号。
- **本文件与 `retro-entry.md`** 在其后单独的最后一个提交里。
- **范围。**
  - 读的代码：`src/` 与 `2ffeee0` 相同（`probes/probes-output-native.txt` 首行，退出码 0）。
  - 改动的文件：`git diff --name-only 2ffeee0 4128fcc` 中 `evidence/cycle-42/lane-b/` 之外的文件 0 个。

## 1. 交付的文件

- `facts.md`：
  - 事件进入下游的路径，含 14 行之外的第四条事件通道；
  - 内建计算报出非目标记录事件的情形；
  - 「事件种类 × 钩子行」表；
  - 14 行的事实表：写的对象、由谁选定、`文件:行`、对照、探针；
  - 是否替计算写入、孪生与判断数、B1 重算、给主 agent 的问题。
- `probes/` 下的文件：
  - `probes.mbt.txt`：探针 F（基线加八步，其中三步是对照）、N8（含对照）、N9；
  - `run.sh`：入口；
  - `probes-output-native.txt`：输出。

## 2. 验证命令与退出码

1. **探针。** `bash docs/write-surface-closure/evidence/cycle-42/lane-b/probes/run.sh 7e574dd $S/probe`，退出码 0；输出首行 `git diff --quiet 2ffeee0 7e574dd -- src: exit=0`，末行 `Total tests: 3, passed: 3, failed: 0`。
   - 每个探针在 SQLite 与隔离的 PostgreSQL（`127.0.0.1:55439`，`with_isolated_pg_db`）上各跑一次。
   - 去掉标签前缀后，每个探针在两库上的输出逐行相同（按标签 `F`、`N8`、`N8-control`、`N9` 分别 `diff`，四次退出码 0）。
2. **P1。** 本步没有跑：验收记录把它定为可选，本步的写入都经 trait 分派或公开入口到达，P1 看不到这类边（N-55）。理由写在 `facts.md` 第 1 节。
3. **`文件:行` 的核对。** 用暂存目录里的一次性脚本从 `facts.md` 抽出每一处引用，打印 `src/` 中对应的行逐条看过；改正的写在 `retro-entry.md`「偏离」。
4. **项目基础检查。** 本步不改 `src/`，没有运行 `scripts/ci.sh`。

## 3. 进度量

- `ungated-plumbing` 本步不变，仍为 3：本步不改 `src/`。
- 第 (2b) 步交出 14 行事实，计 13 个判断（`facts.md` 第 4 节）。
- **实际投入。** 约 25 分钟，01:19 到 01:45 前后（本路分支 reflog：快进 01:19:09，步提交 01:35:50、01:36:19、01:41:38、01:41:57；提案提交在其后）。

## 4. 下一步与 B1

- **B1。** 按 `facts.md` 第 5 节：(2b) 剩余 0 行。
- **请主 agent 处理的三点**，见 `facts.md` 第 6 节 Q1–Q3。
- **下一步。** 请验收者先写独立表，再读本步提交。

## 5. 向主 agent 提过的问题

- 本步没有发问、等待回答。三个问题写在 `facts.md` 第 6 节。
