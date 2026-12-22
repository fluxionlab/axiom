# A global value a computation wrote through its context did not reach what depends on it

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: storage, runtime, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 3bc5ce74587a5b10a0bd0885ab2693b43de41346
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应评审账本 N-80 (6) 与设计第 6 节 M-04 (6) 的「复评 c51 放进 (6c) 的结果」，在该任务 M-04 第 (6c) 步修复。同机制的既有条目 5 条，本步加 2 条（另一条是 `2026-12-22-async-invalidation-deletes-tasks-of-other-rows.md`；`grep -l 'mechanism: incremental-derivation' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：目标是全局值的计算经 `ComputationContext::set_owned_global_value` 写值，然后返回 `Skip`、`Mutations` 或同一个值：值已提交，依赖它的计算不运行。写一个值再返回另一个，报出两个相同的事件。异步计算在 `compute` 或 `async_return` 里这样写，同样不传播。返回 `Value` 则一切照常。
- 证据（测试输出）：`E/red/global-value-native.txt`、`-js.txt`。如 `written: up=5 down=none []`，对照 `returned: up=5 down=50 [Create none->5]`。
- 层：storage（`src/storage/global_state.mbt`）没有报事件；runtime（`src/runtime/protocol.mbt`、`src/runtime/scheduler.mbt`）与异步回写（`src/async_computations/engine.mbt`）各自比较、各自造事件。
- 根因：行的写由存储层报出事件，全局值的写没有。事件由应用输出的一方事后造出，造的条件是「返回的值与库里的不同」；经上下文先写过，这个条件就不成立。
- 最近的现有测试（路径）：`src/computation_write_events_test.mbt` 的 `computation write events: a property written through the context before Skip…`。应负责的 lane：facade-e2e。
- 逃逸证明：`bash scripts/escape-proof.sh --target native src c093e66 'computation write events: a property written through the context before Skip*'` → `ESCAPE-PROOF: green`（`E/red/nearest-global-value-native.txt`）。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：「写后返回什么」已逐个变体测过，写的对象缺「全局值」这一例。`2026-12-22-propagation-trusts-events-returned-by-computations.md` 的普查记下了它没有纳入。
- 要补的覆盖：`src/global_value_events_test.mbt`，根包黑盒，两库。同步 7 种、异步 6 种写法，每种核对值、下游的值与观察到的事件；含同值再写（没有事件）、写两次、写空值。
- 类别普查（修复后）：改变声明的字典项的位置。

  | 位置 | 状态 |
  |---|---|
  | `ComputationContext::set_owned_global_value` | 经 `ERStorage::change_global_value_in_tx`，事件记进这次调用的写入事件 |
  | 调度器应用 `Value`（`src/runtime/scheduler.mbt`） | 同一个函数 |
  | 异步结果的应用（`src/async_computations/handle.mbt`） | 经 `set_owned_global_value` |
  | 迁移重算（`src/migration/recompute_executor.mbt`） | 本条的修复没有改：它有自己的一份比较。派给该任务同一步的另一路替换为同一个函数，本条没有核对 |

  其余调用 `set_global_value_in_tx` 的位置写的是框架自己的键，不是声明的字典项：外部过程与定时触发的结算标记（`src/async_computations/external_process.mbt`、`scheduled_trigger.mbt`），迁移写的状态机状态与序列计数器（`src/migration/state_machine_migration.mbt`、`recompute_executor.mbt`），`ComputationContext::set_internal_state`。
- red-first 证明：`bash scripts/escape-proof.sh --target <native|js> src c093e66 'global value events*'` → 2 块全部失败，`ESCAPE-PROOF: red [test-failure]`；修复后通过，native 与 js（`E/green/`）。
- 既有测试：没有改动断言。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的执行中查出）。
- 依赖缺陷（仅 C2）：不适用。
