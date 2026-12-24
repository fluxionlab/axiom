# 独立判断 · 第 50 圈 A 路验收（M-04 第 (5b) 步首次提交）

写于打开 `proposal.md`、`retro-entry.md` 与工作者各证据输出之前。

**判据来源。** 设计 D-13 (iii) 的 (I1)–(I5)、第 6 节 M-04「(5b) 要成立的结果」、契约 1 A 类第 (9) 段；账本 N-62 (8)、OOS-23、N-80、N-81；第 43 圈 B 路验收结论「交给主 agent 的事项」；第 48 圈 A 路验收结论「门禁」。

**核验对象。** 起点 `b3fda4d`；`src/` 定稿 `374a350`；`8e338c6` 相对 `ac1d5bc` 不改 `src/`。

**此前读过的工作者文字（照实记）。** `src/` 的全部差异；`test-changes.md`、`population-additions.md` 本步的差异；台账条目全文（它引了证据文件名与几个计数）；`evidence/cycle-50/lane-a/` 的文件名列表。没有打开该目录下任何文件的内容。

## 1. 从源码取的事实（`374a350`）

1. **记账处。** 12 个写方法都改为写进新数组 `written`，由 `defer self.report_write(written, emitted)` 记账并交给调用方。`report_write` 记的是 `detached_event` 的副本；`Record::clone` 深到 `HydratedRelation` 与其中的记录；`SqlValue` 的各变体都不可变。所以 (I3) 对出参与返回记录成立。
2. **取账处 8 处**：调度器 6、异步回写 1、迁移 1。账数组由同一次传播里的全部 `with_owner_scope` 上下文共用，取走即清空，所以一条事件至多进一个窗口。
3. **调用处与取账处的对应。** 非测试代码里调用计算的位置：调度器 `resolve_target_ids` 1（经 `resolve_target_hosts`，两处调用，之后各取一次）、`compute_full` 10、`compute_incremental` 1、`apply_event` 1、批量 1、`plan_incremental` 1（没有上下文，写不了）；迁移 `compute_full` 4；异步回写 `async_return` 1。每一处之后、下一次调用计算之前都有一次取账。
   - 迁移的 4 处都把 `comp_ctx` 传给 `apply_migration_computation_output_in_tx`。分批模式丢弃 `batch_events`，步前也是这样。
   - `computations/scoped_sequence.mbt` 的两处 `ComputationContext::new` 只写内部状态，没有事件。
4. **框架代写不重复计。** `apply_computation_output` 与迁移一侧的代写直接调 `ctx.storage`，不经记账的写方法。异步回写的 `Value`、`EntityRecords`、`RelationLinks` 经写方法，只取账一次；`Global` 的值没有存储事件，单独拼一条，排在窗口之后，符合写入次序。
5. **内建计算没有绕开上下文的写。** `src/computations` 里没有直接调 `@storage` 写方法的位置，所以改用内核账不丢内建计算的事件。
6. **`written` 换成新数组不改存储的行为。** `src/storage` 里没有一处读传入的事件数组（只追加或转传）。
7. **输入事件。** 调度器对每个 (计算, 事件) 交副本；批量方法另拿一份；内建 handle 交给应用回调的事件再复制一次。聚合的谓词与取值回调收到的是该 handle 自己那份副本里的 `Record`（N-81）。

## 2. 预判

- **(I1)–(I5) 按读码成立。** `.mbti` 的差异恰为五处载荷删除、`take_recorded_events`（带能力参数）新增与门面的 `StateMutationFn`。
- **N-81 的事实按读码成立。** 副本由调度器每次新建，被回调改动的 `Record` 只被同一 handle 在同一事件里再读；写库的值经存储后另成事件。要用探针证实。
- **要由运行确定的几点：**
  1. 12 个写方法逐个去掉记账，是否每一个都有测试看见；
  2. 8 处取账、批量与逐事件两处输入副本、`auto_created` 缓冲的副本逐个撤回，是否都被看见；
  3. N-81 的「到不了」，含批量路径、更新事件与发件箱；
  4. (I4) 闭合残差；7 条旧残差的归属；
  5. 第 43 圈探针在新签名下的改写是否保持原意；N9 是否重验；
  6. 第 48 圈门禁不退化。
- **不属本步、照账本交复评的：** `set_owned_global_value` 写后返回 `Skip` 不传播（N-80 (6)）；`ensure_group_host_by_key` 的缓冲只在求宿主之后取（N-80 (4)）。
- **已知的边界（预计不阻塞）：** 计算把上下文留到自己的调用之外再写，事件会进别的调用的窗口，或在最后一次取账之后不传播。步前同样，D-13 (I4) 的窗口定义不含这种用法。
