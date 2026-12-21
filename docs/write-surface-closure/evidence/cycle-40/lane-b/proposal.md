# 工作者提案（第 40 圈 B 路，M-04 第 (2a) 步首批）

- **步与档位。** M-04 第 (2a) 步首批，读码档，不改 `src/`。
- **工作者。** Claude Opus 5.5 high，新起。
- **工作副本。** `prompt/output/lanes/lane-b`，分支 `claude/charming-noyce-71b73c-lane-b`，起点 `8fa5caf`。
- **路径简写。** 不带路径的文件名指 `docs/write-surface-closure/evidence/cycle-40/lane-b/` 下的文件；`$S` 指本角色的暂存子目录。

## 提交与范围

- **步提交。**
  - `25f63cc`：`chain/` 与 `run-chain.sh`。
  - `7e0baf0`：`out/`、`p1/`、`probes/`。
  - `6bf8fc6`：`facts.md`，以及 `probes/` 加入 N3b 之后的重跑。
  - 本文件与 `retro-entry.md` 在其后单独的最后一个提交里。
- **范围。**
  - 读的代码：`git diff --quiet 8fa5caf 6bf8fc6 -- src docs/write-surface-closure/evidence/cycle-6 docs/write-surface-closure/population.md docs/write-surface-closure/population-additions.md docs/write-surface-closure/test-changes.md` 退出码 0。
  - 改动的文件：`evidence/cycle-40/lane-b/` 之外改动的文件 0 个。

## 1. 交付的文件

- `facts.md`：六个写声明的事实表、是否替计算写入、P1 比对、回测、B1 重算。
- `chain/chain.sh`：第 38 圈 `chain.sh` 的副本，改第 48 行（`chain/README.txt`）。
- `run-chain.sh <src-rev> <scratch>`：在普通克隆里跑链，输出到 `out/`。
- `p1/` 下的文件：
  - `p1x.py`：`evidence/cycle-22/p1.py` 的副本，加 `--exclude`、`--focus`；
  - `run.sh`：入口；
  - `exclusion.tsv`：排除表，0 行；
  - `six.txt`：本批的六个声明；
  - `control-exclusion-*.tsv`：两份对照；
  - `step8-list.tsv`：第 8 步清单；
  - `p1-run.txt`：输出。
- `probes/` 下的文件：
  - `probes.mbt.txt`：N1–N4、N3b、B-F16；
  - `run.sh`：入口，另把第 17 圈的 E1、E3、E4 探针机械移植后一起跑；
  - `probes-output-native.txt`：输出。

## 2. 验证命令与退出码

1. **链。** 在 `$S/clone` 里跑 `bash docs/write-surface-closure/evidence/cycle-40/lane-b/run-chain.sh HEAD ../sc`，退出码 0，墙钟 7 分 36 秒（`out/run-chain.out`）。
   - `$S/clone` 是 `git clone --no-hardlinks` 的普通克隆，`HEAD` 为 `25f63cc`。
   - 输出逐个文件拷回本目录。`rerun.log` 被 `.gitignore` 忽略，不在提交里。
2. **`stale_check.py` 三次。** `out/chain-step/stale-check.txt`，退出码 0、0、0；在本仓库根目录以 `25f63cc` 重跑同样是 0、0、0（`p1/p1-run.txt` 开头）。
3. **`0a81e35` 上的对照。**
   - `out/chain-0a81e35/control.txt`：`DIFFERS` 0 行。
   - `log.txt` 末段的三个 `cmp`（population、视图、P1）都通过。
4. **读历史提交的段。**
   - 两棵树的 `historic-reads.txt`：错误行 0，`exit=128` 0 段。
   - 逐段退出码与 `evidence/cycle-38/lane-b/acceptor/03-segments-clean-clone-absolute-alternates.txt` 比较，两列 `diff` 退出码 0（`out/segments.txt`）。
5. **P1 试跑。** `bash docs/write-surface-closure/evidence/cycle-40/lane-b/p1/run.sh HEAD`，各段退出码在 `p1/p1-run.txt`：
   - 门禁三次 0；
   - 与 `p1.py` 逐字节比较 0；
   - 带排除表与 `--focus` 的运行 0；
   - 排除生效的对照 0；
   - 排除被拒的对照：`p1x.py` 退出码 3，断言 0。
6. **探针。** `bash docs/write-surface-closure/evidence/cycle-40/lane-b/probes/run.sh HEAD $S/probes`，运行时 `HEAD` 为 `7e0baf0`，`src/` 与 `8fa5caf` 相同（输出首行）。
   - 本批探针 5 个测试通过；
   - 移植的第 17 圈探针 4 个测试通过；
   - 输出的 `E1`、`E3`、`E4` 行与 `evidence/cycle-17/review-c16/probes-output-native.txt` 比较，`diff` 退出码 0。
7. **旧表门禁。** `out/stale-prev.txt`：第 38 圈在 `7e20c0a` 上派生的表，在 `25f63cc` 上三次退出码 0。
8. **项目基础检查。** 本步不改 `src/`，没有运行 `scripts/ci.sh`。

## 3. 进度量

- `ungated-plumbing` 本步不变：第 (2a)(2b) 步不改变它（设计第 5 节 M-04 一行）。
- 第 (2a) 步首批交出 6 行事实，计 6 个判断。

## 4. 下一步与 B1

- **B1。** 按 `facts.md` 第 6 节的算式，(2a) 剩余 39 行，得 2 步；(2b) 剩余 14 行，得 1 步。
- **待设计回答的两点**，见 `facts.md` 第 4 节 (b)(d)：
  - `Entity` 目标的允许集是否含本实体上由另一条绑定声明的列；
  - 判定落在 `hard_delete_host_in_tx` 还是它的调用方。

## 5. 向主 agent 提过的问题

无。
