# 进 P1 排除表的四个声明：写到哪张表、哪一族键由声明推出

依据设计 D-19 P1「异步任务与触发器的四处」与账本 N-89 (1)、N-91 (H)。行号取自提交 c74be0f，其后 `src/` 只改了测试与一处文档注释。设计写的「两个引擎的 `before_commit`」，P1 报出的是它们调用的两个私有写函数，排除的也是这两个。

| 声明 | 位置 | 写哪张表 | 表名由什么推出 | 写哪些行、哪一族键 | 由谁选定 |
|---|---|---|---|---|---|
| `insert_pending_task_in_tx` | `src/async_computations/engine.mbt` | 这条计算自己的任务表 | 定义的任务表名。唯一的调用处 `on_async_scheduled`（`:810` 起）先经 `entry_on(target)` 取定义，再经 `admit_for_hook` 核对：名字不是 schema 里的别的表，定义的目标上有一条异步绑定且 `async_config` 相等。所以表名恰是绑定推出的那个（D-12 A1） | 新行一条；目标有宿主时，同一宿主的旧行先解开宿主列 | 行由计算选：宿主 id 来自调度器或应用给的解析回调。它只选本计算任务表里的行，与计算选改自己目标的哪一行相同，规则本来就不管行 |
| `invalidate_unapplied_in_tx` | 同上 | 同上 | 同上；两个调用处分别先经 `admit_for_hook`（`on_sync_output_produced`）与 `admitted_entry`（`invalidate_unapplied_tasks`） | 状态为 `pending`、`success` 的行：范围是一行时，只有宿主列等于它的；范围是全部时，整张表。目标没有行而范围是一行时报错，不执行语句（N-93，本步修复） | 同上 |
| `upsert_scheduled_trigger_in_tx` | `src/async_computations/scheduled_trigger.mbt:376` | `_ScheduledTrigger_` | 框架表，名字写在代码里 | 键族有三，前缀两两不同（`spec:`、`extproc:`、`computation_timer:`）。`spec:<声明名>:<宿主 id>`：`before_commit` 对 schema 的每条 `ScheduledTriggerSpec`，宿主 id 来自内核记下的事件，或以声明的条件查出的宿主。`extproc:<声明名>:<宿主 id>:<围栏>`：外部过程引擎的 `before_commit`，对 schema 的每条 `ExternalProcessSpec`，宿主 id 与围栏须与本事务提交的事件里的宿主行一致。`computation_timer:…`：`on_schedule_timer`，键须等于运行中的计算自己的定时器（`ComputationContext::require_own_timer`，先问 `authorize_computation_write`） | 前两族：声明与内核记下的事件。第三族：计算自己，经规则 |
| `cancel_scheduled_trigger_by_key_in_tx` | 同上 `:524` | `_ScheduledTrigger_` | 同上 | 键等于给定键且状态为 `pending` 的一行。键的来处同上一行的 `spec:` 与 `computation_timer:` 两族；对关系路径条件重新核对时，键取自以声明名查出的行 | 同上 |

- **键族由声明推出的理由。** 声明名在编译时核对过是标识符且不重名（`src/core/compile.mbt` 的 `validate_scheduled_triggers`、`validate_external_processes`），标识符不含 `:`，所以宿主 id 里有什么字符都不会使两条声明的键相遇；外部过程的围栏是末一段的整数，同理。
- **调用处的全集。** `rg -n '<声明名>' src --glob '!*test*'`：`insert_pending_task_in_tx` 1 处，`invalidate_unapplied_in_tx` 2 处，`upsert_scheduled_trigger_in_tx` 5 处，`cancel_scheduled_trigger_by_key_in_tx` 4 处；都在上表列出的四个入口里，四个声明都是私有函数。
- **不在表内的。** 这两张框架表与任务表都不是计算能经上下文写的记录（`src/runtime/state_authorization_wbtest.mbt` 的第三块；D-12 A1 的撞名检查）。
