# 第 46 圈 B 路 · 验收者的独立裁定补充：C2-22、C2-52

`01-independent-adjudication.md` 提交（`f594c3b`）之后，我读了 `proposal.md` 与 `retro-entry.md`，得知本批是 C2-22、C2-47、C2-52、C2-59、C2-60 五个单元，其中 C2-22、C2-52 不在我按文件名推断的范围里。

这两份文件只写了编号、计数与位置，没有写处置或理由，内容条件成立。我还没有打开以下内容：
- `test-changes.md` 本步写的小节（`90af082` 第 688–709 行）；
- 步提交的改动内容；
- 工作者的证据文件。

所以这两个单元仍按同一读法补裁，单独提交。所读提交同 `01`：原文读 `e225a67`，划分表与筛选表读 `7b59fcc`。

我从改动统计里推得一件事：C2-22、C2-52 所在的文件本步没有改。这与 C2-47 的情形相同，是复评 c42 许可看到的统计，记在这里。

## C2-22 `registered_taboo_cells`（`src/declaration_taboo_fuzz_test.mbt`，基线 491–3957）

- 被删写面的调用有两处，都在 `state_machine_ambiguous_runtime_transition` 格子的 `try` 之内：
  - 第 1639 行 `ctrl.create_fact`，播一行；
  - 第 1647 行 `ctrl.update_fact`，改 `label`，触发两条同源同触发键的转移。
- **G1**：刺激是第 1639、1647 行，两处之间没有断言，算一个簇。观察方式是 `catch`：期望 `RuntimeError::ComputationFailed`，且消息含 "ambiguous"，结果记为 `RejectedExpected`。由模糊测试的运行器对每个格子的结果断言。组数 1。
- **处置：留在测试支撑入口。**
  - 断言保护的是计算一侧的行为：状态机的转移有歧义时，在首次使用时失败关闭。写入只是把一条 `Update` 事件送进去的手段，被测对象不是被关闭的写面。R2 按字面命中，是因为调用位于 `try` 之内。
  - `TestWriter::update_fact`（`7b59fcc` 的 `src/runtime/test_writer.mbt:192`）由被删方法体原样搬入：同样在一个事务里 `propagate_with_async_hooks`，计算的错误同样抛出，`lift_runtime_error` 与 `sanitize_runtime_error` 也都相同。按 P-5，这一观察在测试支撑入口上不变。
  - 应用可达的同一行为（交互里的 `update_fact` 触发同一转移），本单元的断言并不针对它，不需要迁。
  - 筛选表 `筛 C2-22` 两栏都是「是」，整单元计 1 个判断，复跑命令。
- 判断数 1。

## C2-52 `Controller::maintain_entity_retention SQL ROW_NUMBER() window Cap (...)`（`src/runtime/v2_hierarchy_retention_audit_test.mbt`，基线 656–852）

- 被删写面的调用有三处：第 752、760、768 行 `ctrl.create_fact`，在两重播种循环里，每个租户 10 行，播三张表。
- **G1**：刺激是这三处调用，算一个簇。直接观察它的断言是第 779–787 行：播种之后 `sub_cap_live_count` 为 30，`field_sub_cap_sum` 为 1650。之后的断言（第 794–842 行）都在保留入口 `maintain_entity_retention` 与 `find_records` 之后，被测对象是保留策略的 SQL 形态与计算收敛。被删写面在那里只作播种前置，不另成组。组数 1。
- **处置：留在测试支撑入口。**
  - R1 命中的是单元名里的 "direct DELETE"，说的是保留维护「0 次 SELECT 直接 DELETE」的 SQL 捷径，不是被删的直写方法。本单元的被测对象是 `maintain_entity_retention`，不在关闭范围内。
  - 被删写面只用于播种。第 779–787 行断言的是 `TestWriter::create_fact` 播种之后计算收敛，这是 P-5 要求测试支撑入口保持的语义（同一套传播，方法体原样）。
  - 每段 SQL 计数之前都有 `log.clear()`，播种走哪条路，不影响第 794 行之后的 SQL 计数断言。
  - 筛选表 `筛 C2-52` 两栏都是「是」，整单元计 1 个判断，复跑命令。
- 判断数 1。

## 本批合计（我的计法）

| 单元 | 组 | 处置 | 判断 |
|---|---|---|---|
| C2-22 | 1 | 留在测试支撑入口（整单元，命令确立「断言未变」） | 1 |
| C2-47 | 1 | 留在测试支撑入口（整单元，命令确立） | 1 |
| C2-52 | 1 | 留在测试支撑入口（整单元，命令确立） | 1 |
| C2-59 | 2 | G1 迁到交互派发；G2 迁到交互派发（对照一侧同口径） | 2 |
| C2-60 | 1 | 留在测试支撑入口（整单元，命令确立） | 1 |
| 合计 | 6 | | 6 |

组数合计 6，在首批「4–6 组」之内。`01` 末尾「差 1 组」一句，是按当时推断的三个单元算的，现已不适用。
