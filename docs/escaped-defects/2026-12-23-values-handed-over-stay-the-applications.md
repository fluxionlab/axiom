# What the application hands over stays its own, and changes between the check and the write

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime, computations, async_computations, migration
lanes: contract, wbtest, pg
status: closed
fix-commit: 8e4231b
```

本条在写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）M-04 第 (8) 步的裁定中查出，登记为该任务评审账本的 N-119、N-121，在该步修复。跟踪去向是该任务的设计与账本（价值判断 P-13），不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-54/lane-a/fix/`，下面简写为 `E/`。

## Escaped defect

- 症状：
  1. 重算的计算交回一个 `RecordPatch`，在内核问过规则之后、写入之前再往这个 Map 里加列：不属于它的列被写下，加 `_isDeleted_` 则删掉宿主行。迁移成功，不报错。
  2. 应用批准了一份迁移 diff，在核对之后再往已批准的删除名单里加 id，或改状态映射：没有人批准过的行被删，状态变成没有人批准过的值。
  3. 不越过规则、但写下的不是交回时的内容：运行期的补丁，`Transform` 交回的行与连接，异步定义交回的行、连接与任务参数，钩子交回的事件。
  4. 反方向：内核把自己随后还要用的行、事件或载荷直接交给应用，应用改了它，内核接着用改后的。记录状态机的版本按被改的行递增；迁移的分批游标取自被改的行，后面的行不再回填，迁移仍报成功；outbox 的载荷与任务参数是被改过的。
- 证据（测试输出）：`E/red-first.txt`，两库、native 与 js。
- 层：内核与应用代码之间的边界，在 runtime、computations、async_computations、migration 四个包里。
- 根因：检查与使用之间输入可被调用方改动。Map、数组、Json 与记录按引用传递，交接时没有哪一方取副本，两边一直握着同一个对象；内核在检查与写入之间要等语句返回，这段时间里应用的代码可以运行。
- 最近的现有测试（路径）：`src/computation_callback_event_copy_test.mbt`（各回调收到的事件互不影响）；`src/migration/recompute_write_authorization_wbtest.mbt` 的 `a rebuilt computation returns a patch with a column its target does not have`（补丁里别人的列被拒）。
- 逃逸证明：`E/nearest-5f3fc84.txt`，两处都是 `ESCAPE-PROOF: green`，native 与 js。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：缺的维度是「交接之后再改」。已有的测试只看交接那一刻的内容，或只看计算收到的事件这一种值、一个方向。
- 要补的覆盖（层、推导方法、目标文件）：两个文件，每格都跑两库。改动由测试的驱动包装在下一条语句之前触发，不靠时序。
  - `src/migration/returned_output_changed_later_wbtest.mbt`，整事务与分批。越过规则或审批：补丁加事实列、加 `_isDeleted_`，删除名单加 id，状态映射改目标。写下的不同：补丁改值，默认值生成函数与重建处理函数改收到的行。
  - `src/returned_output_changed_later_test.mbt`。补丁（全量、增量、事件三个入口），`Transform`（数据、事件）与 `KeyedProjection` 的行与连接，异步定义的三条路（当场、`Resolved`、送达），任务参数与计划的载荷（改的是嵌套的对象与数组），钩子交回的事件；反方向的状态机宿主行、三处没有事务连接的回调。上下文写方法收到的 Map 在修复前就是绿的，作对照。
- 类别普查（修复后；B）：内核调用应用代码的全部位置由 `E/boundary.py` 从接口文件与源码派生，逐条的结论在 `E/boundary.tsv`，输出在 `E/boundary.txt`。条目 194 个，其中返回值没有可改部分的 89 个，门面的重导出 30 个，其余 75 个归在 22 行里。有取副本的声明的：

  | 交接 | 取副本的声明 | 副本断到哪一层 |
  |---|---|---|
  | 计算的 `plan_incremental`、`compute_full`、`compute_incremental`、`apply_event` 的返回值 | `PinnedHandle`（调度与迁移手里的句柄都是它） | 补丁复制 Map，值不可变；载荷的 Json 逐层复制 |
  | `resolve_target_ids` 的返回值 | `resolve_target_hosts`（原有） | id 数组 |
  | `Transform` 数据与事件回调的返回值 | `require_data_fn`、`require_event_fn`（`settled_transform_rows`） | 数组、每行的 Map、连接的属性 |
  | `KeyedProjection` 回调的返回值 | `normalize_entity_outputs`、`normalize_relation_outputs`（原有） | 每行自己的 Map |
  | 异步定义交回的行、连接 | `apply_return_result_in_tx` | 数组、每行的 Map、连接的属性 |
  | 状态机补丁回调的返回值 | `RecordStateMachineHandle::apply_event`（原有，逐键放进自己的 Map） | Map |
  | 钩子交回的事件 | `run_phase1_hooks_and_propagate_once`、`propagate_mutations_with_phase1_in_tx` | `detached_event`：两份记录连同嵌套的关联记录、改动的键 |
  | 批准的迁移 diff | `MigrationEngine::validate_approved_diff` | 决定的数组、删除名单、状态映射；核对之后只读这些 |
  | 上下文写方法收到的 Map | 各写方法开头（原有） | Map |
  | 交给状态机补丁回调的宿主行 | `RecordStateMachineHandle::apply_event` | `Record::clone`，逐层 |
  | 交给迁移处理函数与默认值生成函数的行 | `MigrationHandlerContext::new`、`resolve_default_backfill_value` | `Record::clone`，逐层 |
  | 交给 `after_propagation_before_finalize` 与 `after_dispatch` 处理函数的事件 | `run_phase1_hooks_and_propagate_once`、`propagate_mutations_with_phase1_in_tx`、两处构造 `AfterDispatchContext` 的声明 | `detached_event` |
  | 交给 `RuntimeHook::on_async_scheduled` 的载荷 | `apply_computation_output`、`Scheduler::propagate_with_insert_clock` | Json 逐层 |

  可变的值类型是 `Map`、`Array`、`Json`（对象与数组）与 `Record`。`SqlValue` 的每个变体（含 `Bytes`）与 `String` 不可变，所以值为 `SqlValue` 的 Map 复制一层就断开。

  没有修、已报给该任务主 agent 登记的：
  - 收到事务连接的钩子方法（`before_commit`、`AsyncTaskLifecycleHook` 的 `on_async_scheduled` 与 `on_mutations_propagated`）收到的事件与载荷仍是内核自己的。它们本来就能执行任意语句，给副本不减少它们能写的东西（N-122、OOS-37）。
  - 派发时调用方的 `payload` 与 `metadata`：条件与策略放行之后再改，动作读到的是改后的（OOS-38）。
  - 外部进程处理函数交回的结果字段，在结算事务里几条语句之后才读。能写的列由声明定死，值可以不是交回时的。
  - `after_dispatch` 处理函数交回的 Map 里嵌套的 Json，到全部处理函数跑完才复制，会进幂等记录。
- 修在哪里：比较过三处。在迁移的写函数开头取副本，只管住那个函数之内，从收到到写入之间的审批核对仍读原来的 Map。在迁移收到输出的那一处取，管住迁移，管不住运行时。在 `PinnedHandle` 取，调度与迁移都经过它，返回与复制之间没有语句，以后新增的写入路径也不必再取。
- red-first 证明（修复后；命令与结果）：测试先提交（1f9de22、6ca2239、d71df8b、5a7bf2a）；39cf46a 在修复之后补一格（结算一路的钩子事件），是去掉副本的变体查出的缺口，在 5f3fc84 上同样是红的。`bash scripts/escape-proof.sh [--target js] src 5f3fc84 'returned*'` 与 `… src/migration 5f3fc84 …` 逐个测试，都是 `ESCAPE-PROOF: red [test-failure]`（`E/red-first.txt`）。修复后两个文件 native 与 js 全绿（`E/green.txt`），`ci.sh` 通过（`E/ci.txt`）。逐个去掉副本的变体 32 个，都被抓到（`E/variants.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的裁定查出）。
- 依赖缺陷（仅 C2）：不适用。
