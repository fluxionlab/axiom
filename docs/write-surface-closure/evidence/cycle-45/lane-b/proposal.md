# 工作者提案（第 45 圈 B 路，M-04 第 (2a) 步第四批，末批）

- **步与档位。** M-04 第 (2a) 步第四批（末批，10 行），读码与派生档，不改 `src/`。
- **工作者。** Claude Opus 5.5，新起。
- **工作副本。** `prompt/output/lanes/lane-b`，分支 `claude/charming-noyce-71b73c-lane-b`，起点 `6ccb8df`。
- **路径简写。**
  - 不带路径的文件名指 `docs/write-surface-closure/evidence/cycle-45/lane-b/` 下的文件；
  - `$S` 指本角色的暂存子目录 `/private/tmp/claude-501/s/189661908435/scratchpad/c45b-worker`。
- **读序。** 写出并提交本步事实表（步提交）之前，没有打开 `evidence/cycle-44/lane-b/acceptor/01-independent.md`（账本 N-62 (9)）；之后也没有打开。但读过的第 44 圈验收记录与第 44 圈工作者的事实表转述了与本批有关的部分内容，见 `retro-entry.md`「偏离某项做法」。

## 提交与范围

- **步提交 1** `22d75ab`：`facts.md`、`p1t/`、`out/chain-step/`。
- **步提交 2** `42d6a42`：顾问之后对 `facts.md` 的补正与 `p1t/dispatch-rerun.txt` 的说明，见第 3 节末。
- **本文件与 `retro-entry.md`** 在其后单独的最后一个提交里。
- **范围。**
  - 读的代码：`src/` 与 `6ccb8df` 相同，也与 `d7035e6` 相同（`p1t/p1t-run.txt` 前两条命令，退出码 0）。
  - 改动的文件：`git diff --name-only 6ccb8df 42d6a42` 全在 `evidence/cycle-45/lane-b/` 之内。

## 1. 交付的文件

- `facts.md`：门禁与输入；末批 10 行的事实表；是否替计算写入；第 (2a) 步剩余 0 行的依据；孪生与判断数；B1 重算；与 Q2、Q3 有关的事实。
- `out/chain-step/`：在 `6ccb8df` 上重新派生的 P1 输入表与链的日志，`stale-check.txt`、`p1-output.txt`、`historic-reads.txt`；`rerun.log` 被 `.gitignore` 忽略。
- `p1t/` 下的文件：
  - `run.sh`：入口；`p1t-run.txt`：输出；
  - `batch.txt`：本批 10 个声明名；
  - `exclusion.tsv`：本步的排除表，19 行；
  - `batches.tsv`：四批已接受名单的位置；`coverage.py`：把并集的每个报出、停止点与排除对到名单的一次性查询；
  - `dispatch-rerun.txt`：派发点的派生在 `6ccb8df` 上重跑、与第 44 圈输出的比较。
  - 加边与 P1 的脚本沿用第 44 圈 `evidence/cycle-44/lane-b/p1t/` 下的原件，没有复制。

## 2. 验证命令与退出码

1. **链。** `TMPDIR=$S/tmp bash docs/write-surface-closure/evidence/cycle-40/lane-b/chain/chain.sh 6ccb8df docs/write-surface-closure/evidence/cycle-45/lane-b/out/chain-step HEAD`
   - 退出码 0，墙钟 3 分 3 秒；162 段中 138 段退出码 0、24 段退出码 1，`exit=128` 0 段。
2. **派发点。** `python3 -B docs/write-surface-closure/evidence/cycle-44/lane-b/p1t/dispatch_probe.py 6ccb8df $S/dprobe $S/dispatch`，退出码 0（转抄自 `$S/dprobe.out` 末行）；四个输出与第 44 圈提交的逐字节相同（`p1t/dispatch-rerun.txt`）。
3. **P1 与覆盖。** `TMPDIR=$S/tmp bash docs/write-surface-closure/evidence/cycle-45/lane-b/p1t/run.sh 6ccb8df`，`p1t/p1t-run.txt` 中 19 个命令全部退出码 0，其中：
   - 门禁 9 次 `stale_check.py`，stale 都是 0；
   - 带排除表的 P1：`excluded 19`，没有 `EXCLUSION-NOT-APPLIED`；
   - `coverage.py`：`on no batch list 0`。
4. **探针。** 本批没有标新的越出，没有新探针。
5. **项目基础检查。** 本步不改 `src/`，没有运行 `scripts/ci.sh`。

## 3. 进度量

- `ungated-plumbing` 为 1，本步不变。来源：第 44 圈验收在 `61d7a87` 上运行 `m04-initial.sh`，输出 `distinct symbols 17; ungated 1`。`61d7a87` 与 `6ccb8df` 的 `src/` 相同（`git diff --quiet 61d7a87 6ccb8df -- src`，退出码 0）。本角色没有重跑这个脚本。
- 第 (2a) 步末批交出 10 行事实，计 7 个判断（孪生不成立时 10 个，`facts.md` 第 5 节）。标注：越出 0 行；待定 3 处（两行内部状态键，加上 `apply_rsm_state_graph_mapping_in_tx` 的硬删除一支）；其余为无越出或无绑定。
- 第 (2a) 步剩余 0 行（`facts.md` 第 4 节）。
- **实际投入。** 约 11 分钟到步提交 1（04:23:24 快进，04:33:59 提交）；顾问之后的补正到步提交 2。见 `retro-entry.md`「活动墙钟」。
- **顾问之后补正的事实（步提交 2）。**
  - `apply_rsm_state_graph_mapping_in_tx`：写入的 `state_property` 可以不在字面目标里，只在拥有集合里。补上了硬删除一支，标为待定。
  - Q3：补上缺省 id 含 `:`、显式 id 只查重名两条事实。
  - `try_backfill_fact_property_set_sql_in_tx`：补上表与列由 `table_map` 重新解析、内联外键一支的事实。
  - `_RealDictionary_` 与实体同名：指向移进两行的「对照」栏。

## 4. 下一步与 B1

- **B1。** 第 (2a) 步剩余 0 步，第 (2b) 步剩余 0 步。
- **下一步。** 请验收者先写独立表，再读本步提交。
- **请主 agent 处理。** 不需要回答的问题。`facts.md` 第 7 节列出与 Q2、Q3 相关的事实和一个新的待定点（RSM 的硬删除一支），供派发第 (6) 步时用。

## 5. 向主 agent 提过的问题

- 本步没有发问。
