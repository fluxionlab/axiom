# 验收者自己的性质与反例 · 第 55 圈 B 路，一次写做了一半

写于读工作者的提案、台账与测试之前。已读：账本 N-193、N-200、N-216、N-217、N-219、N-220，任务文件『验收者』段，`a42cb0d7..81d5163e` 在 `src/` 产品代码里的差异，`src/runtime/pkg.generated.mbti`。

## 写方法（从 `pkg.generated.mbti` 逐个取）

- **动作 `ActionWriteContext`**：`create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`、`atomic_increment`、`atomic_compare_and_set`。
- **计算 `ComputationContext`**：`create_owned_entity`、`update_owned_entity`、`upsert_owned_entity_by_key`、`delete_owned_entity`、`create_owned_relation`、`update_owned_relation_by_id`、`delete_owned_relation`、`update_owned_property`、`atomic_delta_owned`、`compare_and_set_owned`、`compare_and_set_relation_owned`、`set_owned_global_value`、`ensure_group_host_by_key`、`schedule_timer`、`advance_external_process_fence`、`set_internal_state`、`lock_internal_state`、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state`。
- **其余的 `async` 方法是读**：要用探针看它们发的语句里没有写。`lock_records`、`find_page`（可能设会话参数）最该看。

## 性质与判据

| 号 | 性质 | 怎样判 |
|---|---|---|
| Q1 | 一次写全有或全无 | 在第 k 次驱动调用之前、之后报错或挂起后取消，k 取遍全部；回调接住再正常返回。提交后的整库内容只能等于「没有这次写」或「写全部生效」，依赖它的派生值与行相符；否则派发必须失败，库不变 |
| Q2 | 普通失败接住后照常提交 | 唯一约束、检查约束、不存在的行、被拒绝的字段；PostgreSQL 与 SQLite 结果相同；接住后再写一次仍成功 |
| Q3 | 可重来的错误接没接住结果相同 | 驱动在写的某条语句上报一次冲突，回调四种处理：不接、接住后返回、接住后走另一条路、**接住后抛自己的错误（`reject`）**。四种都应当重来并得到同一结果。读方法上的冲突同样试 |
| Q4 | 保存点不重名、不留下 | 驱动记开着的保存点栈：任何时刻没有重名；`ROLLBACK TO` 总是落在自己开的那一个；提交时栈为空。含定时器钩子里再写、业务事务的保存点里派发、两个任务同时写、回滚之后接着写 |
| Q5 | 排队不会一直等 | 见反例 H |
| Q6 | 内存与库一致 | 撤回之后事件、`emitted`、自动建的宿主、原子写的旧值都没有那次写；机密值仍在 |

## 自己想到的反例

- **A 里层留下的操作**：定时器的钩子留下一次还没做完的写就返回。`schedule_timer` 失败，外层保存点退回；钩子留下的写随后才发出 INSERT。计算接住错误，等它做完再返回。那一行落在外层保存点之外，没有事件；里层的 `failure` 记在里层自己的 `ContextTx` 上，外层看不到。N-216 (6) 的例外是在没有保存点时确认的，要重看。
- **B 接住冲突再抛别的错误**：`Loan::lasts_for` 只在回调正常返回时问 `failure`；回调抛自己的错误时，那个错误先出来，派发不重来。计算里同样。
- **C SAVEPOINT 执行了却报错**：`write` 只抛错，不记 `failure`；那个保存点还开着，下一次写用同一个名字。再有一次 RELEASE 执行后报错，`ROLLBACK TO` 会落到旧的那一个，把中间成功的写撤掉而事件还在。
- **D RELEASE 执行了却报错**：回滚找不到保存点，派发应当不能提交。
- **E 取消落在 RELEASE 与记事件之间**。
- **F 取消落在等轮次时**：没有拿到轮次的写不能放开别人的轮次，不能开保存点。
- **G 同一个计算里，前一次写成功、后一次失败**：前一次的事件要在，后一次的不在；原子写留下的旧值随后一次失败的更新不能丢。
- **H 等自己**：定时器的钩子（或它等着的任务）使用外层计算的上下文。外层的写握着轮次等钩子，钩子等轮次。此时事务与锁一直开着。N-193 (2) 对保存点子作用域的规则是：里层开着时外层一律拒绝，不是等。
- **I 有别名的副本**：`with_owner_scope`、`lend` 得到的上下文与原来的共用同一个 `ContextTx`；另外新建的 `ContextTx::new`（阶段一的钩子、传播）用同一个保存点名，只有前一个已经没有开着的写时才能用。
- **J 框架里接住写错误的地方**：序列预留、缺行回退、异步任务、业务事务的 `Continue`。接住后继续用同一事务的，要看会不会绕过 `failure`。
