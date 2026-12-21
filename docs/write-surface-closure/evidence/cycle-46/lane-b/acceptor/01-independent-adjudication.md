# 第 46 圈 B 路 · 验收者的独立裁定（M-05 第 (6) 步首批，契约 3 C 类）

在读工作者的提案、`retro-entry.md`、步提交的改动内容、`test-changes.md` 的本步小节与工作者的证据文件之前写成，单独提交。

## 所用的提交号（契约 1 C 类「验收者的读入步骤」）

- 第 1 步，取提交号：
  - 提案提交 `P` = `894fca8`（`git log --format=%h -n1 -- docs/write-surface-closure/evidence/cycle-46/lane-b/proposal.md`）。
  - 起点 `Q` = `7df4b58`（`git log --format=%h -n1 894fca8 -- docs/write-surface-closure/write-surface-closure-acceptance.md`）。
  - 步提交 `a153770`、`df15ea4`、`90af082`。这是 `Q..P^` 里按本步改的文件（`src/`、`test-changes.md`、`evidence/cycle-46/lane-b`）限定路径取出的提交，与派发说明一致。第一个步提交的父提交是派发提交 `7b59fcc`。
  - 结构条件：`git diff --name-only 894fca8^ 894fca8` 恰为本路的 `proposal.md` 与 `retro-entry.md`，成立。
- 第 2 步，判据：验收记录（`P^` = `90af082` 上与工作树相同）；运行记录读 `P^` 的 `retro.md`（主 agent 本圈 B 路的派发条目）；设计第 6 节 M-05「(6) 起」、第 6 节「契约 3 C 类的判断数」与 B4；契约 3 C 类；账本 N-65；`evidence/cycle-46/lane-b-excluded-test-files.md`。
- 第 3 步，事实：
  - 单元原文读基线 `e225a67`；
  - 第二类划分表与第 (1b) 步筛选表读派发提交 `7b59fcc` 上的 `test-changes.md`（本步之前的内容，不含工作者本步写的小节）；
  - 源码读 `7b59fcc` 的 `src/`，本步不改非测试代码。
- 第 4 步：本文件提交之后，才读提案、步提交说明与工作者的证据。

批内的单元我没有从工作者的材料里读，取的线索只有两样：步提交的改动统计（只改了 `src/v21_batch_create_and_facade_test.mbt`），以及工作者证据的文件名（`c2-47-*`、`c2-59-*`）。复评 c42 许可看这两样。所以下面裁定 C2-47 与 C2-59。C2-60 与 C2-59 在同一文件，也一并裁定，以防它在批内。批的实际组成在本文件提交之后核对。

## 组的划分（第 6 节 M-05 的计法：刺激簇加依赖它的断言，断言归给它所依赖的最近一个簇）

### C2-47 `run_merged_ep_member_rsm_version_guard_case`（`src/runtime/external_process_coownership_guard_test.mbt`，基线 806–1099）

- 被删写面的调用只有一处：第 1082 行 `ctrl.update_fact(...)`，在 `try` 之内。
- **G1**：刺激是第 1082 行。被删写面是对具体成员 `MergedGuardSubRsm` 的协有属性 `result_url` 的直写，谓词带该成员 RSM 的 `ver = 0`。断言是第 1095 行 `assert_true(caught_bare)`：必须报 `DerivedFieldWriteForbidden(field="result_url")`。
- 单元的其余断言都经交互派发或读 `derived_guard`，不涉被删写面：919–931、1005、1012、1028、1041、1057、1075 各行。
- 组数 1。

### C2-59 `run_batch_260_benchmark`（`src/v21_batch_create_and_facade_test.mbt`，基线 327–459）

被删写面的调用有 4 处：第 386 行 `create_facts_batch`（5 个分桶）、第 400 行 `create_facts_batch`（空批预热）、第 403 行 `create_facts_batch`（260 行，计时）、第 439 行 `create_fact`（循环 260 次，计时）。

- **G1**：刺激是第 386、400、403 行，三处之间没有断言，算一个簇。断言有三处：
  - 第 405 行：返回 260 条；
  - 第 428、432、434 行：IVM 收敛，即每桶 `cnt` 为 52，合计为 260，`total` 合计为 33930；
  - 第 457 行：`batch_ms < 500`。它只依赖第 403 行的计时。
  - 第 386 行是 G1 的前置播种：没有断言直接观察它，第 428 行的「每桶 52」要用到它播的分桶行。
- **G2**：刺激是第 439 行（260 次单行写，每次一个事务）。断言是第 458 行 `batch_ms < single_ms`，依赖 G1 与 G2，归给最近的 G2。
- 组数 2。

### C2-60（同文件，基线 473–538；只在它在批内时适用）

- **G1**：刺激是第 527 行 `managed.controller.create_facts_batch("FacadeDoc", ...)`，断言是第 530 行 `recs.length() == 1`。组数 1。

## 裁定

裁定依据是基线原文表达的行为，以及 `7b59fcc` 上保留的入口：
- `TestWriter` 的三个写方法见 `src/runtime/test_writer.mbt:26`、`:94`、`:192`，方法体是被删方法体原样搬入；
- 交互之内的写见 `ActionWriteContext::create_fact`、`create_facts_batch`、`update_fact`，分别在 `src/runtime/controller.mbt:500`、`:533`、`:565`；
- 守卫是 `DerivedFieldGuard::check_write`（`src/runtime/protocol.mbt:2250`）。

| 单元 · 组 | 处置 | 理由 | 判断数 |
|---|---|---|---|
| C2-47 · G1 | 留在测试支撑入口 | 断言保护的是交互之外的写路径对协有属性的守卫：`TestWriter::update_fact` 先调 `check_write`（`test_writer.mbt:199`），`check_write` 只看写入的列、不看谓词，所以带 `ver` 谓词的直写仍被拒。这是 P-5「与被删除的入口一致」要求测试支撑入口保持的语义，`TestWriter` 的文档注释也写了「Each write enforces `DerivedFieldGuard`」。应用可达的同一种写（非 Protected 交互、带同样的 `ver` 谓词），本单元第 1062–1078 行已经断言，不用迁。筛选表 `筛 C2-47` 两栏都是「是」，所以「断言未变」一句由命令给出。整单元计 1 个判断，要在步的最后提交上复跑反向替换比较。 | 1 |
| C2-59 · G1 | 迁到交互派发 | 断言保护的是：一次 260 行的批量写在单个事务里完成，IVM 收敛到精确值，用时在 500 ms 以内。这是产品对批量写的保证。M-05 之后，应用写批量的入口是交互之内的 `ActionWriteContext::create_facts_batch`（`controller.mbt:533`），这一行为对应用仍然可达。测试里没有经交互派发的同类基准：`7b59fcc` 上测试文件中的 `wctx.create_facts_batch` 只有 3 处，都没有计时，也没有 IVM 收敛的断言。性能的界限放在只供测试的写入口上，不再保护任何应用路径。所以计时的批量写与 IVM 断言改经交互派发，断言的内容不变：条数、每桶 52、合计 260、`total` 33930、`< 500 ms`。第 386 行的分桶播种只是数据进入，经 `TestWriter` 或经派发都可以，不单独计判断。 | 1 |
| C2-59 · G2 | 迁到交互派发 | 第 458 行比较的是「一次批量写」与「260 次各自成事务的单行写」。G1 迁到派发之后，对照一侧也要走应用可达的同一条路，即 260 次派发，每次在交互里写一行，否则比较的两侧口径不同。只在 G1 改经派发、G2 留在 `TestWriter` 的写法，我判为不等价：两侧的固定开销不同，`batch_ms < single_ms` 不再是同口径比较。理由与 G1 不同，不合并。 | 1 |
| C2-60 · G1（只在批内时适用） | 留在测试支撑入口 | 断言观察的是降级跳过 HNSW 索引之后，表照常可写。被测对象是 `ignore_unsupported_index_methods` 与门面重导出，写入只是探针，数据从哪条路进来不改变它所断言的行为。筛选表 `筛 C2-60` 两栏都是「是」，整单元计 1 个判断，要复跑命令。 | 1 |

- 本批若是 C2-47 加 C2-59：组数合计 3，判断数合计 3（C2-47 整单元 1，C2-59 两组各 1）。
- 「组数合计 4–6」按我的计法不满足，差 1 组。是否阻塞，在读了工作者的计法之后判断：「步的大小」的目的是校准口径，看偏差是计法不同还是取批错误。

## 迁到交互派发的改写，要核对的条件（写在读工作者改写之前）

1. G1、G2 的断言逐字不变，只有数据进入的方式改了：条数、每桶 52、合计 260、33930、`< 500 ms`、`batch_ms < single_ms`。
2. 计时区间里只有被迁的写：G1 是一次派发，派发里调用 `wctx.create_facts_batch` 写 260 行；G2 是 260 次派发，每次 `wctx.create_fact` 写一行。
3. 预热同样经派发，否则首次派发的编译与缓存开销会落进计时。
4. 改写后的单元在 SQLite 与 PostgreSQL 上都通过。
5. 迁到派发之后，契约 3 B 类在该文件上的差异全部落在 C2-59 的行范围内。C2-58、C2-60 的行范围与基线逐字节相同；C2-58 在 M-06 裁定。
6. 判别力：把被迁的写退回到 `TestWriter`，按条件 1–3 应当能看出来（不是断言失败，而是改写没有迁）。这由 `git diff` 读出，不为此新造检查程序。
