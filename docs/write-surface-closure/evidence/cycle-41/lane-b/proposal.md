# 工作者提案（第 41 圈 B 路，M-04 第 (2a) 步第二批）

- **步与档位。** M-04 第 (2a) 步第二批，读码档，不改 `src/`。
- **工作者。** Claude Opus 5.5 high，新起。
- **工作副本。** `prompt/output/lanes/lane-b`，分支 `claude/charming-noyce-71b73c-lane-b`，起点 `5031a92`。
- **路径简写。** 不带路径的文件名指 `docs/write-surface-closure/evidence/cycle-41/lane-b/` 下的文件；`$S` 指本角色的暂存子目录 `/private/tmp/claude-501/s/189661908435/scratchpad/c41b-worker`。

## 提交与范围

- **步提交。**
  - `f7cf945`：`facts.md`、`out/`、`p1/`、`probes/`。
  - `dc19472`：`facts.md` 的补充（经钩子的任务表作废、N4r、存储一侧的声明行、孪生与 B1），`probes/` 加入 N4r，`out/chain-step/historic-reads.txt`；P1 与探针在 `f7cf945` 上重跑。
- **本文件与 `retro-entry.md`** 在其后单独的最后一个提交里。
- **范围。**
  - 读的代码：`src/` 与 `5031a92` 相同（`p1/p1-run.txt` 首行，退出码 0）。
  - 改动的文件：`git diff --name-only 5031a92 dc19472` 中 `evidence/cycle-41/lane-b/` 之外的文件 0 个。

## 1. 交付的文件

- `facts.md`：第二批 19 行的事实表、是否替计算写入、P1 比对、孪生与判断数、B1 重算、给主 agent 的问题。
- `out/chain-step/`：在 `5031a92` 上重新派生的 P1 输入表与链的日志、`stale-check.txt`、`p1-output.txt`、`historic-reads.txt`。`rerun.log` 被 `.gitignore` 忽略，不在提交里。
- `p1/` 下的文件：
  - `run.sh`：入口；
  - `nineteen.txt`：本批 19 个名字，作 `--focus`；
  - `exclusion.tsv`：排除表；
  - `p1-run.txt`：输出。
  - `p1x.py` 用首批的 `evidence/cycle-40/lane-b/p1/p1x.py`，未复制、未改。
- `probes/` 下的文件：
  - `probes.mbt.txt`：N5、N6、N7、E3u/E3k、N4r，各带对照；
  - `run.sh`：入口；
  - `probes-output-native.txt`：输出。

## 2. 验证命令与退出码

1. **链。** `TMPDIR=$S/tmp bash docs/write-surface-closure/evidence/cycle-40/lane-b/chain/chain.sh 5031a92 docs/write-surface-closure/evidence/cycle-41/lane-b/out/chain-step HEAD`，退出码 0，墙钟 3 分 10 秒；162 段中 138 段退出码 0、24 段退出码 1（`out/chain-step/log.txt` 末段）。
   - 读历史提交的段：`exit=128` 0 段，错误行 0（`out/chain-step/historic-reads.txt`）。
2. **`stale_check.py` 三次。** `out/chain-step/stale-check.txt`：0、0、0；在本仓库根目录重跑，同样是 0、0、0（`p1/p1-run.txt` 开头）。
3. **P1。** `bash docs/write-surface-closure/evidence/cycle-41/lane-b/p1/run.sh f7cf945`，`p1/p1-run.txt` 中 8 个命令的退出码都是 0：
   - `git diff --quiet` 一次；
   - 门禁三次；
   - 与 `p1.py` 的逐字节比较一次；
   - 并集与首批 `step8-list.tsv` 的比较一次（`same-44`）；
   - 带排除表与 `--focus` 的运行一次；
   - 边表查询一次。
4. **探针。** `bash docs/write-surface-closure/evidence/cycle-41/lane-b/probes/run.sh f7cf945 $S/probe`，`src/` 与 `5031a92` 相同（输出首行，退出码 0）。结果 `Total tests: 5, passed: 5, failed: 0`。
   - N5 的 PostgreSQL 部分用隔离容器 `127.0.0.1:55439`（`with_isolated_pg_db`）。
5. **项目基础检查。** 本步不改 `src/`，没有运行 `scripts/ci.sh`。

## 3. 进度量

- `ungated-plumbing` 本步不变，仍为 3：第 (2a)(2b) 步不改变它，本步不改 `src/`。
- 第 (2a) 步第二批交出 19 行事实，计 14 个判断（`facts.md` 第 5 节）。
- **实际投入。** 约 25 分钟，00:30 到 00:55 前后（本路分支 reflog：快进 00:29:51，第二个步提交 00:51:38）。

## 4. 下一步与 B1

- **B1。** 按 `facts.md` 第 6 节：(2a) 剩余 20 行，得 1 步；(2b) 剩余 14 行，得 1 步。
- **请主 agent 处理的两点**，见 `facts.md` 第 7 节 Q1、Q2。
- **下一步。** 请验收者先写独立表，再读本步提交。

## 5. 向主 agent 提过的问题

- 本步没有发问、等待回答。两个设计问题写在 `facts.md` 第 7 节；有争议的那一行没有写进排除表（`facts.md` 第 3 节）。
