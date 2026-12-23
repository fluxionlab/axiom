# 第 55 圈 D 路重裁第一步：验收者的独立裁定

写于读工作者的 diff 与 `lane-d-r1/` 之前。输入：起点 `21e7066f` 的 `population.md`（23 行的现有依据）与 `src/`，以及
`carry_segments.py 21e7066f … 21e7066f` 列出的每行变过的声明（`carry-start.tsv`）。读的差异：`39cf46a..21e7066f`、`4219524..21e7066f`、`8efac75..21e7066f`。

归类与处置：22 行仍归「由声明驱动的框架写」，SC-005 仍是「本项关闭（处置：保留；前提 SC-026、SC-031）」。没有一处改动换了属主的来源、规则或能力参数。

## 按变过的话

1. **给迁移上下文定属主的三行（SC-007、SC-008、SC-009）。不再成立，须改写。**
   - SC-007、SC-008 现在调 `Controller::rebuild_context`（`src/migration/keyset_batch.mbt:1582`、`:1678`），属主经参数 `owner` 传入，由 `ComputationContext::new` 收下（`src/runtime/controller.mbt:1602`–`:1617`）。写着「`ComputationContext::new` 的 `active_owner` 取 …」的不对。
   - 「迁移不给这个上下文钩子……计时器不产生写」不对：`rebuild_context` 把控制器的钩子全给它（`:1614`），`schedule_timer` 交给它们（`src/runtime/protocol.mbt:615`–`:628`），触发器引擎在同一事务写 `_ScheduledTrigger_`（TR-036），应用的钩子也被问到。
   - SC-009 分两支：审计为 `Simulate` 时用不带钩子的 `new`（`src/migration/recompute_executor.mbt:4069`），计时器不产生写；其余用 `rebuild_context`（`:4077`）。两支属主同一个（`:4066`）。
2. **属主不出声明的那一句（SC-015）。原句过宽。** 「应用自报的目标与 id 都进不到属主里」：状态机的 handle 可以报另一组列，固定的是它报的那一组（`src/runtime/protocol.mbt:1951`；39cf46a 上已如此）；带能力直接登记的，目标是它报的。应照 SC-016 一样写出例外。所在函数引的位置也移了。
3. **上下文是借出的（全部经 `PinnedHandle` 的 handle、钩子、点名回调）。** 借出的那一份属主不变（`lend`，`src/runtime/protocol.mbt:291`），只会少放行、不会多放行。归类不受影响。SC-018 至 SC-025 的「造上下文的两个公开入口带能力」要对照第三个公开函数 `lend`：它也带能力，也造出一个上下文值，但属主不由调用方给。写「两个」是否成立取决于「造」指什么，须看改后的字。
4. **规则在一次写之内问（`ContextTx::write`）。** 先借期、再存盘点、再问规则、再写。「不符即抛错，写不发生」仍成立。
5. **计时器的钩子在这次写之内运行（`schedule_timer`）。** 属主仍是这个计算的。涉及的行只说「规则许可计时器」，仍成立。
6. **只换位置的**：SC-001 至 SC-005（调度器、`apply_computation_output`、`apply_record_patch_in_tx` 只把 `ctx.tx` 换成 `ctx.tx.conn`；`resolve_schema_handles` 与 `rebuilt_computation_owner` 只把 `declared_computation_id(binding)` 换成 `binding.computation_id()`；`attach` 只改了注释），SC-011（多四个字段，仍无属主、不许推进围栏；`ctx` 在传播里只用于派生、取事件），SC-012（两个调用方改经 `ask_phase1_hooks` 借出；仍只放行 `ProcessFence`），SC-013、SC-014（`..self`，仍只换属主与围栏标志），SC-016、SC-017，SC-018 至 SC-025。

## 定属主位置的普查（起点的 `src/`，非测试）

- 传属主的调用：`rebuild_context` 3 处（`engine.mbt:1271`、`keyset_batch.mbt:1582`、`:1678`）加 `recompute_executor.mbt:4077`，共 4 处；`ComputationContext::new(active_owner=…)` 4 处（`controller.mbt:1615`、`recompute_executor.mbt:4074`、`scoped_sequence.mbt:2353`、`:2415`）；`with_owner_scope` 3 处。
- 3.3 的命令匹配不到 `owner~`、`owner=` 的写法。
- `scoped_sequence.mbt:2353`、`:2415` 在 `0a81e35` 上不传属主，所以那时没有位置行；39cf46a 起传。契约 1「人口的权威来源」：给计算上下文定属主的**每个位置**是人口成员。3.3 的先例是所在函数已成行时位置仍另成一行（SC-006 与 `handle_async_return`）。所以该另成两行。
