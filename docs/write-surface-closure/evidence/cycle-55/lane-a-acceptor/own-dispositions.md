# 验收者的独立裁定 · 第 55 圈 A 路（M-04 第 (8) 步批 A1）

验收者 `claude-opus-5-6`，新起。只读 `4219524b` 的 `src/`、`population.md`（含附录 F、H）与设计；写下并提交本文件之前，没有打开 `cd7e2574`、`4e77acad` 的改动、`proposal.md`、运行记录与 N-160。派发文字与 N-159 让我先知道：留下的是 SC-006、TR-159 至 TR-162，原因是异步引擎条目里的目标数组可能被应用拿到。任务文件的改动清单（`git show --stat`）看过，内容没有看。

位置都取自 `4219524b`。

## 共用的事实

1. **规则**：`authorize_computation_write`（`src/runtime/write_authorization.mbt:179`）。上下文的写方法在碰存储之前以 `authorize_write` 或 `own_state_key` 问它，不符即抛错。问规则读的 Map、数组、条件在问之前已取副本，问与写用同一份。
2. **属主从哪里来**：私有字段 `active_owner`，只有五处写它：`ComputationContext::new`（带 `@kernel.Cap`，存副本）、两个 `None` 的构造、`with_owner_scope`（私有，存副本）、字段声明本身。
   - 调度器三处、迁移三处用 `ComputationOwner::of_handle`，handle 出自 `resolve_schema_handles`，每个都包成 `PinnedHandle`，`target()` 每次给新副本。异步定义登记的 handle 钉的是 `declared.target`，即从绑定新造的值，**不是引擎条目里的那一个**。所以这六处不受 N-159 影响。
   - 异步引擎一处直接取 `entry.def.target`（`src/async_computations/engine.mbt:1060`），到造上下文时（`:1257`）才复制，中间有等待。这是 N-159 的疑点。
   - 序列预留两处取自 `of_sequence`。
3. **N-159 影响哪些请求种类**：`ComputationTarget` 只有 `Properties` 一种带数组，定义的字段都不可变。所以数组被加宽只改变规则里读列名的那一支，即 `RecordColumns`（TR-159 至 TR-162）。
   - `EntityRows`、`RelationLinks`、`GlobalValue` 比较的是字符串，`Timer` 只用记录名与 id，都不受影响。
   - `InternalState`：除序列计数器外只用 id。序列计数器另比 `source_key()`，加宽能改变它，但还要 id 相同才认。**id 不重复这一点不能只引编译**：`src/core/compile.mbt:2609` 起查的是 `b.id`，不是 `declared_computation_id`；缺省 id 与别的绑定显式写的 id 可以在后者上相同，编译放行。拒绝它的是解析 handle 时的 `resolved_ids`（`src/runtime/protocol.mbt:2164` 起，`DuplicateComputation`）。依据若写「编译保证」，不成立；结论要靠解析 handle 的那次检查，或靠「加宽之后仍是 `Properties`，键不会等于 `Property` 目标的键」再加序列只能在单属性上。
4. **P1、P2**：P1 把下列上下文方法列为 GUARDED；八种请求都有拒绝与接受的探针。P1 只说明声明里有一处问规则，分支要读码；下面各方法都读过全部分支。

## 逐行

| 行 | 归类 | 处置 | 主要理由 |
|---|---|---|---|
| TR-145 `schedule_timer`（`protocol.mbt:506`） | 由声明驱动的框架写 | 保留、公开 | 请求 `Timer`。键、计算 id、记录名都由属主得出，调用方选行 id、名字、时间、围栏号、载荷。自己不写库，交给已登记的钩子；内核里只有 `ScheduledTriggerEngine` 实现它（`scheduled_trigger.mbt:1066`），再用 `require_own_timer` 核对一次，写 `_ScheduledTrigger_` 中该键的一行（插入或改写，或改为取消）。应用自己的钩子收到事务，那是 OOS-03 |
| TR-146 `lock_internal_state`（`:755`） | 由声明驱动的框架写 | 保留、公开 | 键由 `own_state_key` 得出。只有 PostgreSQL 上键不存在时才写：插入占位行，值为 `null`（SW-032）；SQLite 上只读 |
| TR-149 `atomic_increment_internal_state`（`:806`） | 由声明驱动的框架写 | 保留、公开 | 同上，写一行状态的数值（SW-009） |
| TR-150 `set_owned_global_value`（`:838`） | 由声明驱动的框架写 | 保留、公开 | `GlobalValue`，键须等于绑定的 `Global(key)`；写函数现在是 `change_global_value_in_tx`，值没有变则不写。声明的名字不得以 `__axiom_` 开头（`src/core/schema.mbt:4180`），碰不到内部状态 |
| TR-151 `create_owned_entity`（`:856`） | 由声明驱动的框架写 | 保留、公开 | `EntityRows`；外键列、别的声明拥有的列被拒，所以附录 F 的 K4 现在关上了。另有 K5、K6、K12 |
| TR-152 `update_owned_entity`（`:930`） | 由声明驱动的框架写 | 保留、公开 | 同上；已有行的序号只能重复，不能改（`:938` 起先比较，写后再比较一次） |
| TR-153 `upsert_owned_entity_by_key`（`:975`） | 由声明驱动的框架写 | 保留、公开 | 键列与字段一起问规则；新行才用的序号另交。K4 关上，K5、K6、K12 |
| TR-154 `delete_owned_entity`（`:1041`） | 由声明驱动的框架写 | 保留、公开 | 根行由条件选；K1、K2、K3、K13 是生命周期后果 |
| TR-155 `create_owned_relation`（`:1066`） | 由声明驱动的框架写 | 保留、公开 | `RelationLinks`；内联外键布局下改写宿主行的外键列，这就是该关系自己的连接；K7、K5、K6、K12 |
| TR-156 `update_owned_relation_by_id`（`:1097`） | 由声明驱动的框架写 | 保留、公开 | 只改附带属性；序号规则同 TR-152；K5 |
| TR-157 `delete_owned_relation`（`:1134`） | 由声明驱动的框架写 | 保留、公开 | 删两端点之间的连接，内联外键布局下置空；不级联 |
| TR-163 `advance_external_process_fence`（`:1347`） | 内核跨包管道 | 加闸（已带 `@kernel.Cap`） | 唯一的非测试调用方是另一个包的外部过程引擎（`external_process.mbt:1264`），模块之外没有正当的调用方。写声明了的过程的宿主实体的围栏列一列。这里问规则几乎不拒绝任何东西：请求就是从同一份声明拼出来的；真正管住它的是能力参数与 `allow_external_process_fence` |
| SC-007（`keyset_batch.mbt:1587`）、SC-008（`:1684`）、SC-009（`recompute_executor.mbt:4070`） | 由声明驱动的框架写 | 不关闭 | `of_handle(handle)`，handle 按绑定的 id 从 `Controller::resolved_handles()` 的结果取。交回的输出另按 `rebuilt_computation_owner` 从绑定取的属主核对 |
| SC-011（`protocol.mbt:215`） | 由声明驱动的框架写 | 不关闭 | 属主为 `None`，围栏标记为假，这个上下文自己写不了任何东西；写都经 `with_owner_scope` 派生的上下文，即 SC-016、SC-017。写成「本项关闭（保留）」我也接受 |
| SC-012（`:236`） | 由声明驱动的框架写 | 不关闭 | 属主为 `None`，围栏标记为真。规则对 `None` 只放行 `ProcessFence`，那个方法带能力，所以应用的钩子拿着它写不了；内核的外部过程引擎写声明的围栏列。写成「本项关闭（保留）」我也接受 |
| SC-013、SC-014（`:246`、`:256`） | 由声明驱动的框架写 | 不关闭 | 私有，存副本，围栏标记恒为假；非测试的调用只有调度器三处 |
| SC-016（`scheduler.mbt:1903`）、SC-017（`:2026`） | 由声明驱动的框架写 | 不关闭 | 同已锁定的 SC-015：`of_handle`，钉住的 handle。所在函数现在是 `propagate_with_async_hooks`，带 `@kernel.Cap` |
| TR-071 `ScopedSequenceHandle::reserve_sequence_range`（`scoped_sequence.mbt:2322`） | 由声明驱动的框架写 | 保留、公开 | 归类不变。它自己的声明与规则从 `a71651b` 以来没有改；重裁是因为引的接口文件与上下文声明变了。driver 与存储的两种来源都要保留，位置要更新（四个建库方法现在是 `src/runtime/pkg.generated.mbti:880`、`:925`、`:936`、`:937`） |

共用的前提（3.3 的全部定属主位置已加闸或钉住）对这 21 行现在都成立，TR-150 至 TR-157 不再带前提；其中异步引擎一处对它们成立，靠的是上面第 3 条，依据里要写出来。

## 留下的 5 行

理由成立：SC-006 就是疑点所在；TR-159 至 TR-162 的请求种类是 `RecordColumns`，规则读的正是那个数组。照我的第 3 条，21 行里没有别的行靠数组本身；TR-146、TR-149 靠「id 不重复」，不靠数组不变。
